# Signova software (recognition on the glove)

The chip on the glove's board is an **STM32F401** (256 KB flash, 64 KB RAM, 84 MHz), read from the board itself on 27 December 2026.
The firmware file runs on it and also on the STM32F411. The installer reads which chip is there and refuses firmware that does not fit.

| Folder | What it is |
|---|---|
| `firmware/` | Code for the glove, and `signova_firmware.hex`, ready to install. It reads 5 flex sensors and the MPU-6050 at 50 Hz, streams the readings for recording, recognises signs with the model, and sends words to the phone. |
| `model/knn/` | Everything on the computer side: record, train, install, test. **Start with `README_KNN.md`.** |
| `model/starter/` | A model that knows all 20 signs, to try the glove before your own recording. Made from a public glove dataset and your ASL Sign Database sheet. Not Signova's result. |
| `model/public_test/` | How well the method works on the public dataset (7 signs, 25 people). Not Signova's result. |
| `model/MODEL_GUIDE.md` | The Edge Impulse alternative. Not needed. |
| `app/` | The MIT App Inventor app: designer table, every block, and `sentences.csv` (the 20 test sentences). |

Data path: sensors → STM32 (read, calibrate, wait until the hand is still for 0.5 s, model) →
`WORD:SIGN:conf:ms` over HC-05 → phone app → Adafruit IO cloud log.

**Easiest way, on Windows:** extract the zip, double-click `START_SIGNOVA.bat`, and connect the board when it asks. It installs everything
on the glove, checks the sensors, and leads through recording, training and testing.

By hand, the order is: install the firmware once → `record_signs.py` → `train_nn.py` → `install.py model` → `live_test.py`.
The model is its own file in the glove's flash, so a new model never needs a new firmware.
