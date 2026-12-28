# Signova model: record, train, install, test

**Easiest way:** double-click `START_SIGNOVA.bat` in the main folder (or `py start.py` here). It does steps 0 to 5 below, one after the other,
and tells you what to do. Close it whenever you like: nothing that was recorded is lost, and it goes on where you stopped.

| File | What it does |
|---|---|
| `start.py` | Leads through everything: install, check the sensors, record, train, test. Keeps notes in `glove_log.txt`. |
| `install.py` | Puts the firmware or a model on the glove. Saves a backup of the board first. |
| `record_signs.py` | Records your dataset from the glove, and shows how to hold each sign. |
| `train_nn.py` | Trains the model, tests it on samples it never saw, compares other models, writes `results_nn\` and `model.hex`. |
| `live_test.py` | Tests the finished glove live, saves every try in `live_test.csv`, prints the accuracy. |
| `signova_knn.py` | The shared rules: stillness, the numbers of a sample, distance, 3-NN. |
| `firmware/Core/Src/knn.c` | The same model in C, on the glove. |

**One sample** = the median over 0.5 s (25 readings at 50 Hz) of the 5 calibrated fingers (0 open, 1 bent)
plus the hand's pitch and roll, taken when the hand is still: the gyroscope turns slower than 20 deg/s and
no finger moves more than 0.10 during that half second. Every finger reading is itself the mean of the last 20 ms,
which removes the 50 Hz hum that the wires pick up from the mains. Pitch and roll are then turned into the hand's direction (x fingertips,
y thumb, z back of the hand), so the model works with 8 numbers: 5 fingers and 3 for the direction.

**How the model decides**
1. A small neural network (8 inputs, hidden layers of 32 and 16, one output per sign) gives every sign a confidence. ReLU between the layers, softmax at the end, trained with cross-entropy loss.
2. The 3-NN finds the 3 most similar recorded samples (straight-line distance between the 8 numbers); each one votes for its sign.
3. Score = 70% network confidence + 30% share of the votes. The best score wins.
4. If the best score is under 50%, or even the nearest recorded sample is far away, the glove says nothing.

## 0. Install once on the computer (PowerShell)

```powershell
py -m pip install pyserial numpy scikit-learn matplotlib
```

Open PowerShell in this folder (`model\knn`). STM32CubeIDE or STM32CubeProgrammer must be installed too.

## 1. Put the firmware on the glove (once)

Connect the board with an ST-Link, or with its USB cable in boot mode: switch the battery off, hold BOOT0 while you plug the cable in, let go.
The button is needed only this first time. Later the installer restarts the glove in boot mode through the USB cable.

```powershell
py install.py check
py install.py firmware ..\..\firmware\signova_firmware.hex
```

- The whole flash is first saved in `backups\`. `py install.py restore backups\<file>.bin` puts the old program back.
- `signova_firmware.hex` expects the wiring and the 25 MHz crystal of `firmware/CUBEMX_CHECKLIST.md`.
- To build it in your own project instead: copy `signova.c` and `knn.c` to `Core/Src`, and `signova.h`, `knn.h` and `model_file.h` to `Core/Inc`; remove any `SIGNOVA_MODE=...` from the preprocessor settings; build and flash.
- `start.py` then lets the glove test the contact of its own wires. It names a loose finger sensor and its pin, and says which wire of the
  motion sensor to look at. While the motion sensor is silent it keeps watching, and goes on as soon as you have pushed the wire in.
- After it starts, the glove streams its readings over USB. Three slow blinks at power-on mean "no model yet": normal at this point.
- To try all 20 signs right away, install the starter model: `py install.py model ..\starter\model.hex`. It is not made from your glove,
  so expect mistakes and do not show its accuracy. See `..\starter\README.md`.

## 2. Record

```powershell
py record_signs.py
py record_signs.py --port COM5 --wearer A
```

The first line lists the serial ports. The glove is the "USB Serial Device" or "STMicroelectronics Virtual COM Port".
Close every serial terminal first: only one program can open the port.

- It starts with a calibration: open hand, then a tight fist when it says so. The CAL line is saved in `calibration_log.csv`: that is your calibration evidence.
  Without the computer, hold KEY: LED blinks = open hand, LED on = fist.
- Fix the motion sensor (MPU-6050) before the first recording. It has to sit in the same place in every recording and at the exhibition.
  The best place is the back of the hand. On the forearm it works too, but it cannot see a bent wrist: keep the wrist straight in every sign.
- Each prompt says how to hold the sign. The wearer holds it still, the operator presses Enter; wait for `saved`.
- The glove recognises the still hand, not the movement. Signs that differ only in movement need different holds, for example
  SORRY with the thumb across the fist and HELP with the thumb straight up. Hold every sign the same way in every round.
- After round 1 the script warns about signs that look the same to the glove and about a finger sensor that does not react.
  Type the names of the signs to record again with a different hold, or press Enter to go on.
- REST: relax the hand in a different natural position each round (lap, table, hanging). The glove learns it so it stays silent.
- Type `r` to redo the last row, `q` to stop. Run the same command again to carry on: recorded rows are skipped.
- 21 signs x 10 rounds is about 25 to 30 minutes per wearer.
- Then the second wearer: `py record_signs.py --port COM5 --wearer B`. Two wearers with 10 rounds each give the test described on the poster (80 test samples).
- If there is time, add a third teammate: `py record_signs.py --port COM5 --wearer C --rounds 5`.
- What to expect, from a simulation with the public data (20 signs, 2 wearers): 8 training rounds gave 98% for the two wearers and
  75% for strangers; 4 rounds gave 95% and 73%. A third person with 5 rounds raised strangers to 77%. So the people who recorded should give the demo.
- If "the hand was never still for 0.5 s" keeps coming up, raise `GYRO_STILL` or `FINGER_STILL` in `signova_knn.py`; the model file carries the new values to the glove.

## 3. Train and test

```powershell
py train_nn.py dataset.csv --extra ..\starter\starter_dataset.csv --choose
```

`--extra` also trains the network on the starter samples (public dataset and sign sheet). They are never used to test it. `--choose` leaves
them out by itself when the tests on your own recordings are better without them; the results say so. It decides without
rounds 9 and 10, so test 1 stays a test that had no influence on the model.

Everything goes into `results_nn\`: `results.txt`, `predictions.csv`, `confusion_matrix.png`, `per_sign_accuracy.png`,
`loss_curve.png` and `model.hex`. What the numbers mean:

- **1. Hold-out test**: trained without rounds 9 and 10, tested on them. This is your "AI model on the test set" result. With 5 rounds use `--test-rounds 5`.
- **2. Known wearers**: every round is tested once by a model that never saw it. The per-sign table and the confusion matrix come from this.
- **3. New wearer**: trained without one person, tested on that person. Expect it to be lower; say so honestly when asked "does it work for me?".
- **Which model is best?** The same tests for the 3-NN alone, for networks with 1, 2 and 3 hidden layers, and for the two together.
- **When to stay silent**: raise `--min-score` for fewer wrong words and more silence.
- The 95% range shows how far the measured accuracy can be from the real one. Fewer tests, wider range.

"Silent" counts as wrong in every accuracy. REST is left out of the sign accuracy and reported on its own.

## 4. Put the model on the glove

```powershell
py install.py model results_nn\model.hex
```

Calibrate after every power-on, with KEY or at the start of each script (the calibration is not saved). The phone then receives lines like
`WORD:WATER:97:0.900` (sign, confidence in %, decision time in ms). On USB the same decision looks like
`NN,WATER,97%,d=0.084,t=900us`; the t value is your measured decision time. After recording more, repeat steps 3 and 4.

## 5. Measure the live accuracy

```powershell
py live_test.py --port COM5 --wearer A
py live_test.py --port COM5 --wearer B
py live_test.py --report
```

20 signs x 10 tries per wearer, in random order (`--tries 5` for a shorter test). Every try is saved, wrong ones too.
The report is the live result to show.

## 6. What to have open at the exhibition

- `knn.c`: `network`, `three_nn` and `classify` are the four steps above, in C on the glove.
- `dataset.csv`, `calibration_log.csv`, and `results.txt`, `confusion_matrix.png`, `loss_curve.png` from `results_nn\`.

## Only the 3-NN (backup)

`py train_test_knn.py dataset.csv` tests the 3-NN alone and writes `results\knn_model.h`. Copy it to `Core/Inc`, add
`SIGNOVA_MODE=3` to the preprocessor settings, build and flash. `live_knn.py` runs the 3-NN live on the computer from the glove's stream.
