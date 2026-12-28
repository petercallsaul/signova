"""Train and test the Signova model: a small neural network working together with the 3-NN.

    py train_nn.py dataset.csv

How it decides:
  1. The network (8 inputs -> 32 -> 16 -> one output per sign) gives every sign a confidence.
     It uses ReLU between layers, softmax at the end, and is trained with cross-entropy loss.
  2. The 3-NN finds the 3 most similar recorded samples; each one votes for its sign.
  3. Score of a sign = 70% network confidence + 30% share of the votes. The best score wins.
  4. The glove stays silent ("unsure") when the best score is low, or when even the nearest
     recorded sample is far away: then the hand does not look like any recorded sign.

Every accuracy below is measured on samples that were not used for training. Writes into the output
folder: results.txt, predictions.csv, confusion_matrix.png, per_sign_accuracy.png, loss_curve.png and
model.hex, the file that goes on the glove (py install.py model results_nn\\model.hex).
"""
import argparse
import csv
import os
import struct
import time
import warnings
import zlib

import numpy as np
from sklearn.neural_network import MLPClassifier

from signova_knn import FINGER_STILL, GYRO_STILL, K, REST, accuracy_text, load_dataset
from train_test_knn import plots

COPIES = 4             # slightly changed copies of every training sample, so the network copes with new wearers
FINGER_NOISE = 0.12    # how much the fingers change in a copy (0..1 scale)
ANGLE_NOISE = 12.0     # how much the hand tilts in a copy, degrees
PASSES = 30            # how many times the network sees all the training samples
DECAY = 0.1            # pulls the weights towards 0, against overfitting
MODEL_ADDR = 0x08020000                 # same address and version as in firmware/Core/Inc/model_file.h
MODEL_VERSION = 2
MAX_CLASSES, MAX_WIDTH, MAX_LAYERS = 40, 64, 5


# ---------------------------------------------------------------- the model
def inputs(x):
    """Same as inputs() in signova_knn.py, for many samples at once: 5 fingers and the hand's direction"""
    x = np.asarray(x, float)
    p, r = np.radians(x[:, 5]), np.radians(x[:, 6])
    return np.c_[x[:, :5] * 2 - 1, -np.sin(p), np.cos(p) * np.sin(r), np.cos(p) * np.cos(r)]


def with_copies(x, y, rng):
    xs, ys = [x], [y]
    for _ in range(COPIES):
        z = x.copy()
        z[:, :5] = z[:, :5] * rng.normal(1, FINGER_NOISE, (len(x), 5)) + rng.normal(0, FINGER_NOISE, (len(x), 5))
        z[:, :5] = np.clip(z[:, :5], 0, 1)
        z[:, 5] = np.clip(z[:, 5] + rng.normal(0, ANGLE_NOISE, len(x)), -90, 90)
        z[:, 6] += rng.normal(0, ANGLE_NOISE, len(x))
        xs.append(z)
        ys.append(y)
    return np.concatenate(xs), np.concatenate(ys)


def table(rows):
    return np.array([r["x"] for r in rows], float), np.array([r["sign"] for r in rows])


def distances(a, b):
    """Every sample of a against every sample of b; same rule as distance() in signova_knn.py"""
    a, b = inputs(a), inputs(b)
    return np.sqrt(sum((a[:, None, f] - b[None, :, f]) ** 2 for f in range(8))) / 2


def sign_gap(x, y):
    """Same as sign_gap() in signova_knn.py: the median distance to the nearest sample of another sign"""
    d = distances(x, x)
    d[y[:, None] == y[None, :]] = np.inf
    return float(np.sort(d.min(1))[len(x) // 2])


class Model:
    def __init__(self, rows, layers, extra=(), watch=None):
        """Train on rows. extra: samples of another glove, for the network only; they get no copies, so the
        glove's own samples keep the most weight. watch: samples whose loss is measured after every pass
        (they are not trained on)."""
        self.x, self.y = table(rows)
        self.classes = np.array(sorted(set(self.y)))
        x, y = with_copies(self.x, self.y, np.random.default_rng(0))
        extra = [r for r in extra if r["sign"] in set(self.y) and r["sign"] != REST]
        if extra:
            ex, ey = table(extra)
            x, y = np.concatenate([x, ex]), np.concatenate([y, ey])
        self.net = MLPClassifier(layers, alpha=DECAY, batch_size=64, learning_rate_init=3e-3, random_state=0)
        self.loss = []
        z = inputs(x)
        for _ in range(PASSES):
            self.net.partial_fit(z, y, classes=self.classes)
            if watch:
                self.loss.append((self.cross_entropy(self.x, self.y), self.cross_entropy(*table(watch))))
        self.gap = sign_gap(self.x, self.y)      # typical distance between two signs

    def cross_entropy(self, x, y):
        p = self.net.predict_proba(inputs(x))
        return float(-np.log(p[np.arange(len(y)), np.searchsorted(self.classes, y)] + 1e-12).mean())

    def look(self, rows):
        """Everything needed for a decision, for every row: network confidences, 3-NN votes, winner of the
        3-NN alone, and the distance to the nearest sample (1 = the typical distance between two signs)"""
        x, _ = table(rows)
        net = self.net.predict_proba(inputs(x))
        d = distances(x, self.x)
        near = np.argsort(d, axis=1, kind="stable")[:, :K]
        votes = np.zeros_like(net)
        first = []
        for i, nn in enumerate(near):
            for j in nn:
                votes[i, np.searchsorted(self.classes, self.y[j])] += 1 / K
            first.append(next(self.y[j] for j in nn if votes[i, np.searchsorted(self.classes, self.y[j])] == votes[i].max()))
        return {"net": net, "votes": votes, "knn": np.array(first), "far": d.min(1) / self.gap, "near": near}


def decide(model, seen, share, min_score, limit):
    """Steps 3 and 4 above. Returns (sign or None, score) for every row."""
    score = (1 - share) * seen["net"] + share * seen["votes"]
    best = score.argmax(1)
    top = score[np.arange(len(best)), best]
    return [(model.classes[b] if t >= min_score and f <= limit else None, t) for b, t, f in zip(best, top, seen["far"])]


# ---------------------------------------------------------------- the file for the glove
def model_bytes(m, share, min_score, limit, note):
    """The layout is described in firmware/Core/Inc/model_file.h"""
    sizes = [8] + [w.shape[1] for w in m.net.coefs_]
    if len(m.classes) > MAX_CLASSES or max(sizes[:-1]) > MAX_WIDTH or len(sizes) - 1 > MAX_LAYERS:
        raise SystemExit(f"Too big for the glove: at most {MAX_CLASSES} signs, {MAX_WIDTH} units per layer, {MAX_LAYERS - 1} hidden layers")
    long = [s for s in m.classes if len(s) > 15]
    if long:
        raise SystemExit("Sign names can have at most 15 characters: " + ", ".join(long))
    rest = int(np.where(m.classes == REST)[0][0]) if REST in m.classes else -1
    body = b"".join(s.encode("ascii").ljust(16, b"\0") for s in m.classes)
    for w, b in zip(m.net.coefs_, m.net.intercepts_):
        body += np.where(np.abs(w) < 1e-9, 0, w).T.astype("<f4").tobytes() + b.astype("<f4").tobytes()
    body += inputs(m.x).astype("<f4").tobytes() + np.searchsorted(m.classes, m.y).astype("u1").tobytes()
    body += b"\0" * (-len(body) % 4)
    tail = struct.pack("<I3Ii6I5f64s", MODEL_VERSION, len(m.classes), len(m.x), len(sizes) - 1, rest,
                       *(sizes + [0] * 6)[:6], GYRO_STILL, FINGER_STILL, limit * m.gap, min_score, share,
                       note.encode("ascii", "replace")[:63]) + body
    total = 12 + len(tail)
    if total > 0x20000:
        raise SystemExit("Too many samples for the glove's 128 KB model space")
    return struct.pack("<3I", 0x564E4753, total, zlib.crc32(tail)) + tail


def write_hex(path, data, addr):
    """Intel HEX: a text file that carries its own flash address, so it cannot be written to the wrong place"""
    def line(kind, offset, chunk=b""):
        raw = bytes([len(chunk), offset >> 8, offset & 255, kind]) + chunk
        return ":" + (raw + bytes([-sum(raw) & 255])).hex().upper()
    out, high = [], None
    for i in range(0, len(data), 16):
        a = addr + i
        if a >> 16 != high:
            high = a >> 16
            out.append(line(4, 0, struct.pack(">H", high)))
        out.append(line(0, a & 0xFFFF, data[i:i + 16]))
    with open(path, "w", newline="\n") as f:
        f.write("\n".join(out + [line(1, 0)]) + "\n")


# ---------------------------------------------------------------- tests and report
def main():
    ap = argparse.ArgumentParser(description="Train and test the Signova model (neural network + 3-NN).")
    ap.add_argument("dataset", help="dataset.csv made by record_signs.py")
    ap.add_argument("--layers", default="32,16", help="hidden layers of the network (default 32,16)")
    ap.add_argument("--share", type=float, default=0.3, help="weight of the 3-NN votes in the score (default 0.3)")
    ap.add_argument("--min-score", type=float, default=0.5, help="silent below this score (default 0.5)")
    ap.add_argument("--limit", type=float, default=1.5,
                    help="silent when the nearest sample is farther than this x the typical gap between signs (default 1.5)")
    ap.add_argument("--test-rounds", default="9,10", help="rounds kept for the hold-out test")
    ap.add_argument("--extra", help="samples of another glove, only to train the network, never to test: ..\\starter\\starter_dataset.csv")
    ap.add_argument("--choose", action="store_true", help="leave the --extra samples out when the tests without --test-rounds are better without them")
    ap.add_argument("--note", help="text stored in the model file")
    ap.add_argument("--out", default="results_nn", help="output folder")
    args = ap.parse_args()

    rows = load_dataset(args.dataset)
    extra = load_dataset(args.extra) if args.extra else []
    layers = tuple(int(v) for v in args.layers.split(","))
    signs = sorted({r["sign"] for r in rows}, key=lambda s: (s == REST, s))
    wearers = sorted({r["wearer"] for r in rows})
    rounds = sorted({r["attempt"] for r in rows})
    if len(signs) < 3 or len(rounds) < 2:
        ap.error("the dataset needs at least 3 signs and 2 rounds")
    os.makedirs(args.out, exist_ok=True)
    report = []

    def say(s=""):
        print(s, flush=True)
        report.append(s)

    def run(tests, lay, more, use=rows):
        """Train without the test samples, then look at them. tests: list of conditions."""
        out = []
        for is_test in tests:
            te, tr = [r for r in use if is_test(r)], [r for r in use if not is_test(r)]
            if te and tr:
                m = Model(tr, lay, more)
                out.append((m, te, m.look(te)))
        return out

    def results(looked, share, min_score, limit):
        return [(r, p, t, m, seen["near"][i], seen["votes"][i])
                for m, te, seen in looked
                for i, (r, (p, t)) in enumerate(zip(te, decide(m, seen, share, min_score, limit)))]

    def count(res):
        s = [(r["sign"], p) for r, p, *_ in res if r["sign"] != REST]
        return sum(a == p for a, p in s), sum(p not in (a, None) and p != REST for a, p in s), len(s)

    def right(looked):
        ok, _, n = count(results(looked, *rule))
        return 100 * ok / n

    rule = (args.share, args.min_score, args.limit)
    by_round = [lambda r, f=set(rounds[i::5]): r["attempt"] in f for i in range(min(5, len(rounds)))]
    by_wearer = [lambda r, w=w: r["wearer"] == w for w in wearers] if len(wearers) > 1 else []
    held = {int(t) for t in args.test_rounds.split(",")}
    known, new = run(by_round, layers, extra), run(by_wearer, layers, extra)
    choice = other = None
    if extra:
        other = run(by_round, layers, []), run(by_wearer, layers, [])
    if extra and args.choose:
        # decided without the rounds of test 1, so that test stays an honest one. Both kinds of tests count:
        # signs of the people who recorded, and signs of a person the model does not know
        use = [r for r in rows if r["attempt"] not in held] or rows
        with_extra, without = [sum(right(t) for t in (run(by_round, layers, more, use), run(by_wearer, layers, more, use)) if t)
                               for more in (extra, [])]
        if without > with_extra:
            known, new, other, extra = *other, (known, new), []
            choice = "The samples of the other glove were left out: this glove's own tests were better without them"
        else:
            choice = "They were kept because this glove's own tests were at least as good with them"
        choice += f" (decided without rounds {sorted(held)})" if len(use) < len(rows) else ""

    say(f"Signova model results, {time.strftime('%Y-%m-%d %H:%M')}, dataset {os.path.basename(args.dataset)}")
    say(f"{len(rows)} samples: {len(signs)} classes ({'with' if REST in signs else 'without'} REST), "
        f"wearers {', '.join(wearers)}, rounds {rounds[0]}-{rounds[-1]}")
    if extra:
        say(f"The network was also trained on {len(extra)} samples of another glove ({os.path.basename(args.extra)}); they are never tested")
    if choice:
        say(choice)
    say(f"Model: network 8 -> {' -> '.join(map(str, layers))} -> {len(signs)}, together with the 3-NN "
        f"({100 * (1 - args.share):.0f}% network, {100 * args.share:.0f}% votes)")
    say(f"Silent when the score is under {100 * args.min_score:.0f}% or the nearest sample is farther than "
        f"{args.limit:g} x the typical gap between signs. Silent counts as wrong. REST is left out of the accuracy.")
    say()

    train, test = [r for r in rows if r["attempt"] not in held], [r for r in rows if r["attempt"] in held]
    if train and test:
        m = Model(train, layers, extra, watch=test)
        ok, wrong, n = count(results([(m, test, m.look(test))], *rule))
        say(f"1. Hold-out test, trained without rounds {sorted(held)}: {accuracy_text(ok, n)}, wrong words: {wrong}, silent: {n - ok - wrong}")
        loss_picture(os.path.join(args.out, "loss_curve.png"), m.loss, sorted(held))
        say(f"   Cross-entropy loss after {PASSES} passes: {m.loss[-1][0]:.3f} on the training samples, {m.loss[-1][1]:.3f} on the held-out samples")
    kres = results(known, *rule)
    ok, wrong, n = count(kres)
    say(f"2. Known wearers, every round tested once: {accuracy_text(ok, n)}, wrong words: {wrong}, silent: {n - ok - wrong}")
    rest = [p for r, p, *_ in kres if r["sign"] == REST]
    if rest:
        say(f"   REST kept silent {sum(p in (REST, None) for p in rest)}/{len(rest)}")
    if new:
        nres = results(new, *rule)
        ok, wrong, n = count(nres)
        say(f"3. New wearer, trained without that person: {accuracy_text(ok, n)}, wrong words: {wrong}, silent: {n - ok - wrong}")
        for w in wearers:
            ok, wrong, n = count([q for q in nres if q[0]["wearer"] == w])
            say(f"   wearer {w}: {accuracy_text(ok, n)}")
    else:
        say("3. New wearer: needs at least two wearers")

    say()
    say("Accuracy of each sign (test 2):")
    per = []
    for s in signs:
        got = [p for r, p, *_ in kres if r["sign"] == s]
        if s != REST:
            bad = {}
            for p in got:
                if p != s:
                    bad[p or "silent"] = bad.get(p or "silent", 0) + 1
            per.append((sum(p == s for p in got) / len(got), s, len(got), bad))
    for a, s, n, bad in sorted(per, key=lambda t: (-t[0], t[1])):
        mix = ", ".join(f"{k} x{v}" for k, v in sorted(bad.items(), key=lambda t: -t[1]))
        say(f"   {s:<15} {round(a * n):>3}/{n:<3} {100 * a:5.1f}%" + (f"   instead: {mix}" if mix else ""))

    say()
    say("Which model is best? (same tests, always giving an answer)   known wearers   new wearer")

    def compare(name, k, w, share):
        def acc(looked, share=share):
            res = []
            for m, te, seen in looked:
                p = seen["knn"] if share is None else [q for q, _ in decide(m, seen, share, 0, np.inf)]
                res += [a == r["sign"] for a, r in zip(p, te) if r["sign"] != REST]
            return 100 * np.mean(res)
        say(f"   {name:<54}{acc(k):10.1f}%" + (f"{acc(w):12.1f}%" if w else ""))
    compare("3-NN alone", known, new, None)
    for lay in sorted({(16,), (32, 16), (32, 32, 16)} - {layers}, key=len):
        compare(f"network alone, hidden layers {'-'.join(map(str, lay))}", run(by_round, lay, extra), run(by_wearer, lay, extra), 0)
    compare(f"network alone, hidden layers {'-'.join(map(str, layers))}", known, new, 0)
    if other:
        compare(f"this model {'without' if extra else 'with'} the extra samples", *other, args.share)
    compare(f"network {'-'.join(map(str, layers))} and 3-NN together (this model)", known, new, args.share)

    say()
    say("When to stay silent (right / wrong word / silent, in %):   known wearers          new wearer")
    for ms, li in ((0, np.inf), (0.5, 2.0), (0.5, 1.5), (0.5, 1.0), (0.6, 1.5), (0.7, 1.5)):
        def part(looked):
            ok, wrong, n = count(results(looked, args.share, ms, li))
            return f"{100 * ok / n:5.1f} /{100 * wrong / n:5.1f} /{100 * (n - ok - wrong) / n:5.1f}"
        name = "never silent" if ms == 0 else f"--min-score {ms} --limit {li}"
        say(f"   {name:<54}{part(known)}" + (f"   {part(new)}" if new else ""))

    with open(os.path.join(args.out, "predictions.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["wearer", "sign", "round", "predicted", "score", "correct", "nearest_3"])
        for r, p, t, m, near, _ in kres:
            w.writerow([r["wearer"], r["sign"], r["attempt"], p or "silent", f"{t:.3f}",
                        int(p == r["sign"] or (r["sign"] == REST and p is None)), " | ".join(m.y[j] for j in near)])
    preds = [{"row": r, "pred": p} for r, p, *_ in kres]
    say()
    say(plots(args.out, signs, preds, f"Network + 3-NN, known wearers, {len(kres)} test samples"))

    final = Model(rows, layers, extra)
    note = args.note or f"{os.path.basename(args.dataset)} {time.strftime('%Y-%m-%d %H:%M')} {len(rows)} samples {len(signs)} classes"
    data = model_bytes(final, *rule, note)
    write_hex(os.path.join(args.out, "model.hex"), data, MODEL_ADDR)
    n_w = sum(w.size for w in final.net.coefs_) + sum(b.size for b in final.net.intercepts_)
    say(f"model.hex: trained on all {len(rows)} samples, {n_w} network weights, {len(data) / 1024:.1f} KB of flash. Note: {note[:63]}")
    say("Put it on the glove: py install.py model " + os.path.join(args.out, "model.hex"))
    with open(os.path.join(args.out, "results.txt"), "w") as f:
        f.write("\n".join(report) + "\n")


def loss_picture(path, loss, held):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        return
    fig, ax = plt.subplots(figsize=(7, 4))
    ax.plot(range(1, len(loss) + 1), [a for a, _ in loss], color="#00846f", label="training samples")
    ax.plot(range(1, len(loss) + 1), [b for _, b in loss], color="#e2553f", label=f"held-out rounds {', '.join(map(str, held))}")
    ax.set_xlabel("passes over the training samples")
    ax.set_ylabel("cross-entropy loss")
    ax.set_ylim(bottom=0)
    ax.legend()
    fig.tight_layout()
    fig.savefig(path, dpi=150)
    plt.close(fig)


if __name__ == "__main__":
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        main()
