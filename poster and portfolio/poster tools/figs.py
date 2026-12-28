"""The charts of the poster, drawn from the measured numbers (facts). Sizes in points as printed."""
import math

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.font_manager import fontManager

FACE = "Liberation Serif" if any(f.name == "Liberation Serif" for f in fontManager.ttflist) else "Times New Roman"
TEAL, ORANGE, RED, INK, GRID = "#156082", "#C8570F", "#B3261E", "#111D2D", "#D5DCE4"
plt.rcParams.update({"font.family": FACE, "mathtext.fontset": "stix", "font.size": 13.5, "text.color": INK,
                     "axes.edgecolor": INK, "axes.labelcolor": INK, "xtick.color": INK, "ytick.color": INK,
                     "axes.spines.top": False, "axes.spines.right": False, "axes.linewidth": 1.1, "axes.axisbelow": True})


def wilson(ok, n, z=1.96):
    p = ok / n
    mid = (p + z * z / (2 * n)) / (1 + z * z / n)
    half = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / (1 + z * z / n)
    return max(0, mid - half), min(1, mid + half)


def _new(w, h):
    fig, ax = plt.subplots(figsize=(w / 72, h / 72))
    return fig, ax


def _save(fig, path):
    fig.savefig(path, dpi=300, facecolor="white")
    plt.close(fig)
    return path


def trials(f, path, w=236, h=124):
    """Fig. 5: the same test samples, with the finger values only and with the hand's direction"""
    t = f["test"]
    fig, ax = _new(w, h)
    vals = [t["fingers_right"] / t["n"], t["right"] / t["n"]]
    err = [[v - wilson(k, t["n"])[0] for v, k in zip(vals, (t["fingers_right"], t["right"]))],
           [wilson(k, t["n"])[1] - v for v, k in zip(vals, (t["fingers_right"], t["right"]))]]
    ax.bar([0, 1], [100 * v for v in vals], width=.55, color=[ORANGE, TEAL], edgecolor=INK, lw=.8,
           yerr=[[100 * e for e in s] for s in err], error_kw=dict(ecolor=INK, capsize=5, lw=1.3))
    for i, v in enumerate(vals):
        ax.text(i, 100 * v / 2, f"{100 * v:.1f}", ha="center", va="center", color="white", weight="bold", fontsize=14)
    ax.axhline(80, color=RED, ls="--", lw=1.2)
    ax.text(2.16, 82, "Target\n80%", color=RED, ha="right", va="bottom", fontsize=11.5, weight="bold", linespacing=.95)
    ax.set_xlim(-.45, 2.2)
    ax.set_ylim(0, 108)
    ax.set_yticks([0, 50, 100])
    ax.set_xticks([0, 1], ["Trial 1", "Trial 2"])
    ax.set_ylabel("Accuracy (%)")
    ax.grid(axis="y", color=GRID, lw=.8)
    fig.subplots_adjust(left=.21, right=.99, top=.97, bottom=.18)
    return _save(fig, path)


def curve(path, w=292, h=150):
    """Fig. 7: calculated from Equations 5 and 6"""
    fig, ax = _new(w, h)
    r = [i for i in range(8, 601)]
    n = [4095 * 200 / (200 + v) for v in r]
    ax.plot(r, n, color=TEAL, lw=2.2)
    for v, dx, dy in ((100, 24, 330), (200, 24, 330)):
        y = 4095 * 200 / (200 + v)
        ax.plot([v], [y], "o", color=ORANGE, mec=INK, ms=7)
        ax.annotate(f"{v} kΩ → N = {y:.0f}", (v, y), (v + dx, y + dy), fontsize=13)
    ax.set_xlim(0, 600)
    ax.set_ylim(0, 4095)
    ax.set_yticks([0, 1000, 2000, 3000, 4095])
    ax.set_xticks([0, 200, 400, 600])
    ax.grid(color=GRID, lw=.8)
    ax.set_xlabel("Sensor resistance $R_{flex}$ (kΩ)".replace("flex", r"\mathrm{flex}"), labelpad=1)
    ax.set_ylabel("Reading N", labelpad=2)
    fig.subplots_adjust(left=.185, right=.955, top=.95, bottom=.245)
    return _save(fig, path)


def signs(f, path, w=292, h=262):
    """Fig. 8: every sign with its 95% range"""
    s = f["live"]["signs"]
    n = 2 * f["live"]["tries"]
    order = sorted(s, key=lambda k: (sum(s[k]), k), reverse=False)
    order = sorted(s, key=lambda k: (sum(s[k]), [-ord(c) for c in k]))
    fig, ax = _new(w, h)
    low = 100.0
    for i, k in enumerate(order):
        ok = sum(s[k])
        a, b = wilson(ok, n)
        low = min(low, 100 * a)
        ax.plot([100 * a, 100 * b], [i, i], color=TEAL, lw=1.6)
        for e in (a, b):
            ax.plot([100 * e] * 2, [i - .28, i + .28], color=TEAL, lw=1.4)
        ax.plot([100 * ok / n], [i], "o", color=TEAL, mec=INK, ms=6, mew=.8)
    ax.axvline(80, color=INK, ls="--", lw=1.2, alpha=.7)
    ax.text(79, len(order) - .1, "Each sign ≥ 80%", ha="right", va="bottom", fontsize=11.5, weight="bold", alpha=.75)
    ax.set_yticks(range(len(order)), order, fontsize=11.2)
    ax.set_ylim(-.7, len(order) + .9)
    ax.set_xlim(min(55, 10 * math.floor(low / 10)), 101.5)
    ax.grid(axis="x", color=GRID, lw=.8)
    ax.tick_params(axis="y", length=2, pad=2)
    ax.set_xlabel("Right answers (%)", labelpad=1)
    fig.subplots_adjust(left=.305, right=.955, top=.995, bottom=.12)
    return _save(fig, path)


def wearers(f, path, w=292, h=176):
    """Fig. 9: wearer A against wearer B, the number of signs on every point"""
    s, n = f["live"]["signs"], f["live"]["tries"]
    where = {}
    for k, (a, b) in s.items():
        where.setdefault((a, b), []).append(k)
    low = min(min(p) for p in where)
    fig, ax = _new(w, h)
    ax.plot([low - .6, n + .5], [low - .6, n + .5], ls="--", color=INK, lw=1.1, alpha=.6)
    turn = math.degrees(math.atan2(h * .765, w * .83))
    ax.text(low - .45, low - .32, "same score", fontsize=11, style="italic", ha="left", va="bottom", alpha=.75, rotation=turn, rotation_mode="anchor")
    for (a, b), k in where.items():
        ax.scatter([a], [b], s=110 + 45 * (len(k) - 1), color=TEAL, edgecolor=INK, lw=.8, zorder=3)
        ax.text(a, b - .02, str(len(k)), color="white", ha="center", va="center", fontsize=11, weight="bold", zorder=4)
    ax.set_xlim(low - .6, n + .6)
    ax.set_ylim(low - .6, n + .6)
    step = 1 if n - low <= 6 else 2
    ax.set_xticks(range(n, int(low) - 1, -step))
    ax.set_yticks(range(n, int(low) - 1, -step))
    ax.grid(color=GRID, lw=.8)
    ax.set_xlabel(f"Wearer A: right of {n}", labelpad=1)
    ax.set_ylabel(f"Wearer B: right of {n}", labelpad=3)
    fig.subplots_adjust(left=.155, right=.985, top=.97, bottom=.205)
    return _save(fig, path)


def times(f, path, w=292, h=160):
    """Fig. 10: mean and standard deviation of the filmed trials"""
    word, speech = f["response"]["word"], f["response"]["speech"]
    fig, ax = _new(w, h)
    m, sd = [mean(word), mean(speech)], [stdev(word), stdev(speech)]
    ax.bar([0, 1], m, width=.45, color=[TEAL, ORANGE], edgecolor=INK, lw=.8, yerr=sd,
           error_kw=dict(ecolor=INK, capsize=6, lw=1.4))
    for i, v in enumerate(m):
        ax.text(i, v / 2, f"{v:.2f}", ha="center", va="center", color="white", weight="bold", fontsize=14.5)
    top = max(1.25, max(a + b for a, b in zip(m, sd)) * 1.12)
    ax.axhline(1, color=RED, ls="--", lw=1.3)
    ax.text(-.46, 1.02, "Required 1 s", color=RED, weight="bold", ha="left", va="bottom", fontsize=12.5)
    ax.set_ylim(0, top)
    ax.set_xlim(-.5, 1.5)
    ax.set_xticks([0, 1], ["Word on screen", "Speech starts"])
    ax.set_ylabel("Time (s)")
    ax.grid(axis="y", color=GRID, lw=.8)
    fig.subplots_adjust(left=.155, right=.985, top=.97, bottom=.145)
    return _save(fig, path)


def pairs(f, path, w=292, h=176):
    """Fig. 11: every filmed trial"""
    word, speech = f["response"]["word"], f["response"]["speech"]
    fig, ax = _new(w, h)
    top = max(1.25, max(word + speech) * 1.08)
    ax.plot([0, top], [0, top], ls="--", color=INK, lw=1.1, alpha=.6)
    ax.text(top * .52, top * .47, "speech = word", fontsize=11, style="italic", ha="left", va="top", alpha=.75)
    ax.axhline(1, color=RED, ls=":", lw=1.3)
    ax.axvline(1, color=RED, ls=":", lw=1.3)
    ax.text(top * .015, 1.02, "Required 1 s", color=RED, weight="bold", ha="left", va="bottom", fontsize=11.5)
    ax.scatter(word, speech, s=34, color=ORANGE, edgecolor=INK, lw=.7, zorder=3)
    ax.set_xlim(0, top)
    ax.set_ylim(0, top)
    ax.grid(color=GRID, lw=.8)
    ax.set_xlabel("Word on screen (s)", labelpad=1)
    ax.set_ylabel("Speech starts (s)", labelpad=3)
    fig.subplots_adjust(left=.155, right=.955, top=.97, bottom=.205)
    return _save(fig, path)


def mean(v):
    return sum(v) / len(v)


def stdev(v):
    m = mean(v)
    return math.sqrt(sum((x - m) ** 2 for x in v) / (len(v) - 1))
