"""Make the starter model: all 20 Signova signs, before your own recording exists.

    py make_starter.py

It combines two datasets:
  - public_glove.csv: real recordings of 25 people with another glove (Faisal et al., 2022). It has 7 of our
    signs, and letters with the same hand shape as our other signs (W = WATER, V = SEE, T = BATHROOM, ...).
  - the ASL Sign Database sheet: the hand shape of every sign, and where the hand points.
10 signs are real recordings of the same still hand position. The other 10 are put together: the fingers of
real people making that hand shape, turned to the hand direction in the sheet. REST is invented.
Writes starter_dataset.csv, results.txt and model.hex. Nothing in here was recorded with Signova.
"""
import argparse
import csv
import os
import sys
import warnings

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "knn"))
from signova_knn import COLUMNS, REST, accuracy_text, load_dataset  # noqa: E402
import train_nn as nn  # noqa: E402

TRIES = [1, 4, 7, 10]       # the tries of every person that go into the starter
PERSON_TILT, TRY_TILT = 18, 7     # put-together signs: how much people, and their tries, differ, in degrees
RULE = (0.3, 0.5, 1.5)      # same decision rule as train_nn.py

# sign: one or more holds. A hold is (public signs that give the fingers, hand direction or None = as recorded).
# Direction: x = fingertips up, y = thumb up, z = back of the hand up (palm down).
HOLDS = {
    "HELLO": [("hello", None)], "PLEASE": [("please", None)], "YES": [("yes", None)], "NO": [("no", None)],
    "ME": [("me", None)], "WATER": [("w", None)], "SEE": [("v", None)], "BATHROOM": [("t", None)],
    # as recorded, and as record_signs.py asks for it
    "THANK-YOU": [("thankyou", None), ("thankyou", (0.3, 0, -0.95))],
    "SORRY": [("sorry", None), ("s a a a a", (0.4, 0.9, 0))],
    # put together: hand shape and direction from the sheet
    "CALL": [("y", (0.3, 1, 0))], "HELP": [("y a a a a", (0, 1, 0))], "WHERE": [("me", (0.7, -0.7, 0))],
    "FINISH": [("goodbye", (0.1, 0, 1))], "DOCTOR": [("m", (-0.3, 0, 1))], "FRIEND": [("x", (0, 0, -1))],
    "WANT": [("c", (0, 0, -1))], "EAT": [("o", (0.6, 0, 0.8))], "I-LOVE-YOU": [("l l l l y", (1, 0, 0))],
    "SICK": [("goodbye goodbye c goodbye goodbye", (0.9, 0.5, 0))],
}
RECORDED = {"HELLO": "hello", "THANK-YOU": "thankyou", "PLEASE": "please", "SORRY": "sorry", "YES": "yes",
            "NO": "no", "ME": "me", "WATER": "w", "SEE": "v", "BATHROOM": "t"}
# to measure how good a put-together sign is: 7 signs that we do have, put together from letters
CHECK = {"HELLO": [("b", (1, 0, 0))], "THANK-YOU": [("goodbye", (0.7, 0, -0.7))], "PLEASE": [("goodbye", (0.7, 0.7, 0))],
         "SORRY": [("a", (0.4, 0.9, 0))], "YES": [("s", (1, 0, 0))], "NO": [("l h h h h", (0.7, 0, 0.7))],
         "ME": [("d", (0, 0.7, 0.7))]}


def tilted(g, rng, degrees):
    """The direction g, turned by a random angle"""
    side = rng.normal(size=3)
    side -= side @ g * g
    a = np.radians(rng.normal(0, degrees))
    return np.cos(a) * g + np.sin(a) * side / np.linalg.norm(side)


def pitch_roll(g):
    return [np.degrees(np.arctan2(-g[0], np.hypot(g[1], g[2]))), np.degrees(np.arctan2(g[1], g[2]))]


def make_rows(public, people, holds):
    """public: {(person, public sign, try): 7 numbers}"""
    out = []

    def add(person, sign, attempt, x):
        out.append({"wearer": person, "sign": sign, "attempt": attempt, "time": "starter", "x": [float(v) for v in x]})
    for person in people:
        for s, sign in enumerate(sorted(holds)):
            habit, change = np.random.default_rng([int(person[-2:]), s]), np.random.default_rng([int(person[-2:]), s, 1])
            for shapes, direction in holds[sign]:
                shapes = (shapes.split() * 5)[:5]
                if direction:                      # this person's own way of turning the hand
                    g = tilted(np.array(direction) / np.linalg.norm(direction), habit, PERSON_TILT)
                for attempt in TRIES:
                    x = [public[person, p, attempt][i] for i, p in enumerate(shapes)]
                    x += pitch_roll(tilted(g, change, TRY_TILT)) if direction else public[person, shapes[0], attempt][5:]
                    add(person, sign, attempt, x)
        rng = np.random.default_rng([int(person[-2:]), 99])
        for attempt, g in zip(TRIES, ((-1, 0, 0), (0, 0, 1), (-0.6, 0.3, 0.7), (-0.9, 0.3, 0))):   # hanging, on a table, on the lap
            x = np.clip(rng.uniform(0.15, 0.5) + rng.normal(0, 0.1, 5), 0, 1)
            add(person, REST, attempt, [*x, *pitch_roll(tilted(np.array(g) / np.linalg.norm(g), rng, 15))])
    return out


def turned(rows, mount, fingers):
    """For a glove whose sensors are mounted another way. mount: the sensor axes that point to the fingertips,
    to the thumb and out of the back of the hand, for example y,-x,z. fingers: which of the glove's five finger
    sensors sits on the thumb, index, middle, ring and pinky, for example 5,4,3,2,1"""
    for r in rows:
        bent = r["x"][:5]
        for value, sensor in zip(bent, fingers.split(",")):
            r["x"][int(sensor) - 1] = value
        p, q = np.radians(r["x"][5:])
        g = np.zeros(3)
        for value, axis in zip((-np.sin(p), np.cos(p) * np.sin(q), np.cos(p) * np.cos(q)), mount.split(",")):
            g["xyz".index(axis[-1])] = -value if axis.startswith("-") else value
        r["x"][5:] = [float(v) for v in pitch_roll(g)]
    return rows


def main():
    ap = argparse.ArgumentParser(description="Make the 20-sign starter model.")
    ap.add_argument("--mount", default="x,y,z", help="sensor axes that point to the fingertips, the thumb and out of the "
                                                     "back of the hand (default x,y,z, as in the sheet)")
    ap.add_argument("--fingers", default="1,2,3,4,5", help="the finger sensors of thumb to pinky (default 1,2,3,4,5)")
    ap.add_argument("--no-test", action="store_true", help="only make the model, without the accuracy tests")
    args = ap.parse_args()
    public_rows = load_dataset(os.path.join(HERE, "public_glove.csv"))
    public = {(r["wearer"], r["sign"], r["attempt"]): r["x"] for r in public_rows}
    people = sorted({r["wearer"] for r in public_rows})
    name = {v: k for k, v in RECORDED.items()}
    report = []

    def say(s=""):
        print(s, flush=True)
        report.append(s)

    def test(holds, signs):
        """Five groups of 5 people: train on the others, test on real recordings of these"""
        res = []
        for i in range(5):
            m = nn.Model(make_rows(public, [p for n, p in enumerate(people) if n % 5 != i], holds), (32, 16))
            te = [{**r, "sign": name[r["sign"]]} for r in public_rows if r["wearer"] in people[i::5] and name.get(r["sign"]) in signs]
            res += [(r["sign"], p) for r, (p, _) in zip(te, nn.decide(m, m.look(te), *RULE))]
        return res

    say(f"Starter model: {len(HOLDS)} signs + REST from {len(people)} people of a public glove dataset and the ASL Sign Database sheet.")
    say("Nothing here was recorded with Signova, so these numbers say how good the starter is, not how good Signova is.")
    say()
    if not args.no_test:
        tests(test, say, name)
    make(public, people, args, say)
    with open(os.path.join(HERE, "results.txt"), "w") as f:
        f.write("\n".join(report) + "\n")


def tests(test, say, name):
    res = test(HOLDS, set(RECORDED))
    wrong = sum(p not in (a, None, REST) for a, p in res)
    say(f"1. The 10 signs with real recordings, tested on people the model never saw: {accuracy_text(sum(a == p for a, p in res), len(res))}, wrong words: {wrong}")
    for s in sorted(RECORDED):
        got = [p for a, p in res if a == s]
        bad = sorted({p: got.count(p) for p in got if p != s}.items(), key=lambda t: -t[1])
        bad = ", ".join(f"{p or 'silent'} x{n}" for p, n in bad)
        say(f"   {s:<11} {100 * got.count(s) / len(got):5.1f}%" + (f"   instead: {bad}" if bad else ""))
    res = test({**HOLDS, **CHECK}, set(CHECK))
    say(f"2. Signs put together from a hand shape and the sheet, tested on real recordings: {accuracy_text(sum(a == p for a, p in res), len(res))}")
    say(f"   (measured on {', '.join(sorted(CHECK))}, as if they had not been recorded. Expect about this for the other 10 signs.)")


def make(public, people, args, say):
    rows = turned(make_rows(public, people, HOLDS), args.mount, args.fingers)
    with open(os.path.join(HERE, "starter_dataset.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(COLUMNS)
        w.writerows([r["wearer"], r["sign"], r["attempt"], r["time"], *(f"{v:.4f}" for v in r["x"])] for r in rows)
    rows = load_dataset(os.path.join(HERE, "starter_dataset.csv"))
    data = nn.model_bytes(nn.Model(rows, (32, 16)), *RULE, "STARTER: public glove + sign sheet, not Signova recordings")
    nn.write_hex(os.path.join(HERE, "model.hex"), data, nn.MODEL_ADDR)
    say()
    say(f"model.hex: {len(rows)} samples, {len(data) / 1024:.1f} KB of flash, sensor axes {args.mount}, finger sensors {args.fingers}")


if __name__ == "__main__":
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        main()
