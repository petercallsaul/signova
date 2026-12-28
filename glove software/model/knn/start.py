"""Start here: puts the program on the glove, then leads through checking, recording, training and testing.

    double-click START_SIGNOVA.bat, or:  py start.py
    py start.py --install                only the first step, without questions: wait for the board,
                                         install the firmware and a model, check the readings

Every step can be repeated, and nothing that was recorded is lost when the window is closed.
What happened is also written to glove_log.txt.
"""
import argparse
import csv
import itertools
import math
import os
import re
import subprocess
import sys
import threading
import time

import install
from record_signs import SIGNS, capture
from signova_knn import (FEATURES, ask_version, calibrate, glove_ports, inputs, loose_fingers, open_port, parse_line,
                         readings, sensor_problem)

VERSION = 5                 # SIGNOVA_VERSION in firmware/Core/Inc/signova.h
HERE = os.path.dirname(os.path.abspath(__file__))
FIRMWARE = os.path.join("..", "..", "firmware", "signova_firmware.hex")
STARTER = os.path.join("..", "starter")
OWN_MODEL = os.path.join("results_nn", "model.hex")
CHECKED = "glove_check.txt"      # how the sensors sit on this glove
DIRECTIONS = ["fingertips to the ceiling, palm away from you, like STOP",
              "thumb to the ceiling, hand level, as for a handshake",
              "hand level, palm to the floor"]
ROUNDS = 10


def log(text):
    print(text, flush=True)
    with open("glove_log.txt", "a", encoding="utf-8") as f:
        f.write(time.strftime("%Y-%m-%d %H:%M:%S  ") + text.strip() + "\n")


def script(name, *args):
    """Run one of the other scripts in this window; True when it worked"""
    return subprocess.run([sys.executable, name, *args]).returncode == 0


# ---------------------------------------------------------------- the glove and what is on it
def find_glove(wait=0):
    """(port, firmware version, model) of a glove with our firmware on its USB cable, else None"""
    end = time.monotonic() + wait
    while True:
        for port in glove_ports():
            answer = ask_version(port)
            if answer:
                return (port, *answer)
        if time.monotonic() >= end:
            return None
        time.sleep(0.5)


def put_on_glove(model, firmware=None, wait=60):
    """Write the model, and the firmware if given. The board is backed up first. Returns the glove that answers
    after its restart, or None."""
    stack = install.check_firmware(firmware) if firmware else 0
    note = install.check_model(model)
    board = install.Board(install.find_programmer(), wait)
    board.fits(stack)
    board.backup()
    if firmware:
        board.write(firmware, restart=False)
    board.write(model)
    log(f"Installed: {'firmware and ' if firmware else ''}{model}")
    print("The glove is starting. Do not move it for 3 seconds.", flush=True)
    glove = find_glove(15)
    if not glove:
        print("Now connect the glove's own USB cable to this computer, without BOOT0. If it is connected already, "
              "press NRST once.", flush=True)
        glove = find_glove(wait)
    if not glove:
        log("PROBLEM: the glove does not answer on USB.")
    elif glove[2] != note:
        log(f"PROBLEM: the glove did not accept the model. It reports: {glove[2]}")
        return None
    else:
        log(f"The glove answers on {glove[0]}. Firmware {glove[1]}, model: {glove[2]}")
    return glove


def install_all(wait):
    glove = find_glove(5 if glove_ports() else 0)          # after power-on it needs a few seconds to answer
    if glove and glove[1] >= VERSION and glove[2] != "none":
        log(f"The glove is ready on {glove[0]}. Model: {glove[2]}")
        return glove
    return put_on_glove(OWN_MODEL if os.path.exists(OWN_MODEL) else os.path.join(STARTER, "model.hex"), FIRMWARE, wait)


def wait_for_sensor(port, patience):
    """Watch until the motion sensor answers, and say each time what is wrong with its wires. False: it never did."""
    said, good, last = None, 0, time.monotonic()
    end = last + patience
    port.reset_input_buffer()
    port.readline()                           # may be cut in half
    try:
        while time.monotonic() < end and time.monotonic() - last < 5:
            text = port.readline().decode("ascii", "replace").strip()
            if text:
                last = time.monotonic()
            if text.startswith("ERR"):
                good, problem = 0, sensor_problem(text)
                if problem != said:
                    log("PROBLEM: " + problem)
                    print("  Leave the glove on while you push the wires: I am watching, and go on as soon as the "
                          "sensor answers. Ctrl+C = go on without it.", flush=True)
                    said = problem
            elif parse_line(text):
                good += 1
                if good == 50:                # a full second without an error
                    if said:
                        log("The motion sensor answers now. Do not move the glove for 3 seconds.")
                        time.sleep(3)         # it measures its zero while it lies still
                    return True
    except KeyboardInterrupt:
        pass
    return not said


def check_readings(port, ask=True, seconds=5):
    """Does every sensor have contact, is the stream complete, and does the motion sensor measure 1 g?"""
    rows = []
    with open_port(port) as p:
        while True:
            for problem in (wrong := loose_fingers(p) or []):
                log("PROBLEM: " + problem)
            if not (wrong and ask) or input("  Push its wires in, then Enter = test again, g = go on like this: "
                                            ).strip().lower() == "g":
                break
        if not wait_for_sensor(p, 600):
            return False
        p.reset_input_buffer()
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            r = parse_line(p.readline().decode("ascii", "replace"))
            if r:
                rows.append(r)
    if len(rows) < 40 * seconds:
        log(f"PROBLEM: only {len(rows) / seconds:.0f} readings per second instead of 50.")
        return False
    g, turning = (sorted(math.hypot(*r[a:a + 3]) for r in rows)[len(rows) // 2] for a in (5, 8))
    log(f"Readings: {len(rows) / seconds:.0f} per second. Motion sensor: {g:.2f} g and {turning:.0f} degrees per second.")
    if not 0.85 < g < 1.15:
        log("PROBLEM: the motion sensor should show about 1 g while the glove does not move.")
    elif turning > 10:
        log("PROBLEM: the glove is moving. Put it down for 3 seconds: it measures the zero of its motion sensor then.")
    return not wrong and 0.85 < g < 1.15 and turning <= 10


# ---------------------------------------------------------------- check with the glove on the hand
def hold(port, stream, text):
    """Ask for a position and return the sample of the still hand"""
    while True:
        input(f"  {text}. Hold it and press Enter: ")
        port.reset_input_buffer()
        port.readline()                       # may be cut in half
        x = capture(stream)
        if x:
            return x
        print("  The hand was never still for half a second. Again, please.")


def best_mount(ups):
    """(how well it fits, 1 = exactly; the sensor axes that point to the fingertips, the thumb and the back of the hand),
    from the direction the sensor calls "up" in the three positions"""
    fits = []
    for axes in itertools.permutations(range(3)):
        cos = [up[a] for up, a in zip(ups, axes)]
        fits.append((sum(map(abs, cos)) / 3, [("-" if c < 0 else "") + "xyz"[a] for c, a in zip(cos, axes)]))
    return max(fits)


def find_mount(port, stream):
    """Three positions of the hand: the sensor axes, and the sample of the last one, the straight level hand"""
    while True:
        print("\nWhere does the motion sensor point? Three positions of the hand, with straight fingers and a straight wrist:")
        held = [hold(port, stream, d) for d in DIRECTIONS]
        ups = [inputs(x)[5:] for x in held]
        fit, mount = best_mount(ups)
        if fit < 0.75 and input("  These do not look like three different positions. "
                                "Enter = once more, g = go on like this: ").strip().lower() != "g":
            continue
        turn = math.degrees(math.acos(max(-1, min(1, sum(a * b for a, b in zip(ups[1], ups[2]))))))
        if fit >= 0.75 and turn < 60:
            log(f"The motion sensor turned only {turn:.0f} degrees when the hand turned 90. On the back of the hand it sees "
                "the signs better than on the forearm: move it there if its wires are long enough, and do this check again.")
        return mount, held[2]


def check_glove(port_name):
    """Calibrate, then find out how the motion sensor sits on the hand and which sensor is on which finger"""
    with open_port(port_name) as port:
        while True:
            weak = calibrate(port, "calibration_log.csv")
            if not weak:
                break
            if input("  Enter = calibrate again, g = go on like this: ").strip().lower() == "g":
                log("PROBLEM: finger sensors that hardly change: " + ", ".join(weak))
                break
        port.timeout = 0.5
        stream = readings(port, "calibration_log.csv")
        print("\nThe motion sensor has to sit in the same place from now on, also at the exhibition. Fix it well.")
        mount, straight = find_mount(port, stream)
        print("\nWhich sensor is on which finger? Bend one finger at a time, the others stay straight:")
        order = []
        for finger in FEATURES[:5]:
            x = hold(port, stream, f"bend only the {finger}")
            change = [b - a for a, b in zip(straight[:5], x)]
            top = max(change)
            order.append(change.index(top) + 1 if top > 0.4 else 0)
            print("    change of the 5 sensors: " + "  ".join(f"{c:+.2f}" for c in change))
    mount = ",".join(mount)
    if sorted(order) != [1, 2, 3, 4, 5]:
        found = ", ".join(f"{f} {'sensor ' + str(o) if o else 'no sensor'}" for f, o in zip(FEATURES, order))
        log(f"PROBLEM: not every finger moves its own sensor ({found}). Sensors 1 to 5 are on PA1, PA2, PA3, PA6 and PB0: "
            "check their wires, then do this check again.")
        order = [1, 2, 3, 4, 5]
    order = ",".join(map(str, order))
    log(f"Motion sensor axes to fingertips, thumb, back of the hand: {mount}. Sensors of thumb to pinky: {order}")
    with open(CHECKED, "w") as f:
        f.write(f"{mount} {order}\n")
    with open(os.path.join(STARTER, "results.txt")) as f:
        made_for = re.search(r"sensor axes (\S+), finger sensors (\S+)", f.read())
    if made_for and made_for.groups() == (mount, order):
        print("The starter model fits this glove.")
        return
    print("\nThe sensors sit differently from the starter model. Making it again for this glove...", flush=True)
    if not script(os.path.join(STARTER, "make_starter.py"), "--mount=" + mount, "--fingers", order, "--no-test"):
        log("PROBLEM: the starter model could not be made.")
    elif not os.path.exists(OWN_MODEL):
        put_on_glove(os.path.join(STARTER, "model.hex"))


def try_signs(port_name):
    """Show every decision of the glove until Enter"""
    done = threading.Event()

    def show():
        with open_port(port_name) as port:
            while not done.is_set():
                p = port.readline().decode("ascii", "replace").strip().split(",")
                if p[0] == "NN" and len(p) == 5:
                    print(f"      {p[1]:<12} {p[2]}" if p[1] not in ("unsure", "REST") else f"      ({'unsure' if p[1] == 'unsure' else 'hand at rest'})", flush=True)
                elif p[0] == "ERR":
                    print("      " + ",".join(p), flush=True)
    if input("Calibrate first? Needed after every start of the glove. Enter = yes, n = no: ").strip().lower() != "n":
        with open_port(port_name) as port:
            calibrate(port, "calibration_log.csv")
    print("\nMake a sign and hold it still for a second. How to hold them:")
    for sign, how in SIGNS.items():
        print(f"   {sign:<12} {how}")
    t = threading.Thread(target=show, daemon=True)
    t.start()
    input("\nThe glove's answers appear here. Enter = stop\n")
    done.set()
    t.join(2)


# ---------------------------------------------------------------- the steps after the installation
def recorded():
    """{wearer: number of rows} in dataset.csv"""
    n = {}
    if os.path.exists("dataset.csv"):
        with open("dataset.csv", newline="") as f:
            for r in csv.DictReader(f):
                n[r["wearer"]] = n.get(r["wearer"], 0) + 1
    return n


def train():
    if not recorded():
        print("Nothing recorded yet.")
    elif script("train_nn.py", "dataset.csv", "--extra", os.path.join(STARTER, "starter_dataset.csv"), "--choose"):
        log("Trained on " + ", ".join(f"{n} samples of wearer {w}" for w, n in recorded().items()))
        if put_on_glove(OWN_MODEL):
            print("\nYour own model is on the glove. The results are in the folder results_nn.")


def menu():
    full = len(SIGNS) * ROUNDS
    while True:
        n = recorded()
        fresh = os.path.exists(OWN_MODEL) and n and os.path.getmtime(OWN_MODEL) > os.path.getmtime("dataset.csv")
        unfinished = [w for w in sorted(set("AB") | set(n)) if n.get(w, 0) < full and not (w > "B" and n[w] >= full // 2)]
        best = "1" if not os.path.exists(CHECKED) else "3" if unfinished else "5" if fresh else "4"
        print(f"""
What next?
  1  Check the glove: calibration, direction and fingers (about 2 minutes)
  2  Try the signs and see what the glove says
  3  Record signs ({', '.join(f'wearer {w}: {n.get(w, 0)} of {full}' for w in sorted(set('AB') | set(n)))})
  4  Train on the recordings and put the new model on the glove
  5  Measure the live accuracy
  q  Stop""")
        choice = input(f"Number, or Enter for {best}: ").strip().lower() or best
        if choice == "q":
            return
        try:
            step(choice, (unfinished or ["A"])[0])
        except (RuntimeError, OSError) as e:      # the glove stopped sending, or its cable came loose
            log(f"PROBLEM: {e}")
        except SystemExit:                        # install.py has printed what is wrong
            pass


def step(choice, who):
    if choice == "4":
        return train()
    if choice not in ("1", "2", "3", "5"):
        return
    glove = find_glove(3)
    if not glove:
        print("The glove does not answer. Is its USB cable connected? Unplug it, plug it in again and wait 5 seconds.")
    elif choice == "1":
        check_glove(glove[0])
    elif choice == "2":
        try_signs(glove[0])
    else:
        who = input(f"Who wears the glove? One letter per person, Enter = {who}: ").strip().upper() or who
        if choice == "3":
            script("record_signs.py", "--port", glove[0], "--wearer", who, "--rounds", str(ROUNDS))
        else:
            tries = input("Tries per sign, Enter = 5: ").strip()
            script("live_test.py", "--port", glove[0], "--wearer", who, "--tries", tries if tries.isdigit() else "5")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--install", action="store_true", help="only install and check the readings")
    ap.add_argument("--wait", type=float, default=3600, help="how many seconds to wait for the board (default 3600)")
    args = ap.parse_args()
    os.chdir(HERE)
    print("Signova: first the program goes on the glove.\n", flush=True)
    glove = install_all(args.wait)
    good = bool(glove) and check_readings(glove[0], ask=not args.install)
    if args.install:
        sys.exit(0 if good else 1)
    try:
        menu()
    except (KeyboardInterrupt, EOFError):
        print()


if __name__ == "__main__":
    main()
