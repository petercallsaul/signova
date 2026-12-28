"""Record the Signova dataset from the glove (its normal firmware, USB cable to the laptop).

    py record_signs.py --port COM5 --wearer A

The script goes round all the signs once per round (10 rounds by default), so every sign is
recorded at different moments. For each one the wearer makes the sign and holds it, the operator
presses Enter, and the script waits until the hand has been still for 0.5 s. The median of that
half second is saved as one row of dataset.csv. Rows are saved at once, so you can stop and go on
later: already recorded rows are skipped. After the first round it warns about signs that look the
same to the glove and about finger sensors that do not react.
Close any serial terminal first: only one program can open the port.
"""
import argparse
import csv
import itertools
import os
import sys
import time

import serial
from serial.tools import list_ports

from signova_knn import COLUMNS, FEATURES, REST, SAMPLE_HZ, Window, calibrate, distance, inputs, readings

# How to hold each sign while it is recorded. From the ASL Sign Database sheet; where two signs differ only
# in movement, the hold is chosen so that the glove can still tell them apart (HELP/SORRY, HELLO/FINISH, WHERE/BATHROOM).
SIGNS = {
    "PLEASE": "flat hand on the chest, palm in, thumb side up",
    "SICK": "open hand, only the middle finger bent, fingertips up",
    "FRIEND": "index finger hooked, other fingers closed, palm up",
    "ME": "index finger pointing at your chest, other fingers closed",
    "WANT": "all fingers half bent like a claw, palm up",
    "HELP": "fist with the thumb straight up, hand level",
    "HELLO": "flat hand, thumb folded in, fingertips up, palm forward",
    "FINISH": "open hand, all fingers straight, palm down",
    "WHERE": "index finger out, other fingers closed, tilted to the thumb side",
    "DOCTOR": "fingertips down as if feeling a pulse, palm down",
    "I-LOVE-YOU": "thumb, index and pinky out, fingertips up",
    "NO": "index, middle and thumb out, before they snap shut",
    "EAT": "fingertips together on the thumb, pointing at your mouth",
    "SORRY": "fist on the chest, thumb across the front of the fist",
    "WATER": "index, middle and ring up, thumb holding the pinky",
    "YES": "fist, thumb across the front, knuckles up",
    "SEE": "index and middle up, thumb holding the other two",
    "CALL": "thumb and pinky out like a phone, thumb up",
    "THANK-YOU": "flat hand, low in front of you, palm up",
    "BATHROOM": "fist with the thumb between index and middle, knuckles up",
    REST: "relax the hand, another natural position each round",
}
LOOK_ALIKE = 0.25      # one person's signs closer than this were often mixed up in the public glove data
FINGER_MOVES = 0.4     # over all the signs a working finger sensor covers at least this much of 0..1


def capture(stream, timeout_s=8.0):
    """Wait until the hand has been still for 0.5 s and return its 7 numbers (None on timeout)."""
    w = Window()
    for n, r in enumerate(stream):
        w.push(r)
        if w.still():
            return w.sample()
        if n > timeout_s * SAMPLE_HZ:
            return None
    return None


def check_first_round(rows, wearer):
    """What would spoil the whole recording: signs that look the same to the glove, or a dead finger sensor"""
    x = {r["sign"]: [float(r[c]) for c in FEATURES] for r in rows
         if r["wearer"] == wearer and int(r["attempt"]) == 1 and r["sign"] != REST}
    print(f"\nCheck of round 1, wearer {wearer}")
    fine = True
    for a, b in itertools.combinations(x, 2):
        d = distance(inputs(x[a]), inputs(x[b]))
        if d < LOOK_ALIKE:
            fine = False
            print(f"  {a} and {b} look almost the same to the glove (distance {d:.2f}). "
                  "Hold one of them differently: thumb, tilt or where it stops.")
    for i, f in enumerate(FEATURES[:5]):
        lo, hi = min(v[i] for v in x.values()), max(v[i] for v in x.values())
        if len(x) > 9 and hi - lo < FINGER_MOVES:
            fine = False
            print(f"  The {f} sensor hardly moves ({lo:.2f} to {hi:.2f} over all signs). Check it, then calibrate again.")
    if fine:
        print("  All signs are different enough" + (" and all 5 finger sensors move." if len(x) > 9 else "."))
        return []
    names = input("Signs to record again, with spaces between them, or Enter to go on: ").upper().split()
    return [s for s in names if s in x]


def save_all(path, rows):
    with open(path, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=COLUMNS)
        w.writeheader()
        w.writerows(rows)


def main():
    ap = argparse.ArgumentParser(description="Record Signova signs from the glove.")
    ap.add_argument("--port", help="COM port of the glove, e.g. COM5 (leave out to list the ports)")
    ap.add_argument("--wearer", help="who wears the glove, e.g. A or B")
    ap.add_argument("--rounds", type=int, default=10, help="tries per sign (default 10)")
    ap.add_argument("--signs", help="comma-separated signs instead of the 20 poster signs + REST")
    ap.add_argument("--out", default="dataset.csv", help="dataset file (default dataset.csv)")
    ap.add_argument("--no-calibration", action="store_true", help="keep the calibration that the glove already has")
    args = ap.parse_args()

    if not args.port or not args.wearer:
        print("Serial ports on this computer:")
        for p in list_ports.comports():
            print(f"  {p.device}  {p.description}")
        print("Then run: py record_signs.py --port COMx --wearer A")
        return

    signs = [s.strip().upper() for s in args.signs.split(",")] if args.signs else list(SIGNS)
    rows = []
    if os.path.exists(args.out):
        with open(args.out, newline="") as f:
            rows = list(csv.DictReader(f))
    done = {(r["wearer"], r["sign"], int(r["attempt"])) for r in rows}
    cal_file = os.path.join(os.path.dirname(os.path.abspath(args.out)), "calibration_log.csv")

    port = serial.Serial(args.port, 115200, timeout=0.5)
    if not args.no_calibration:
        while calibrate(port, cal_file) and input("  Enter = calibrate again, g = go on: ").strip().lower() != "g":
            pass
    stream = readings(port, cal_file)
    print("\nFor each prompt: the wearer makes the sign and holds it still as described; press Enter.")
    print("Hold it the same way every round. Type r to redo the last row, q to quit.")

    plan = [(s, n) for n in range(1, args.rounds + 1) for s in signs if (args.wearer, s, n) not in done]
    at = first = 0          # position in the plan; r cannot go back before first
    try:
        while at < len(plan):
            sign, attempt = plan[at]
            print(f"\n  {sign}: {SIGNS.get(sign, 'hold it the same way every time')}")
            cmd = input(f"[{args.wearer}] round {attempt}/{args.rounds}  {sign:<11} Enter = record: ").strip().lower()
            if cmd == "q":
                print(f"Stopped. {len(rows)} rows in {args.out}; run again to go on.")
                return
            if cmd == "r":
                if at == first:
                    print("  nothing to redo")
                    continue
                at -= 1
                rows.pop()
                save_all(args.out, rows)
                print(f"  removed {plan[at][0]} round {plan[at][1]}; record it again")
                continue
            port.reset_input_buffer()
            port.readline()  # the first line after a reset may be cut in half
            x = capture(stream)
            if x is None:
                print("  the hand was never still for 0.5 s; try again")
                continue
            row = {"wearer": args.wearer, "sign": sign, "attempt": attempt,
                   "time": time.strftime("%Y-%m-%d %H:%M:%S")}
            row.update({c: f"{v:.4f}" for c, v in zip(FEATURES, x)})
            rows.append(row)
            save_all(args.out, rows)
            print("\a  saved: " + "  ".join(f"{c} {v:.2f}" if i < 5 else f"{c} {v:.1f}"
                                          for i, (c, v) in enumerate(zip(FEATURES, x))))
            at += 1
            if attempt == 1 and (at == len(plan) or plan[at][1] > 1):
                again = check_first_round(rows, args.wearer)
                rows = [r for r in rows if not (r["wearer"] == args.wearer and int(r["attempt"]) == 1 and r["sign"] in again)]
                save_all(args.out, rows)
                plan[at:at] = [(s, 1) for s in again]
                first = at
        print(f"Done: {len(rows)} rows in {args.out}")
    except RuntimeError as e:
        print("\n" + str(e))
        sys.exit(1)
    finally:
        port.close()


if __name__ == "__main__":
    main()
