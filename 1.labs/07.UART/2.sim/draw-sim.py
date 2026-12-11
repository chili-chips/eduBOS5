#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Draw lab 7's pictures from a bench run (run-sim.sh writes the traces):
#   frame.png       one byte, 'K', on the line: start, D0..D7, stop, and
#                   where the receiver samples it (output/trace.csv)
#   baud-error.png  'U' sent at 0 %, +4 %, -4 % and +7 % off 115200 baud:
#                   the sender's bits and the receiver's samples
#                   (output/trace.csv)
#   fifo.png        the FIFO's fill while the echo is paused, then let go
#                   (output/fifo.csv)
#   terminal.png    what the PC's terminal shows: the bytes that came back
#                   in the first test (output/term.txt)
#
# usage:  python3 draw-sim.py <2.sim/output> <out dir>
#         (or PICS=1 bash run-sim.sh: into the lab's 0.doc)
# Needs matplotlib.

import csv
import os
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import FancyBboxPatch, Rectangle  # noqa: E402

BG = "#FFFEF2"
LINE = "#1F3A93"  # the line (dark blue)
OK = "#1E7B34"  # a sample in the right bit (dark green, a circle)
BAD = "#C0392B"  # a sample in the wrong bit (dark red, a cross)
CELL = ["#FFE3B3", "#FFF3DA"]  # bit cells, two shades of orange
EDGE = "#B36B00"
BIT_US = 1e6 / 115200
NAMES = ["start"] + [f"D{i}" for i in range(8)] + ["stop"]
S_START, S_DATA, S_STOP = 1, 2, 3  # uart_rx's states, as the bench logs them


def read_trace(out):
    cases = {}
    with open(os.path.join(out, "trace.csv")) as f:
        for r in csv.DictReader(f):
            c = cases.setdefault(r["case"], {"edge": [], "sample": []})
            c[r["kind"]].append((int(r["index"]), float(r["ns"]) / 1000.0, int(r["value"])))
    return cases


def which_bit(edges, t):
    for (i, t0, _), (_, t1, _) in zip(edges, edges[1:]):
        if t0 <= t < t1:
            return i
    return len(edges) - 1  # after the stop bit: the idle line


def draw_byte(ax, case, title, show_names=True):
    """The sender's bits as cells, the line, the receiver's samples. Returns
    the byte the receiver read and how many samples fell in the wrong bit."""
    edges, samples = case["edge"], case["sample"]
    t0 = edges[0][1]
    for (i, ta, v), (_, tb, _) in zip(edges, edges[1:]):
        a, b = ta - t0, tb - t0
        ax.add_patch(Rectangle((a, -0.35), b - a, 1.7, facecolor=CELL[i % 2], edgecolor=EDGE,
                               linewidth=0.8, zorder=0))
        if show_names:
            ax.text((a + b) / 2, 1.48, NAMES[i], ha="center", va="bottom", fontsize=10,
                    color="#333333")
        ax.text((a + b) / 2, 0.5, str(v), ha="center", va="center", fontsize=12,
                fontweight="bold", color="#7A4A00")
    end = edges[-1][1] - t0
    xs, ys = [-0.6 * BIT_US, 0.0], [1, 1]
    for i, ta, v in edges:
        xs += [ta - t0, ta - t0]
        ys += [ys[-1], v]
    xs.append(end + 0.6 * BIT_US)
    ys.append(1)
    ax.plot(xs, ys, color=LINE, lw=2.4, zorder=2)

    data, wrong, k = 0, 0, 0
    for st, t, v in samples:
        want = 0 if st == S_START else (9 if st == S_STOP else 1 + k)
        got = which_bit(edges, t)
        good = got == want
        wrong += 0 if good else 1
        x = t - t0
        ax.plot([x, x], [-0.35, 1.35], color=OK if good else BAD, lw=1, ls=":", zorder=1)
        ax.plot(x, v, marker="o" if good else "X", ms=10 if good else 12, zorder=3,
                markerfacecolor="white" if good else BAD, markeredgecolor=OK if good else BAD,
                markeredgewidth=2)
        if st == S_DATA:
            data |= v << k
            k += 1
    ax.set_xlim(-0.6 * BIT_US, end + 0.6 * BIT_US)
    ax.set_ylim(-0.45, 1.9)
    ax.set_yticks([0, 1])
    ax.set_yticklabels(["0", "1"])
    ax.set_facecolor(BG)
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    ax.set_title(title, fontsize=13, fontweight="bold", loc="left")
    return data, wrong


def frame(cases, dst):
    fig, ax = plt.subplots(figsize=(13, 4.6), facecolor=BG)
    c = cases["frame"]
    data, _ = draw_byte(ax, c, "One byte on the line: 'K' = 0x4B = 0100 1011, sent bit 0 first")
    t0 = c["edge"][0][1]
    s = [t - t0 for _, t, _ in c["sample"]]
    y = -0.75
    ax.annotate("", xy=(s[0], y), xytext=(0, y), arrowprops=dict(arrowstyle="<->", lw=1.5),
                annotation_clip=False)
    ax.text(s[0] / 2, y - 0.08, "half a bit:\nstill 0? a start", ha="center", va="top",
            fontsize=10)
    ax.annotate("", xy=(s[2], y), xytext=(s[1], y), arrowprops=dict(arrowstyle="<->", lw=1.5),
                annotation_clip=False)
    ax.text((s[1] + s[2]) / 2, y - 0.08, f"one bit: {s[2] - s[1]:.2f} µs\n(938 clocks)",
            ha="center", va="top", fontsize=10)
    ax.text(s[-1], y - 0.08, "stop bit 1?\nelse a framing error", ha="center", va="top",
            fontsize=10)
    ax.set_xlabel("time from the start edge, µs", fontsize=11, labelpad=52)
    ax.text(1.0, 1.02, f"the receiver read 0x{data:02X}  (circles: its samples, one a bit, "
            "in the middle)", transform=ax.transAxes, ha="right", fontsize=10, color=OK)
    fig.tight_layout()
    fig.savefig(os.path.join(dst, "frame.png"), dpi=110, facecolor=BG)
    plt.close(fig)


def baud_error(cases, dst):
    rows = [("0 %", "exactly 115200 baud"), ("+4 %", "the sender 4 % fast: shorter bits"),
            ("-4 %", "the sender 4 % slow: longer bits"),
            ("+7 %", "the sender 7 % fast: too much")]
    fig, axs = plt.subplots(len(rows), 1, figsize=(13, 11), facecolor=BG, sharex=True)
    for ax, (name, what) in zip(axs, rows):
        data, wrong = draw_byte(ax, cases[name], f"{name}: {what}", show_names=(name == "0 %"))
        ok = data == 0x55 and wrong == 0
        res = ("read 'U', right" if ok else
               f"read 0x{data:02X}, wrong: {wrong} sample{'s' if wrong != 1 else ''} "
               "in the wrong bit")
        ax.text(1.0, 1.02, res, transform=ax.transAxes, ha="right", fontsize=11,
                fontweight="bold", color=OK if ok else BAD)
    right = max(c["edge"][-1][1] - c["edge"][0][1] for c in (cases[n] for n, _ in rows))
    axs[-1].set_xlim(-0.6 * BIT_US, right + 0.6 * BIT_US)
    axs[-1].set_xlabel("time from the start edge, µs", fontsize=11)
    fig.suptitle("Baud error: the receiver keeps its own beat, and the samples drift\n"
                 "circle: in the right bit; cross: in the wrong one", fontsize=14)
    fig.tight_layout(rect=(0, 0, 1, 0.95))
    fig.savefig(os.path.join(dst, "baud-error.png"), dpi=110, facecolor=BG)
    plt.close(fig)


def fifo(out, dst):
    rows = []
    with open(os.path.join(out, "fifo.csv")) as f:
        for r in csv.DictReader(f):
            rows.append((float(r["ns"]) / 1e6, int(r["fill"]), int(r["oflow"]), int(r["paused"])))
    t0 = rows[0][0]
    fig, ax = plt.subplots(figsize=(12, 4.8), facecolor=BG)
    ax.set_facecolor(BG)
    xs, ys = [], []
    for t, n, _, _ in rows:
        if xs:
            xs.append(t - t0)
            ys.append(ys[-1])
        xs.append(t - t0)
        ys.append(n)
    ax.plot(xs, ys, color=LINE, lw=2.4)
    p = [t - t0 for t, _, _, paused in rows if paused]
    ax.axvspan(p[0], p[-1], color="#FFE3B3", zorder=0)
    ax.text((p[0] + p[-1]) / 2, 18.2, "paused (S2): the bytes pile up", ha="center",
            fontsize=11)
    ax.axhline(16, color="#555555", ls="--", lw=1)
    ax.text(xs[-1], 16.3, "full: 16 bytes (LED3)", ha="right", fontsize=10)
    lost = [t - t0 for t, _, o, _ in rows if o]
    ax.plot(lost, [16] * len(lost), "X", ms=12, color=BAD, label="a byte lost (LED5)")
    ax.text(p[-1] + 0.6, 13.5, "S2 again: out they go,\none every 87 µs,\nback to back",
            fontsize=10, va="center")
    ax.set_xlabel("time, ms", fontsize=11)
    ax.set_ylabel("bytes in the FIFO", fontsize=11)
    ax.set_ylim(-0.5, 19.5)
    ax.set_yticks(range(0, 17, 4))
    ax.legend(loc="upper left", fontsize=10, facecolor=BG)
    ax.set_title("The FIFO in the bench: 20 bytes into 16 places", fontsize=13,
                 fontweight="bold", loc="left")
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    fig.tight_layout()
    fig.savefig(os.path.join(dst, "fifo.png"), dpi=110, facecolor=BG)
    plt.close(fig)


def terminal(out, dst):
    with open(os.path.join(out, "term.txt"), newline="") as f:
        text = f.read()
    lines = text.replace("\r\n", "\n").rstrip("\n").split("\n")
    fig = plt.figure(figsize=(8, 1.0 + 0.4 * len(lines)), facecolor="white")
    ax = fig.add_axes((0, 0, 1, 1))
    ax.set_xlim(0, 100)
    top = 12 + 5 * len(lines)
    ax.set_ylim(0, top + 1)
    ax.axis("off")
    ax.add_patch(FancyBboxPatch((1, 1), 98, top - 1, boxstyle="round,pad=0,rounding_size=1.5",
                                facecolor="#1E1E1E", edgecolor="#555555"))
    ax.add_patch(Rectangle((1, top - 5), 98, 5, facecolor="#3C3C3C", edgecolor="none"))
    ax.text(3, top - 2.5, "serial terminal: 115200 baud, 8N1   (the bytes the bench got back)",
            color="#F0F0F0", fontsize=10, va="center")
    for i, line in enumerate(lines):
        ax.text(3, top - 9 - i * 5, line, color="#E8E8E8", fontsize=13, family="monospace",
                va="center")
    ax.add_patch(Rectangle((3, top - 9 - len(lines) * 5 - 1.6), 1.4, 3.4, facecolor="#E8E8E8"))
    fig.savefig(os.path.join(dst, "terminal.png"), dpi=110, facecolor="white")
    plt.close(fig)


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: draw-sim.py <2.sim/output> <out dir>")
    out, dst = sys.argv[1], sys.argv[2]
    os.makedirs(dst, exist_ok=True)
    cases = read_trace(out)
    frame(cases, dst)
    baud_error(cases, dst)
    fifo(out, dst)
    terminal(out, dst)
    print(f"draw-sim.py: frame.png, baud-error.png, fifo.png, terminal.png in {dst}")


if __name__ == "__main__":
    main()
