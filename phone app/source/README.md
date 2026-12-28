# Signova app

An Android app that turns the signs from the ASL glove into English text and speech.
It is made with Flutter and replaces the MIT App Inventor app. The glove needs no changes:
the app reads the same lines (`WORD:WATER:97:0.900`, `BAT:3.92`, `READY`).

It needs Android 7 or newer and a phone with Bluetooth. iPhones cannot use the HC-05.

## Install

1. Copy `signova.apk` to the phone and open it. Android asks once if it may install apps from
   there: allow it. If Play Protect asks, choose "Install anyway".
2. Pair the glove once: glove on, phone settings, Bluetooth, `HC-05`, PIN `1234` or `0000`.
3. Open Signova, press **Connect**, allow "Nearby devices", choose `HC-05`.

After that the app connects by itself. Only one phone or app can be connected to the HC-05 at a
time, so close the old App Inventor app first.

## Use

- **Whole sentences**: the app waits until you pause (2 seconds, can be changed), then says one English
  sentence. Tap a wrong sign to take it out.
- **Word by word**: every word is spoken and saved at once. Use this for the poster's tests, because
  they count words.
- **Try without it**: practice with buttons. It always shows that the signs do not come from the
  glove, and it is never saved online or counted in the test numbers.
- **Settings, Adafruit IO**: username, key and feed. Press "Save and check". The key is stored
  encrypted on the phone. Never put it on the poster or in this folder.
- **Settings, Test numbers**: response times and the share of words saved online, and a table (CSV)
  with every reading.

## What is better than the App Inventor app

| | App Inventor app | This app |
|---|---|---|
| Connection lost | connect again by hand | connects again by itself |
| Speech | the phone makes the sound when it is needed | the sound files are made in advance |
| Several sentences without a pause | word by word | finds the sentences in the row |
| Wrong sign | is spoken | tap it to take it out |
| Offline queue | one value every 5 s | about one value per second, at most 28 per minute |
| Answer lost after sending | value can be saved twice | looks in the feed before sending again |
| Adafruit IO key | in the app's blocks | typed in Settings, encrypted |
| Warnings | battery | battery, Bluetooth off, silent glove, wrong baud rate, phone volume off, no English voice, wrong key |

## Where is it in the code

| Question | File |
|---|---|
| Which lines come from the glove? | `lib/core/glove_message.dart` |
| Bytes to complete lines | `lib/core/line_reader.dart` |
| Signs to an English sentence | `lib/core/sentence_book.dart` |
| The pause that ends a sentence | `lib/core/sentence_builder.dart` |
| **The alert part** (all warnings) | `lib/core/alerts.dart` |
| Battery: red below 3.6 V | `lib/core/battery.dart` |
| Bluetooth: connecting and connecting again | `lib/services/glove_link.dart`, `GloveBluetooth.kt` |
| Adafruit IO and the offline queue | `lib/services/cloud_log.dart` |
| Speech | `lib/services/speaker.dart`, `SpeechVoice.kt` |
| Response times and online share | `lib/core/test_numbers.dart` |
| What happens when a word arrives | `_onLine` and `_say` in `lib/app_model.dart` |
| Screens | `lib/ui/` |

The Kotlin files are in `android/app/src/main/kotlin/com/signova/app/`.

## How it works

```
glove (STM32, model) -> HC-05 -> GloveBluetooth.kt -> GloveLink -> AppModel
                                                                    |-> SentenceBuilder -> SentenceBook
                                                                    |-> Speaker -> SpeechVoice.kt
                                                                    |-> history (file on the phone)
                                                                    |-> CloudLog -> Adafruit IO
```

A sentence leaves the online queue only after Adafruit IO has confirmed it. The queue is the
history itself, saved on the phone after every change, so it survives closing the app.

## What was checked

Checked on 27 December 2026, all on a computer:

- 111 tests of the app's logic and screens, with a simulated glove and a local copy of Adafruit IO:
  `flutter test`.
- 23 tests of the Android part on a simulated Android 7, 12 and 16:
  `cd android`, then `./gradlew :app:testDebugUnitTest` (after the first build).
- The finished app on an emulated Android 7 phone: it starts, makes its sound files, speaks, keeps
  the key encrypted, and has everything again after a restart.
- The real Adafruit IO, only with a wrong key and a wrong username: the app shows the right message.

Not checked yet: a real phone, the real glove with its HC-05, and saving with a real Adafruit IO key.
The response times are therefore not known either. Measure them with the glove
(Settings, Test numbers) before writing them on the poster.

## Build it yourself

1. Install Flutter 3.50 and Android Studio.
2. In this folder: `flutter pub get`, then `flutter test`, then `flutter build apk --release`.
3. To make an update that installs over the old app, use the same signing key: put `signova.jks` and
   `key.properties` in the `android` folder. Keep both private.

## Licences

The font is Atkinson Hyperlegible Next by the Braille Institute (SIL Open Font License, in
`assets/fonts/OFL.txt`). The hand picture is "sign language" from Google's Material Icons (Apache 2.0).
