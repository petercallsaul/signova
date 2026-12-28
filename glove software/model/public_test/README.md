# The model tested on a public glove dataset (not Signova's data)

This shows how well the method works on real recordings of 25 people, before your own dataset exists.
**Do not present these numbers as Signova's accuracy.** You can say: "We first tested our code on a public dataset."

- Source: ASL Sensor Dataglove Dataset, Md. Ahasan Atick Faisal, [figshare 20031017](https://figshare.com/articles/dataset/ASL-Sensor-Dataglove-Dataset_zip/20031017).
  Another glove with five 2.2" flex sensors and an MPU-6050; 25 people, 40 signs, 10 tries each.
  [Paper](https://doi.org/10.1038/s41598-022-25108-2). The page names no licence, so cite it and do not publish the CSV file here again.
- `public_glove_7signs.csv`: the 7 signs that are also on the Signova list, all 25 people, turned into our 7 numbers: median of
  the stillest 0.5 s of each try. The dataset has no flat/fist calibration, so each finger was scaled between that person's 3rd and 97th percentile.
- `results_nn/`: made by `train_nn.py`, exactly as for your own data: 97.1% for people the model knows, 93.3% for new people.
- `results/`: the same data with the 3-NN alone (`train_test_knn.py`).

To try the glove, install the starter model in `../starter` instead: it knows all 20 signs, not only these 7.
