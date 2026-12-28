# Signova phone app (MIT App Inventor, Android)

The glove sends one line per recognised sign over Bluetooth: `WORD:WATER:93:41`
(sign, confidence %, inference ms) and `BAT:3.92` every 10 s. The app shows each word,
waits for a **2-second pause**, turns the words into an English sentence, **speaks it**, and
uploads it to **Adafruit IO**.

## Designer (Screen1, Title "Signova", ScreenOrientation portrait)
| Component | Name | Settings |
|---|---|---|
| ListPicker | `PickGlove` | Text "Connect glove" |
| Button | `BtnDisconnect` | Text "Disconnect" |
| Label | `LblStatus` | Text "Not connected" |
| Label | `LblWords` | FontSize 22, Text "" (signs as they arrive) |
| Label | `LblSentence` | FontSize 30, Bold, Text "" (the spoken sentence) |
| Label | `LblBattery` | Text "Battery: --" |
| ListView | `LstHistory` | last sentences |
| BluetoothClient | `BT` | (non-visible) |
| TextToSpeech | `TTS` | Language "en", Country "USA" |
| Clock | `ClkRead` | TimerInterval 50 |
| Clock | `ClkPause` | TimerInterval 200 |
| Clock | `ClkUpload` | TimerInterval 5000 |
| Web | `WebAIO` | Url `https://io.adafruit.com/api/v2/YOUR_USERNAME/feeds/signova-words/data` |

In Adafruit IO create a feed with the key `signova-words`. Keep the AIO key off the poster.

## Global variables
- `inbox` = "" (text waiting to be split into lines)
- `words` = empty list
- `lastWordMs` = 0
- `history` = empty list
- `pending` = empty list (sentences not yet uploaded)
- `AIO_KEY` = "paste your key"
- `sentences` = a **dictionary** with the 20 pairs from `sentences.csv`, key = signs joined by
  one space, value = English. Example pair: `"ME WANT WATER"` → `"I want some water."`
- `wordText` = a dictionary for single words, e.g. `"ME"`→`"I"`, `"THANK-YOU"`→`"thank you"`,
  `"I-LOVE-YOU"`→`"I love you"`, `"EAT"`→`"eat"`, `"CALL"`→`"call"` (any sign not listed is
  spoken as its own name in lower case)

## Blocks
**Connect**
```
when PickGlove.BeforePicking:   set PickGlove.Elements to BT.AddressesAndNames
when PickGlove.AfterPicking:
    if call BT.Connect address = PickGlove.Selection
        set LblStatus.Text to "Connected"
        set ClkRead.TimerEnabled to true
when BtnDisconnect.Click:  call BT.Disconnect; set LblStatus.Text to "Not connected"
```

**Read lines from the glove (ClkRead, every 50 ms)**
```
when ClkRead.Timer:
    if BT.IsConnected and call BT.BytesAvailableToReceive > 0
        set global inbox to join(global inbox, call BT.ReceiveText numberOfBytes = BT.BytesAvailableToReceive)
        while contains(text = global inbox, piece = "\n")
            local line = trim(segment text = global inbox, start = 1,
                              length = starts-at(text = global inbox, piece = "\n") - 1)
            set global inbox to segment(global inbox, start = starts-at(...,"\n") + 1,
                                        length = length(global inbox) - starts-at(...,"\n"))
            call HandleLine(line)
```

**HandleLine(line)** (procedure)
```
local parts = split text = line at ":"
if select list item(parts, 1) = "WORD"
    local sign = select list item(parts, 2)
    add items to list global words: sign
    set LblWords.Text to join with " " (global words)          (use "join with separator")
    set global lastWordMs to Clock.SystemTime (ms)               (ClkPause.SystemTime)
else if select list item(parts, 1) = "BAT"
    set LblBattery.Text to join("Battery: ", select list item(parts, 2), " V")
    if select list item(parts, 2) < 3.6  ->  set LblBattery.TextColor to red
```

**End of a sentence (ClkPause, every 200 ms)**
```
when ClkPause.Timer:
    if length of list(global words) > 0  and  ClkPause.SystemTime - global lastWordMs > 2000
        local key = join with separator " " (global words)
        local english = get value for key = key  in dictionary global sentences
                        or if not found: call WordsToText(global words)
        set LblSentence.Text to english
        call TTS.Speak message = english
        insert list item global history index 1 = english;  set LstHistory.Elements to global history
        add items to list global pending: english
        set global words to create empty list;  set LblWords.Text to ""
```

**WordsToText(words)** (procedure with result) — for sign orders that are not one of the 20 sentences
```
local out = ""
for each w in words:
    set out to join(out, " ", get value for key = w in global wordText, or if not found: downcase(w))
return upcase first letter of trim(out)   (simplest: join(upcase(segment(out,1,1)), segment(out,2,…)) after trim)
```

**Upload to Adafruit IO (ClkUpload, every 5 s, works offline-first)**
```
when ClkUpload.Timer:
    if length of list(global pending) > 0
        set WebAIO.RequestHeaders to list( list("X-AIO-Key", global AIO_KEY),
                                           list("Content-Type", "application/json") )
        call WebAIO.PostText text = join("{\"value\":\"", select list item(global pending, 1), "\"}")
when WebAIO.GotText(responseCode):
    if responseCode = 200 or responseCode = 201
        remove list item global pending index 1          (only after the server confirms)
```
If the phone is offline, sentences wait in `pending` and are sent later: this is the DR6 test
(100 sent online, 10 sent while offline, then compare the count in the Adafruit IO feed).

## Permissions / pairing
Pair the HC-05 in Android Bluetooth settings first (PIN 1234 or 0000). On Android 12+ allow
"Nearby devices" when the app asks. Build with **Build > Android App (.apk)**.
