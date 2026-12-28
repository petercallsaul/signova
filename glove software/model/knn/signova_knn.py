"""Signova 3-NN: the rules shared by the recorder, the training/testing script, the live
tester and the glove firmware (knn.c does the same steps in C).

One sample = 7 numbers, taken while the hand is still:
the median over 0.5 s (25 readings at 50 Hz) of the 5 calibrated fingers
(0 = open, 1 = bent) and of the hand's pitch and roll in degrees.
Samples are compared as 8 numbers, see inputs(): the 5 fingers and the hand's direction.
"""
import csv
import math
import time
from collections import deque

SAMPLE_HZ = 50
WINDOW = 25            # 0.5 s of readings
GYRO_STILL = 20.0      # deg/s: still means every reading in the window turns slower than this...
FINGER_STILL = 0.10    # ...and no finger moves more than this (0..1 scale) inside the window
K = 3
FEATURES = ["thumb", "index", "middle", "ring", "pinky", "pitch", "roll"]
REST = "REST"          # resting hand: recognised so that it is never spoken
FINGER_PINS = ["PA1", "PA2", "PA3", "PA6", "PB0"]      # sensors 1 to 5
GLOVE_USB = (0x0483, 0x5740)    # USB id of the glove's serial port (ST's virtual COM port)
WEAK_SENSOR = 150      # a finger that changes less than this (of 4095) between open hand and fist is suspicious
COLUMNS = ["wearer", "sign", "attempt", "time"] + FEATURES


def parse_line(text):
    """One line of the glove's CSV stream -> 11 floats, or None for CAL/ERR/broken lines."""
    parts = text.strip().split(",")
    if len(parts) != 11:
        return None
    try:
        r = [float(p) for p in parts]
    except ValueError:
        return None
    # a line cut in half can still look like numbers, so check the ranges too
    if not all(0.0 <= v <= 1.0 for v in r[0:5]):
        return None
    if not all(abs(v) <= 4.5 for v in r[5:8]) or not all(abs(v) <= 1100.0 for v in r[8:11]):
        return None
    return r


def sensor_problem(text):
    """What to look at when the glove sends "ERR,MPU-6050 not responding,SCL ok,SDA loose". """
    pin = {"SCL": "PB6", "SDA": "PB7"}
    state = dict(p.split(" ", 1) for p in text.strip().split(",") if p[:4] in ("SCL ", "SDA "))
    bad = [w for w in pin if state.get(w, "ok") != "ok"]
    if not state:
        what = "Check its wires: VCC, GND, SCL on PB6 and SDA on PB7."
    elif not bad:
        what = "SCL and SDA have contact, so check its GND wire, and that SCL goes to PB6 and SDA to PB7, not the other way round."
    elif len(bad) == 2:
        what = "Check VCC and GND first: it seems to have no power. Then SCL on PB6 and SDA on PB7."
    elif state[bad[0]] == "loose":
        what = f"Its {bad[0]} wire has no contact. Check both ends: {pin[bad[0]]} on the STM32 and {bad[0]} on the sensor."
    else:
        what = f"Its {bad[0]} wire ({pin[bad[0]]}) is stuck at 0 V. Does it touch GND or another wire?"
    return "The motion sensor (MPU-6050) does not answer. " + what


def loose_fingers(port):
    """Let the glove test the contact of its finger sensors. Returns what is wrong, one line per sensor; None: no answer."""
    port.reset_input_buffer()
    port.write(b"WIRES\n")
    end = time.monotonic() + 1.5
    while time.monotonic() < end:
        p = port.readline().decode("ascii", "replace").strip().split(",")
        if p[0] == "WIRES" and len(p) >= 6:
            why = {"loose": "nothing is connected to this pin", "low": "stuck at 0 V, one of its wires has no contact",
                   "high": "stuck at 3.3 V, one of its wires has no contact"}
            return [f"Finger sensor {i + 1} (pin {pin}): {why[s]}"
                    for i, (pin, s) in enumerate(zip(FINGER_PINS, p[1:6])) if s in why]
    return None


def readings(port, cal_file=None):
    """Yield the glove's readings (11 numbers each) from an open serial port.
    CAL lines are saved to cal_file; an ERR line from the glove stops everything."""
    last = time.monotonic()
    while True:
        raw = port.readline()
        if not raw:
            if time.monotonic() - last > 7:        # a calibration with KEY takes 6 s
                raise RuntimeError("No data from the glove for 7 s. Is its USB cable plugged in, and is every "
                                   "other program that uses the port closed?")
            continue
        last = time.monotonic()
        text = raw.decode("ascii", "replace").strip()
        if text.startswith("CAL,"):
            save_calibration(text, cal_file)
        elif text.upper().startswith("ERR"):
            raise RuntimeError(sensor_problem(text) if "MPU" in text else "The glove says: " + text)
        else:
            r = parse_line(text)
            if r is not None:
                yield r


def save_calibration(text, cal_file):
    """Keep the CAL line of the glove as evidence, and look for finger sensors that hardly change"""
    if cal_file:
        with open(cal_file, "a") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S") + "," + text + "\n")
    print("  calibration saved:", text)
    try:
        p = text.split(",")
        pairs = list(zip(FEATURES, map(int, p[2:7]), map(int, p[8:13])))
    except ValueError:
        return []
    weak = [f for f, flat, fist in pairs if abs(flat - fist) < WEAK_SENSOR]
    for f, flat, fist in pairs:
        if f in weak:
            print(f"  The {f} sensor hardly changes: {flat} with the open hand, {fist} with the fist (of 4095). "
                  "Check its wires, or calibrate again with a tighter fist.")
    return weak


def glove_ports():
    """The serial ports that can be the glove's own USB cable"""
    from serial.tools import list_ports
    return [p.device for p in list_ports.comports() if (p.vid, p.pid) == GLOVE_USB]


def open_port(name):
    import serial
    return serial.Serial(name, 115200, timeout=0.1, write_timeout=1)


def ask_version(name):
    """(firmware version, installed model) of the glove on this port. None: no Signova glove, or an old firmware."""
    try:
        with open_port(name) as port:
            port.reset_input_buffer()
            port.write(b"VERSION\n")
            end = time.monotonic() + 1.5
            while time.monotonic() < end:
                p = port.readline().decode("ascii", "replace").strip().split(",", 2)
                if p[0] == "SIGNOVA" and len(p) == 3 and p[1].isdigit():
                    return int(p[1]), p[2]
    except OSError:                       # also serial.SerialException: another program has the port, or it is gone
        pass
    return None


def calibrate(port, cal_file=None):
    """Let the glove measure the open hand and then the fist. Returns the finger sensors that hardly change,
    or None when the glove did not answer. The times are those of calibrate_flex() in signova.c."""
    input("Calibrate: open hand, fingers straight. Press Enter and keep it like that: ")
    port.timeout = 0.1
    port.reset_input_buffer()
    port.write(b"CALIBRATE\n")
    start, fist = time.monotonic(), False
    while time.monotonic() - start < 9:
        text = port.readline().decode("ascii", "replace").strip()
        if not fist and time.monotonic() - start > 2.9:
            print("  Now make a tight fist and hold it...\a", flush=True)
            fist = True
        if text.startswith("CAL,"):
            return save_calibration(text, cal_file)
    print("  The glove did not answer. Hold its KEY button instead: LED blinks = open hand, LED on = fist.")
    return None


def pitch_roll(ax, ay, az):
    """Hand tilt from gravity, in degrees (same formulas as knn.c)."""
    roll = math.degrees(math.atan2(ay, az))
    pitch = math.degrees(math.atan2(-ax, math.sqrt(ay * ay + az * az)))
    return pitch, roll


def median(values):
    s = sorted(values)
    return s[len(s) // 2]  # WINDOW is odd, so this is the middle value


class Window:
    """The last 0.5 s of readings, and whether the hand was still for all of it."""

    def __init__(self):
        self.rows = deque(maxlen=WINDOW)  # (5 fingers, pitch, roll, rotation speed)
        self.armed = False                # every decision, also the first, needs movement before it

    def push(self, r):
        pitch, roll = pitch_roll(r[5], r[6], r[7])
        speed = math.sqrt(r[8] ** 2 + r[9] ** 2 + r[10] ** 2)
        self.rows.append((r[0:5], pitch, roll, speed))

    def still(self):
        if len(self.rows) < WINDOW:
            return False
        if max(row[3] for row in self.rows) >= GYRO_STILL:
            return False
        for f in range(5):
            vals = [row[0][f] for row in self.rows]
            if max(vals) - min(vals) > FINGER_STILL:
                return False
        return True

    def sample(self):
        """The 7 numbers: median of each finger, of pitch and of roll over the window."""
        cols = [[row[0][f] for row in self.rows] for f in range(5)]
        cols += [[row[1] for row in self.rows], [row[2] for row in self.rows]]
        return [median(c) for c in cols]

    def push_and_decide(self, r):
        """Live use, same as the glove: returns a sample once each time the hand
        becomes still after moving, otherwise None."""
        self.push(r)
        if len(self.rows) < WINDOW:       # just started: not enough readings yet
            return None
        if not self.still():
            self.armed = True
            return None
        if not self.armed:
            return None
        self.armed = False
        return self.sample()


def inputs(x):
    """The 7 numbers of a sample -> the 8 numbers that the network and the 3-NN work with: 5 fingers from
    -1 (open) to 1 (bent), and which way is up for the hand: x = fingertips, y = thumb, z = back of the hand.
    Pitch and roll are not compared directly: with the fingers straight up, roll is only noise."""
    p, r = math.radians(x[5]), math.radians(x[6])
    return [2 * f - 1 for f in x[:5]] + [-math.sin(p), math.cos(p) * math.sin(r), math.cos(p) * math.cos(r)]


def distance(a, b):
    """Half the straight-line distance between two samples (8 inputs each): a finger that goes from
    open to bent counts 1, a hand turned by 90 degrees counts 0.7."""
    return math.dist(a, b) / 2


def knn_predict(x, train_X, train_y, k=K, reject=None):
    """3-NN on samples given as their 8 inputs, step by step:
    1. distance from x to every stored example
    2. keep the k nearest
    3. vote: the sign seen most often wins; a tie goes to the nearest of the tied signs
    4. if even the nearest example is farther than `reject`, answer None (unsure)
    Returns (sign or None, votes for it, distance to the nearest, indexes of the k nearest)."""
    dists = [distance(x, t) for t in train_X]                        # 1
    nearest = sorted(range(len(dists)), key=lambda i: dists[i])[:k]  # 2
    votes = {}
    for i in nearest:                                                # 3
        votes[train_y[i]] = votes.get(train_y[i], 0) + 1
    top = max(votes.values())
    sign = next(train_y[i] for i in nearest if votes[train_y[i]] == top)
    d0 = dists[nearest[0]]
    if reject is not None and d0 > reject:                           # 4
        return None, top, d0, nearest
    return sign, top, d0, nearest


def sign_gap(train_X, train_y):
    """The typical gap between neighbouring signs: the median distance from a training
    sample to the nearest sample of a different sign."""
    gaps = []
    for i, x in enumerate(train_X):
        other = [distance(x, t) for j, t in enumerate(train_X) if train_y[j] != train_y[i]]
        if other:
            gaps.append(min(other))
    if not gaps:
        return None
    gaps.sort()
    return gaps[len(gaps) // 2]


def auto_reject(train_X, train_y, factor=1.0):
    """The 'unsure' limit. A reading that is farther from every stored sample than signs
    usually are from each other does not look like any recorded sign."""
    gap = sign_gap(train_X, train_y)
    return None if gap is None else factor * gap


def accuracy_text(ok, n):
    """'40/40 = 100.0% (95% range 91.2 to 100.0)'. The range (Wilson) shows how far a measured accuracy
    can be from the real one: 40 right out of 40 does not prove 100%."""
    z, p = 1.96, ok / n
    mid = (p + z * z / (2 * n)) / (1 + z * z / n)
    half = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / (1 + z * z / n)
    return f"{ok}/{n} = {100 * p:.1f}% (95% range {100 * (mid - half):.1f} to {100 * min(1, mid + half):.1f})"


def load_dataset(path):
    with open(path, newline="") as f:
        rows = list(csv.DictReader(f))
    for r in rows:
        r["attempt"] = int(r["attempt"])
        r["x"] = [float(r[c]) for c in FEATURES]
        r["z"] = inputs(r["x"])
    return rows
