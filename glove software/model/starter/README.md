# Starter model: all 20 signs, before your own recording

Install it to try the whole chain (glove, Bluetooth, phone) with every sign on your list. From `model\knn`:

```powershell
py install.py model ..\starter\model.hex
```

**It was not recorded with Signova. Do not show it, or its accuracy, as Signova's result.**
Replace it with the `model.hex` made from your own `dataset.csv`.

## What it is made of

| Signs | Fingers | Hand direction |
|---|---|---|
| HELLO, THANK-YOU, PLEASE, SORRY, YES, NO, ME | real recordings of the same sign | recorded |
| WATER, SEE, BATHROOM | real recordings of the letters W, V and T, the same hand position | recorded |
| CALL, HELP, WHERE, FINISH, DOCTOR, FRIEND, WANT, EAT, I-LOVE-YOU, SICK | real recordings of the same hand shape, for example the letter Y for CALL | expected, from the sheet |
| REST | invented: a relaxed hand | invented |

- Recordings: ASL Sensor Dataglove Dataset, Md. Ahasan Atick Faisal, [figshare 20031017](https://figshare.com/articles/dataset/ASL-Sensor-Dataglove-Dataset_zip/20031017), 25 people. Another glove, with five 2.2" flex sensors and an MPU-6050. [Paper](https://doi.org/10.1038/s41598-022-25108-2).
  The page names no licence, so cite it and do not publish the CSV files here again.
- Sheet: your [ASL Sign Database](https://claude.ai/artifact/PMFiHjVqjKdQ6SPYpJjott). Its finger and accelerometer values are expected positions, not recordings.
- THANK-YOU and SORRY are in it twice: as recorded, and as `record_signs.py` asks you to hold them.

## How good it is (`results.txt`)

- On the 10 signs with real recordings, 89% right for people the model never saw.
- For the other 10, expect about 61%. That is what signs put together the same way reached when tested on real recordings.
- On your glove it can be lower: other sensors and other hands.

## The motion sensor must point the same way

`start.py`, step 1 checks this, and which sensor is on which finger, and makes the starter again for your glove when it has to. By hand:
with the glove on, watch the stream: `py -m serial.tools.miniterm COM5 115200` (Ctrl+] to stop).

| Hold the hand | Number 6 (accX) | Number 7 (accY) | Number 8 (accZ) |
|---|---|---|---|
| fingertips up | near 1 | near 0 | near 0 |
| thumb up, hand level | near 0 | near 1 | near 0 |
| palm down | near 0 | near 0 | near 1 |

If another number reaches 1, make the starter again for your glove. Example: number 7 is near 1 with the fingertips up,
number 6 is near -1 with the thumb up, number 8 is near 1 with the palm down:

```powershell
py ..\starter\make_starter.py --mount y,-x,z
```

Your own recordings do not need this. They are right for any mounting, as long as the sensor stays where it is.

## Together with your own recordings

```powershell
py train_nn.py dataset.csv --extra ..\starter\starter_dataset.csv --choose
```

The starter samples then help to train the network. They are never used to test it, and never stored on the glove.
In a simulation they gave other people 1 to 4 points more, and cost the team's own wearers about half a point. `results.txt` shows
what they do on your glove, and `--choose` leaves them out when they do not help.
If you use them, say so on the poster: "trained on our own recordings and a public dataset (Faisal et al., 2022)".
