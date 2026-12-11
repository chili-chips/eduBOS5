#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Draw lab 3's pictures from a bench run (run-sim.sh writes the traces):
#   led-patterns.png  each pattern, step by step: the LEDs as the bench saw
#                     them (output/debounce1/leds.csv)
#   bounce.png        one bouncy press of S1, with and without the
#                     debouncer: the pin, the synchronizer, the debouncer,
#                     the press pulses (output/debounce{1,0}/bounce.csv)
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
from matplotlib.patches import Circle  # noqa: E402

CLK_NS = 1000.0 / 108.0  # the chip's clock
TICK_CLKS = 20  # the bench's tick (tb_lab_3.sv); 5 ms on the board
NAMES = ["moving one", "moving zero", "thermometer", "Bang"]
ROWS = [7, 7, 13, 5]  # steps to show: one round and back to the start
LIT, LIT_EDGE, DARK, DARK_EDGE = "#FF9F1C", "#E07000", "#3A3A44", "#22222A"
BG = "#FFFEF2"


def led_patterns(out, dst):
    seqs = {p: [] for p in range(4)}
    with open(os.path.join(out, "debounce1", "leds.csv")) as f:
        for r in csv.DictReader(f):
            p = int(r["pattern"])
            if len(seqs[p]) < ROWS[p] and int(r["step"]) == len(seqs[p]):
                seqs[p].append(r["leds"])  # LED5..LED0
    fig, axs = plt.subplots(1, 4, figsize=(12, 6.2), facecolor=BG)
    for p, ax in enumerate(axs):
        ax.set_facecolor(BG)
        rows = seqs[p]
        for i, bits in enumerate(rows):
            for led in range(6):
                on = bits[5 - led] == "1"
                ax.add_patch(Circle((led, -i), 0.36, facecolor=LIT if on else DARK,
                                    edgecolor=LIT_EDGE if on else DARK_EDGE, linewidth=1.5))
                if on:
                    ax.add_patch(Circle((led, -i), 0.48, facecolor=LIT, alpha=0.25,
                                        linewidth=0))
            ax.text(-0.9, -i, str(i), ha="right", va="center", fontsize=9, color="#666666")
        for led in range(6):
            ax.text(led, 0.8, f"LED{led}", ha="center", fontsize=8, color="#444444")
        ax.set_title(NAMES[p], fontsize=14, fontweight="bold", pad=18)
        ax.set_xlim(-1.4, 5.6)
        ax.set_ylim(-max(ROWS) + 0.4, 1.3)
        ax.set_aspect("equal")
        ax.axis("off")
    fig.text(0.01, 0.5, "step  ↓", rotation=90, va="center", fontsize=11, color="#666666")
    fig.suptitle("The four patterns, step by step (from the bench)", fontsize=16)
    fig.tight_layout(rect=(0.02, 0, 1, 0.93))
    fig.savefig(os.path.join(dst, "led-patterns.png"), dpi=110, facecolor=BG)
    plt.close(fig)


SIGS = [("btn", "S1 pin (bouncy)", "#0050EF"),
        ("btn_sync", "synchronized", "#1BA1E2"),
        ("btn_clean", "debounced", "#60A917"),
        ("press", "press pulse", "#E51400")]


def read_trace(path):
    ev = []
    with open(path) as f:
        for r in csv.DictReader(f):
            ev.append((float(r["ns"]), r["signal"], int(r["value"])))
    return ev


def wave(ev, sig, t0, t1):
    xs, ys, v = [t0], [0], 0
    for t, s, val in ev:
        if s == sig and t0 <= t <= t1:
            xs += [t, t]
            ys += [v, val]
            v = val
    xs.append(t1)
    ys.append(v)
    return xs, ys


def bounce(out, dst):
    runs = [("with the debouncer", read_trace(os.path.join(out, "debounce1", "bounce.csv"))),
            ("without it", read_trace(os.path.join(out, "debounce0", "bounce.csv")))]
    tick_ns = TICK_CLKS * CLK_NS
    fig, axs = plt.subplots(2, 1, figsize=(12, 7.5), facecolor=BG)
    for ax, (title, ev) in zip(axs, runs):
        ax.set_facecolor(BG)
        t0 = ev[0][0] - tick_ns
        t1 = t0 + 17 * tick_ns
        presses = 0
        sigs = [x for x in SIGS if title.startswith("with ") or x[0] != "btn_clean"]
        for k, (sig, label, col) in enumerate(sigs):
            xs, ys = wave(ev, sig, t0, t1)
            y0 = (len(SIGS) - 1 - k) * 1.6 if k < 2 or len(sigs) == 4 else (len(SIGS) - 2 - k) * 1.6
            ax.plot([(x - t0) / tick_ns for x in xs], [y0 + y for y in ys], color=col, lw=2)
            ax.text(-0.25, y0 + 0.4, label, ha="right", va="center", fontsize=11, color=col,
                    fontweight="bold")
            if sig == "press":
                presses = sum(1 for t, s, v in ev if s == sig and v == 1 and t0 <= t <= t1)
        for t, s, v in ev:  # the debouncer's samples
            if s == "tick" and v == 1 and t0 <= t <= t1:
                ax.axvline((t - t0) / tick_ns, color="#999999", lw=0.8, ls=":")
        ax.set_title(f"{title}: one press, {presses} press pulse{'s' if presses != 1 else ''}",
                     fontsize=14, fontweight="bold", loc="left")
        ax.set_xlim(0, 17)
        ax.set_ylim(-0.4, len(SIGS) * 1.6)
        ax.set_yticks([])
        for side in ("top", "right", "left"):
            ax.spines[side].set_visible(False)
        ax.set_xlabel("time, in ticks (dotted: the debouncer samples; a tick is 5 ms on the board)",
                      fontsize=10)
    fig.tight_layout()
    fig.subplots_adjust(left=0.17)
    fig.savefig(os.path.join(dst, "bounce.png"), dpi=110, facecolor=BG)
    plt.close(fig)


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: draw-sim.py <2.sim/output> <out dir>")
    out, dst = sys.argv[1], sys.argv[2]
    os.makedirs(dst, exist_ok=True)
    led_patterns(out, dst)
    bounce(out, dst)
    print(f"draw-sim.py: led-patterns.png, bounce.png in {dst}")


if __name__ == "__main__":
    main()
