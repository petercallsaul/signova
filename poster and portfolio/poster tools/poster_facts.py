"""Collect the measured numbers for the poster.

    python poster_facts.py --kit "../glove software/model/knn" --typed measurements.json --out facts.json

Reads, from the kit folder: dataset.csv and results_nn/results.txt (recorded signs and their test) and live_test.csv.
Reads, from measurements.json: what people measured by hand (filmed times, weights, saved words, unwanted words).
Everything that does not exist yet is left out, and make_poster.py prints a yellow mark there."""
import argparse
import csv
import json
import os
import re
import sys
import warnings
from collections import Counter

ap = argparse.ArgumentParser(description="Collect the measured numbers for the poster.")
ap.add_argument("--kit", required=True, help="the folder model/knn with dataset.csv, results_nn and live_test.csv")
ap.add_argument("--extra", help="the other glove's samples that were given to train_nn.py (default: ../starter/starter_dataset.csv)")
ap.add_argument("--typed", help="measurements.json")
ap.add_argument("--test-rounds", default="9,10")
ap.add_argument("--out", default="facts.json")
args = ap.parse_args()
sys.path.insert(0, os.path.abspath(args.kit))
import numpy as np                      # noqa: E402
import train_nn                         # noqa: E402
from signova_knn import REST, load_dataset  # noqa: E402

facts, notes = {}, []


def path(*p):
    return os.path.join(args.kit, *p)


# ---------------------------------------------------------------- Trial 1 and Trial 2: the recorded test samples
def held_out_test(rows, extra, fingers_only):
    """(right answers, all answers, pairs that were mixed up) on the test rounds, with the glove's own rules"""
    held = {int(t) for t in args.test_rounds.split(",")}
    noise = train_nn.ANGLE_NOISE
    if fingers_only:
        rows, extra = ([dict(r, x=list(r["x"][:5]) + [0.0, 0.0]) for r in q] for q in (rows, extra))
        train_nn.ANGLE_NOISE = 0.0
    try:
        train, test = [r for r in rows if r["attempt"] not in held], [r for r in rows if r["attempt"] in held]
        if not train or not test:
            sys.exit(f"dataset.csv has no samples in round {args.test_rounds}, or only those")
        m = train_nn.Model(train, (32, 16), extra)
        said = train_nn.decide(m, m.look(test), 0.3, 0.5, 1.5)
    finally:
        train_nn.ANGLE_NOISE = noise
    pairs = [(r["sign"], s) for r, (s, _) in zip(test, said) if r["sign"] != REST]
    wrong = Counter(tuple(sorted(p)) for p in pairs if p[1] not in (None, p[0], REST))
    n_train = sum(r["sign"] != REST for r in train)
    return sum(a == b for a, b in pairs), len(pairs), n_train, wrong


if os.path.exists(path("dataset.csv")) and os.path.exists(path("results_nn", "results.txt")):
    rows = load_dataset(path("dataset.csv"))
    report = open(path("results_nn", "results.txt"), encoding="utf-8", errors="replace").read()
    used = "The network was also trained on" in report
    extra = load_dataset(args.extra or path("..", "starter", "starter_dataset.csv")) if used else []
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        ok, n, n_train, wrong = held_out_test(rows, extra, False)
        ok1, _, _, wrong1 = held_out_test(rows, extra, True)
    line = re.search(r"1\. Hold-out test.*?: (\d+)/(\d+) =", report)
    if not line or (int(line[1]), int(line[2])) != (ok, n):
        sys.exit(f"results.txt says {line[0] if line else 'nothing'} but the same test gives {ok}/{n} here. "
                 "Was the model trained on this dataset.csv, with the usual options?")
    facts["test"] = {"right": ok, "n": n, "train": n_train, "fingers_right": ok1,
                     "confused": list(wrong1.most_common(1)[0][0]) if wrong1 else None}
    facts["extra_used"] = used
    wearers = sorted({r["wearer"] for r in rows})
    notes.append(f"Trial 1 (fingers only) {ok1}/{n}, Trial 2 (fingers and direction) {ok}/{n}, trained on {n_train}, "
                 f"wearers {', '.join(wearers)}, other glove's samples {'used' if used else 'not used'}")
    notes.append("  mixed up in Trial 1: " + (", ".join(f"{a} and {b} x{k}" for (a, b), k in wrong1.most_common(5)) or "no pair"))
    notes.append("  mixed up in Trial 2: " + (", ".join(f"{a} and {b} x{k}" for (a, b), k in wrong.most_common(5)) or "no pair"))
    signs = {r["sign"] for r in rows} - {REST}
    if len(wearers) != 2 or len(signs) != 20:
        notes.append(f"! The poster says 2 wearers and 20 signs, the recordings have {len(wearers)} and {len(signs)}: change the text")
    if ok1 >= ok:
        notes.append("! The direction of the hand did not help here: Trial 1 and Trial 2 need another text")
else:
    notes.append("No recordings with results yet (dataset.csv, results_nn/results.txt)")

# ---------------------------------------------------------------- live test on the glove
if os.path.exists(path("live_test.csv")):
    live = list(csv.DictReader(open(path("live_test.csv"), newline="")))
    who = sorted({r["wearer"] for r in live})
    count = Counter((r["wearer"], r["sign"]) for r in live)
    good = Counter((r["wearer"], r["sign"]) for r in live if r["correct"] == "1")
    signs = sorted({r["sign"] for r in live})
    tries = min(count.values()) if count else 0
    if len(who) == 2 and len(signs) == 20 and len(count) == 40 and len(set(count.values())) == 1:
        facts["live"] = {"tries": tries, "signs": {s: [good[who[0], s], good[who[1], s]] for s in signs},
                         "right": sum(good.values()), "n": len(live),
                         "A": [sum(good[who[0], s] for s in signs), tries * 20], "B": [sum(good[who[1], s] for s in signs), tries * 20]}
        us = [float(r["decision_us"]) for r in live if r["decision_us"]]
        facts["decision_ms"] = round(float(np.mean(us)) / 1000, 2) if us else None
        notes.append(f"Live test {sum(good.values())}/{len(live)}, {tries} tries of each sign by {who[0]} and by {who[1]}")
        bad = Counter((r["sign"], r["glove_said"]) for r in live if r["correct"] != "1")
        notes.append("  most common mistakes: " + (", ".join(f"{a} -> {b} x{k}" for (a, b), k in bad.most_common(6)) or "none")
                     + ". Write the most common one, and why, as \"mistake\" in measurements.json")
    else:
        notes.append(f"! Live test not complete: {len(live)} tries, wearers {', '.join(who) or 'none'}, {len(signs)} of 20 signs, "
                     f"{len(count)} of 40 pairs, tries of each from {tries} to {max(count.values(), default=0)}")
else:
    notes.append("No live test yet (live_test.csv)")

# ---------------------------------------------------------------- measured by hand
if args.typed:
    typed = json.load(open(args.typed, encoding="utf-8"))
    trials = typed.pop("filmed_trials", None)      # [[hand stops, word on screen, speech starts], ...] in seconds of the video, null = not clear
    if isinstance(trials, str):                    # or the name of times.csv from read_times.py; a word with a note is not clear
        cols = ("hand_stops_s", "word_appears_s", "speech_starts_s")
        with open(os.path.join(os.path.dirname(os.path.abspath(args.typed)), trials), newline="") as f:
            trials = [[float(r[c]) for c in cols] if all(r[c] for c in cols) and not r["note"].strip() else [None] * 3 for r in csv.DictReader(f)]
    if trials:
        clear = [t for t in trials if len(t) == 3 and None not in t]
        late = [i + 1 for i, t in enumerate(trials) if len(t) == 3 and None not in t and not t[0] < t[1] <= t[2]]
        if late:
            sys.exit(f"Filmed trials {late}: the order must be hand stops, word, speech. Read those videos again")
        if len(clear) >= 3:
            facts["response"] = {"word": [round(t[1] - t[0], 3) for t in clear], "speech": [round(t[2] - t[0], 3) for t in clear], "filmed": len(trials)}
            notes.append(f"Filmed trials: {len(clear)} clear of {len(trials)}")
    for k, v in typed.items():
        if v not in (None, "", [], {}):
            facts[k] = v
    w = facts.get("weight")
    if w and abs(w["glove"] + w["forearm"] + w["straps"] - w["whole"]) > 4 * w["scale"]:
        notes.append(f"! The parts add up to {w['glove'] + w['forearm'] + w['straps']:.1f} g, the whole glove weighs {w['whole']} g: weigh again")

json.dump(facts, open(args.out, "w"), indent=1)
print("\n".join(notes))
print("written:", args.out, "with", ", ".join(k for k, v in facts.items() if v is not None) or "nothing")
