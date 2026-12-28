"""Live accuracy test of the glove itself (USB cable to the laptop; MODE_NN with a model, or MODE_KNN).

    py live_test.py --port COM5 --wearer A

Asks for the signs in random order, reads the glove's own decisions (the KNN,... or NN,... lines) and saves
every try in live_test.csv as it happens, right or wrong. Run it again to carry on, and once more
for the second wearer. Then print the result:

    py live_test.py --report

A try counts as wrong when the glove gives another sign, 'unsure', or no sign in time.
REST decisions are ignored while waiting, because the hand starts relaxed.
"""
import argparse
import csv
import os
import random
import time

from signova_knn import accuracy_text, calibrate, sensor_problem

COLUMNS = ["time", "wearer", "try", "sign", "glove_said", "confidence", "nearest", "decision_us", "correct"]
SIGNS = ["PLEASE", "SICK", "FRIEND", "ME", "WANT", "HELP", "HELLO", "FINISH", "WHERE", "DOCTOR",
         "I-LOVE-YOU", "NO", "EAT", "SORRY", "WATER", "YES", "SEE", "CALL", "THANK-YOU", "BATHROOM"]


def parse_decision(text):
    """NN,WATER,97%,d=0.084,t=560us or KNN,WATER,3/3,d=0.084,t=214us
    -> (sign, confidence, distance to the nearest sample, microseconds), else None."""
    p = text.strip().split(",")
    if len(p) != 5 or p[0] not in ("NN", "KNN") or not p[3].startswith("d=") or not p[4].startswith("t="):
        return None
    return p[1], p[2], p[3][2:], p[4][2:].replace("us", "")


def load(path):
    if not os.path.exists(path):
        return []
    with open(path, newline="") as f:
        return list(csv.DictReader(f))


def report(rows):
    if not rows:
        print("No tries recorded yet.")
        return

    def line(name, rs):
        print(f"  {name:<12} {accuracy_text(sum(r['correct'] == '1' for r in rs), len(rs))}")

    print("Live test of the glove")
    line("ALL", rows)
    for w in sorted({r["wearer"] for r in rows}):
        line("wearer " + w, [r for r in rows if r["wearer"] == w])
    print("Each sign:")
    for s in sorted({r["sign"] for r in rows}):
        rs = [r for r in rows if r["sign"] == s]
        wrong = [r["glove_said"] for r in rs if r["correct"] != "1"]
        ok = len(rs) - len(wrong)
        print(f"  {s:<12} {ok:>3}/{len(rs):<3} {100 * ok / len(rs):5.1f}%"
              + (f"   glove said: {', '.join(wrong)}" if wrong else ""))


def wait_decision(port, seconds):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        text = port.readline().decode("ascii", "replace").strip()
        if text.upper().startswith("ERR"):
            raise RuntimeError(sensor_problem(text) if "MPU" in text else "The glove says: " + text)
        d = parse_decision(text)
        if d and d[0] != "REST":        # passing through a resting hand is not an answer yet
            return d
    return "nothing", "", "", ""


def main():
    ap = argparse.ArgumentParser(description="Live accuracy test of the Signova glove.")
    ap.add_argument("--port")
    ap.add_argument("--wearer")
    ap.add_argument("--tries", type=int, default=10, help="tries per sign for this wearer (default 10)")
    ap.add_argument("--signs", help="comma-separated signs instead of the 20 poster signs")
    ap.add_argument("--out", default="live_test.csv")
    ap.add_argument("--wait", type=float, default=6.0, help="seconds the glove has to answer")
    ap.add_argument("--report", action="store_true", help="only print the results so far")
    ap.add_argument("--no-calibration", action="store_true", help="keep the calibration that the glove already has")
    args = ap.parse_args()
    rows = load(args.out)
    if args.report or not args.port or not args.wearer:
        report(rows)
        return

    import serial
    signs = [s.strip().upper() for s in args.signs.split(",")] if args.signs else SIGNS
    done = {(r["sign"], int(r["try"])) for r in rows if r["wearer"] == args.wearer}
    port = serial.Serial(args.port, 115200, timeout=0.2)
    new = not rows
    if not args.no_calibration:
        while calibrate(port, "calibration_log.csv") and input("  Enter = calibrate again, g = go on: ").strip().lower() != "g":
            pass
    print("\nFor each prompt: hand relaxed, press Enter, then make the sign and hold it.")
    print("Every try is saved, wrong ones too. Type q to stop.\n")
    try:
        with open(args.out, "a", newline="") as f:
            w = csv.DictWriter(f, fieldnames=COLUMNS)
            if new:
                w.writeheader()
            for t in range(1, args.tries + 1):
                todo = [s for s in signs if (s, t) not in done]
                random.shuffle(todo)
                for s in todo:
                    if input(f"[{args.wearer}] try {t}/{args.tries}  {s:<11} Enter = go: ").strip().lower() == "q":
                        return
                    port.reset_input_buffer()
                    port.readline()          # may be cut in half
                    said, conf, d, us = wait_decision(port, args.wait)
                    row = dict(zip(COLUMNS, [time.strftime("%Y-%m-%d %H:%M:%S"), args.wearer, t, s, said,
                                             conf, d, us, int(said == s)]))
                    w.writerow(row)
                    f.flush()
                    rows.append({k: str(v) for k, v in row.items()})
                    print("  right" if said == s else f"  wrong: glove said {said}")
    except RuntimeError as e:
        print(e)
    finally:
        port.close()
        print()
        report(rows)


if __name__ == "__main__":
    main()
