# Signova AI model (Edge Impulse → STM32)

> The team's model is in `model/knn/` (see `README_KNN.md`). This guide describes the Edge Impulse alternative.

The model runs **on the glove** (edge AI). It reads a 1.5 s window of the 11 sensor
axes and picks one of 32 classes: the 31 ASL signs in the ASL Sign Database plus `IDLE`.

## 1. Record the data (firmware in MODE_COLLECT)
1. Flash the firmware built with `SIGNOVA_MODE=1` (MODE_COLLECT) in the preprocessor settings.
2. Power on with the hand **still for 2 s** (gyroscope offset), then hold **KEY**:
   LED blinks → hand **flat** 2 s → LED on → **fist** 2 s. The `CAL,...` line it prints is
   your calibration evidence for the logbook.
3. On the PC install Node.js, then: `npm install -g edge-impulse-cli`
4. Run `edge-impulse-data-forwarder --frequency 50`. It finds 11 axes. Name them exactly:
   `flex_t,flex_i,flex_m,flex_r,flex_p,accX,accY,accZ,gyrX,gyrY,gyrZ`
5. In Edge Impulse Studio > Data acquisition: sample length **2000 ms**, label = the **Sign**
   column of the database exactly (`HELLO`, `THANK-YOU`, `IDLE`, ...). Do one sign per sample.
6. Target: **40 samples per sign** (10 from each of 4 signers, on 2+ days). Log every session in
   the Recording log sheet. Keep **one signer's** samples only in the test set.

## 2. Build the impulse
| Setting | Value |
|---|---|
| Window size / increase | 1500 ms / 250 ms |
| Frequency | 50 Hz, zero-pad ON |
| Block 1: Flatten | axes flex_t…flex_p; average, min, max, RMS, stdev |
| Block 2: Flatten | axes accX, accY, accZ; average, min, max (keeps palm-up vs palm-down) |
| Block 3: Spectral analysis | all 6 IMU axes; low-pass 8 Hz, FFT 64 |
| Learning block | Classification (Keras) |

Neural network: Dense 40 → Dropout 0.2 → Dense 20 → output; 150 epochs, learning rate 0.0005,
validation 20%, **Auto-balance dataset ON**.

## 3. Check it (evidence for DR1 and DR3)
- **Model testing** on the held-out signer → take a screenshot of the confusion matrix and the
  per-class F1 table (DR1 needs ≥ 85%, DR3 needs every sign ≥ 80%).
- If two signs mix (watch YES/BATHROOM and SORRY/HELP), record 10 more clean samples of each, or
  swap one for a reserve sign from the database.
- In **Deployment**, compare *Quantized (int8)* vs *Unoptimized (float32)* accuracy. Use int8 if it
  loses less than 2%; it is faster and smaller.

## 4. Put it on the glove
1. Deployment > **Cube.MX CMSIS-PACK** > Build. Download the `.pack`.
2. STM32CubeIDE: open the `.ioc` > Software Packs > Manage > From Local > install the pack,
   then Select Components > tick it. Generate code.
3. Right-click the project > **Convert to C++**. Add `ei_glue.cpp`, `signova.c/.h`.
4. Add `SIGNOVA_MODE=2` to the preprocessor symbols (C and C++). Build and flash.
5. With the phone paired, each sign now arrives as `WORD:<SIGN>:<confidence>:<inference ms>`.
   Note the inference time and the RAM/flash numbers from Edge Impulse for the model card.

## Model card (fill in for the exhibition)
Inputs: 11 axes × 75 samples · Classes: 32 · Samples: ___ · Signers: ___ · Test accuracy: ___ %
· Weakest sign: ___ (F1 ___) · Inference time on the STM32F401: ___ ms · RAM ___ KB · Flash ___ KB
