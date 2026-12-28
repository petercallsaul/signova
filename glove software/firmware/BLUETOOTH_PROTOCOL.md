# What the glove sends to the phone (MODE_KNN or MODE_NN)

HC-05, serial port profile, 9600 baud, 8N1. Plain ASCII, one message per line, each line ends with `\n` (no `\r`).
Source: `Core/Src/signova.c` (`knn_report`, `Signova_Init`, `Signova_Loop`).

| Line | When | Fields |
|---|---|---|
| `READY` | Once, at the end of start-up. A phone that connects later misses it. | none |
| `WORD:WATER:100:0.214` | Once per hold, when the hand has been still for 0.5 s after moving and the sign is recognised | sign, confidence, decision time |
| `BAT:3.92` | About every 10 s | battery volts, 2 decimals |

- **Sign:** upper case, may contain `-` (`THANK-YOU`, `I-LOVE-YOU`), never `:`.
- **Confidence:** a whole number from 0 to 100. In MODE_NN it is the combined score of the network and the 3-NN; words under 50 are not sent (the limit is `--min-score` in `train_nn.py`). In MODE_KNN it is the share of the 3 neighbours that agree (33, 66 or 100).
- **Decision time:** how long the model took on the STM32, in **milliseconds**, 3 decimals. It is not a distance.
- REST and unsure readings send nothing. The same sign can come twice in a row if the hand moved in between.
- `CAL,...`, `ERR,...`, `KNN,...`, `NN,...`, `MODEL,...`, `SIGNOVA,...` and `WIRES,...` lines go to the USB port only, never to Bluetooth.
- The phone sends nothing to the glove; the firmware does not read from the HC-05.
- `BAT` means something only if the battery divider is wired to PB1.
- Without a model on the glove, only `READY` and `BAT` are sent. In MODE_COLLECT only `BAT`.
