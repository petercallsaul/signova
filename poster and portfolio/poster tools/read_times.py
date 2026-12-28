"""Read the response times of the glove from a video that shows the glove and the phone, with sound.

    py read_times.py video.mp4                                                   makes first_frame.png with a grid
    py read_times.py video.mp4 --glove 0.05,0.2,0.5,0.7 --phone 0.62,0.3,0.3,0.6     reads the times

The two boxes are left, top, width, height as parts of the picture (0 to 1); the camera must not move.
For every spoken word it looks for three moments: the hand stops, the word appears on the phone, the speech starts.
Writes times.csv and one picture per word: look at every picture before you use a number.
Needs: py -m pip install --user av numpy matplotlib
"""
import argparse
import csv
import os

import av
import matplotlib
import numpy as np

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

HOLD = 0.5          # the glove answers only after the hand was still for 0.5 s, so an answer can never be faster
WIDE = 640          # the picture is made this wide before it is compared
CHANGED = 14        # a pixel counts as changed when its grey value (0..255) changes by more than this


def frames(path):
    with av.open(path) as f:
        s = f.streams.video[0]
        for x in f.decode(s):
            if x.time is not None:
                yield x


def grey(x, box):
    """One box of a frame in grey, from a picture that is WIDE pixels wide"""
    img = x.reformat(width=WIDE, height=round(WIDE * x.height / x.width), format="gray").to_ndarray()
    h, w = img.shape
    left, top, bw, bh = box
    return img[int(top * h):int((top + bh) * h), int(left * w):int((left + bw) * w)].astype(np.int16)


def changed(a, b):
    """Share of the pixels (in %) that differ between two pictures"""
    return 100.0 * float(np.mean(np.abs(a - b) > CHANGED))


def phone_changes(path, box):
    """For every frame its time, and how much of the phone's screen changed since the frame before"""
    t, out, last = [], [], None
    for x in frames(path):
        g = grey(x, box)
        t.append(x.time)
        out.append(0.0 if last is None else changed(g, last))
        last = g
    return np.array(t), np.array(out)


def hand_curves(path, words, box, before=3.0):
    """For every word: the times of the frames before it, and how far the hand still is from its final position,
    as the share of pixels that differ from the last picture before the word"""
    out, kept, todo = {}, [], sorted((w, n) for n, w in enumerate(words) if w is not None)
    for x in frames(path):
        while todo and x.time >= todo[0][0] - 1e-6:
            w, n = todo.pop(0)
            q = [(t, g) for t, g in kept if t >= w - before]
            out[n] = (np.array([t for t, _ in q]), np.array([changed(g, q[-1][1]) for _, g in q]))
        if not todo:
            break
        kept.append((x.time, grey(x, box)))
        while kept and kept[0][0] < x.time - before - 0.5:
            kept.pop(0)
    return out


def loudness(path):
    """Sound level between 300 and 3400 Hz (voice) every 10 ms, in dB"""
    parts, start = [], None
    with av.open(path) as f:
        if not f.streams.audio:
            raise SystemExit("The video has no sound: film again with sound, or read the speech times by hand")
        r = av.AudioResampler(format="flt", layout="mono", rate=16000)
        for x in f.decode(f.streams.audio[0]):
            if start is None:
                start = x.time or 0.0
            parts += [y.to_ndarray().ravel() for y in r.resample(x)]
        parts += [y.to_ndarray().ravel() for y in r.resample(None)]
    a = np.concatenate(parts)
    n = len(a) // 160
    win = np.hanning(320)
    pad = np.concatenate([np.zeros(80), a, np.zeros(320)])
    hz = np.fft.rfftfreq(320, 1 / 16000)
    voice = (hz >= 300) & (hz <= 3400)
    e = np.array([np.sum(np.abs(np.fft.rfft(pad[i * 160:i * 160 + 320] * win))[voice] ** 2) for i in range(n)])
    return start + np.arange(n) * 0.01, 10 * np.log10(e + 1e-9)


def speech_starts(t, db, quiet=1.0):
    """Moments when a voice starts after at least `quiet` seconds without one"""
    floor = np.percentile(db, 30)
    level = floor + max(10.0, 0.35 * (np.percentile(db, 99.5) - floor))
    loud = db > level
    out, last = [], -99.0
    for i in np.flatnonzero(loud):
        if t[i] - last > quiet and loud[i:i + 12].mean() >= 0.6:      # goes on for at least most of 0.12 s
            out.append(t[i])
            last = t[i]
        elif t[i] - last <= quiet:
            last = t[i]
    return out, level


def word_appears(t, phone, s):
    """The moment when the phone's screen changes, close to the speech that starts at s. None: not clear."""
    w = np.flatnonzero((t >= s - 1.2) & (t <= s + 0.3))
    usual = np.median(phone)
    if len(w) < 5 or phone[w].max() < usual + 0.5:
        return None
    return float(t[w[np.flatnonzero(phone[w] > usual + 0.4 * (phone[w].max() - usual))[0]]])


def hand_stops(t, far, word):
    """The first frame from which the hand stays at its final position until the word appears"""
    calm = far[(t >= word - 0.40) & (t < word)]        # the glove has just needed 0.5 s of stillness, so this part is still
    if len(calm) < 4:
        return None, None
    limit = 1.3 * calm.max() + 0.2
    away = np.flatnonzero((t < word - 0.40) & (far > limit))
    return (float(t[away[-1] + 1]) if len(away) else None), limit


def pictures(path, rows, t, phone, hands, sound, level, out):
    """One picture per word: the frames around the three moments, and the three curves below them"""
    want = {}
    step = float(np.median(np.diff(t)))
    for n, r in enumerate(rows):
        for k, (name, at) in enumerate([("still moving", r[0] and r[0] - 3 * step), ("hand stops", r[0]), ("just before the word", r[1] and r[1] - step),
                                        ("word appears", r[1]), ("speech starts", r[2])]):
            if at is not None:
                want.setdefault(int(np.argmin(np.abs(t - at))), []).append((n, k, name))
    got = {}
    for i, x in enumerate(frames(path)):
        for n, k, name in want.get(i, []):
            got[n, k] = (name, x.time, x.reformat(width=480, height=round(480 * x.height / x.width), format="rgb24").to_ndarray())
    for n, r in enumerate(rows):
        fig, ax = plt.subplots(2, 5, figsize=(17, 6.4), gridspec_kw={"height_ratios": [3, 2]})
        for k in range(5):
            ax[0, k].axis("off")
            if (n, k) in got:
                name, at, img = got[n, k]
                ax[0, k].imshow(img)
                ax[0, k].set_title(f"{name}\n{at:.3f} s", fontsize=11)
            ax[1, k].remove()
        a = fig.add_subplot(2, 1, 2)
        m = (t > r[2] - 3) & (t < r[2] + 0.8)
        if n in hands:
            a.plot(*hands[n], label="hand: difference from its final position", color="#a8780a")
        a.plot(t[m], phone[m], label="phone: change of the screen", color="#165d7d")
        a.set_ylabel("% of pixels")
        a.set_xlim(r[2] - 3, r[2] + 0.8)
        b = a.twinx()
        q = (sound[0] > r[2] - 3) & (sound[0] < r[2] + 0.8)
        b.plot(sound[0][q], sound[1][q], color="#999999", lw=.8, label="sound, dB")
        b.axhline(level, color="#cccccc", ls=":")
        for at, c in zip(r, ("#a8780a", "#165d7d", "#c9540f")):
            if at is not None:
                a.axvline(at, color=c, lw=2)
        a.legend(loc="upper left")
        fig.suptitle(f"Word {n + 1}: " + (f"word after {r[1] - r[0]:.2f} s, speech after {r[2] - r[0]:.2f} s" if r[0] and r[1] else "not clear, read it by eye"))
        fig.tight_layout()
        fig.savefig(os.path.join(out, f"word_{n + 1:02d}.png"), dpi=70)
        plt.close(fig)


def main():
    ap = argparse.ArgumentParser(description="Read the response times of the glove from a video.")
    ap.add_argument("video")
    ap.add_argument("--glove", help="box around the hand: left,top,width,height, each from 0 to 1")
    ap.add_argument("--phone", help="box around the word on the phone's screen")
    ap.add_argument("--out", default="times", help="output folder")
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    if not args.glove or not args.phone:
        x = next(frames(args.video))
        fig, ax = plt.subplots(figsize=(12, 12 * x.height / x.width))
        ax.imshow(x.to_ndarray(format="rgb24"), extent=(0, 1, 1, 0), aspect="auto")
        ax.set_xticks(np.arange(0, 1.01, .1))
        ax.set_yticks(np.arange(0, 1.01, .1))
        ax.grid(color="yellow", lw=.6)
        fig.savefig(os.path.join(args.out, "first_frame.png"), dpi=80, bbox_inches="tight")
        print("Look at first_frame.png in", os.path.abspath(args.out), "and give the boxes with --glove and --phone")
        return
    boxes = [tuple(float(v) for v in b.split(",")) for b in (args.glove, args.phone)]
    t, phone = phone_changes(args.video, boxes[1])
    sound = loudness(args.video)
    starts, level = speech_starts(*sound)
    words = [word_appears(t, phone, s) for s in starts]
    hands = hand_curves(args.video, words, boxes[0])
    rows = [(hand_stops(*hands[n], w)[0] if n in hands else None, w, s) for n, (w, s) in enumerate(zip(words, starts))]
    print(f"{len(t)} frames, one every {1000 * np.median(np.diff(t)):.0f} ms; {len(rows)} spoken words")
    with open(os.path.join(args.out, "times.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["word", "hand_stops_s", "word_appears_s", "speech_starts_s", "word_after_s", "speech_after_s", "note"])
        for n, (a, b, c) in enumerate(rows, 1):
            note = "not clear" if a is None or b is None else "too fast, look again" if b - a < HOLD - 0.05 else "speech before the word?" if c < b - 0.05 else ""
            line = [n] + [f"{v:.3f}" if v is not None else "" for v in (a, b, c)] + ([f"{b - a:.3f}", f"{c - a:.3f}"] if a and b else ["", ""]) + [note]
            w.writerow(line)
            print("  ", *line)
    pictures(args.video, rows, t, phone, hands, sound, level, args.out)
    ok = [(b - a, c - a) for a, b, c in rows if a and b and b - a >= HOLD - 0.05]
    if len(ok) > 1:
        m = np.array(ok)
        print(f"{len(ok)} clear words: word after {m[:, 0].mean():.2f} +- {m[:, 0].std(ddof=1):.2f} s, speech after {m[:, 1].mean():.2f} +- {m[:, 1].std(ddof=1):.2f} s")
    print("Now look at every picture in", os.path.abspath(args.out), "and correct times.csv where a moment is wrong")


if __name__ == "__main__":
    main()
