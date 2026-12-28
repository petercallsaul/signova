# Signova software (STM32F411 + Edge Impulse + MIT App Inventor)

| Folder | What it is |
|---|---|
| `firmware/` | STM32CubeIDE code: reads 5 flex sensors + MPU-6050 at 50 Hz, calibrates, streams data for training (MODE_COLLECT) or runs the AI model and sends words to the phone (MODE_INFER). Start with `main_c_additions.txt`. |
| `model/MODEL_GUIDE.md` | How to record the dataset, build and test the Edge Impulse model, and deploy it to the STM32. |
| `app/` | MIT App Inventor app: designer table, every block, and `sentences.csv` (the 20 test sentences). |

Data path: sensors → STM32 (calibrate, 1.5 s window, model) → `WORD:SIGN:conf:ms` over HC-05 →
app (sentence, speech, history) → Adafruit IO cloud log.

Order of work: firmware in MODE_COLLECT → record data → train → deploy (MODE_INFER) → app.
