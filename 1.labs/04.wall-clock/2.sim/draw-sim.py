#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Draw lab 4's pictures from a bench run (run-sim.sh writes what they need,
# in output/noon):
#   sim-frame.png      the frame showing 12:34:56 (frame.ppm)
#   screen-layout.png  the same frame with its 40 x 30 tiles and the clock's
#                      digits marked
#   blanking.png       a frame in time: the picture, the blanking, and when
#                      the painter's three passes write (writes.csv)
#   divide.png         45296 s to 12:34:56, step by step, and the last
#                      step bit by bit, as sec_to_hms did it (conv.csv,
#                      bits.csv)
#
# usage:  python3 draw-sim.py <2.sim/output> <out dir>
#         (or PICS=1 bash run-sim.sh: into the lab's 0.doc)
# Needs matplotlib and Pillow.

import csv
import os
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import Rectangle  # noqa: E402
from PIL import Image  # noqa: E402

BG = "#FFFEF2"
INK = "#222222"
BLUE = "#1F6FD1"
HT, VT, VA = 1360, 741, 720  # MODE_1280X720_RB2: clocks a line, lines a frame, visible
TW, TH = 32, 24  # a tile
COL0, ROW0, NCOLS, NROWS = 3, 10, 33, 9  # the clock, in tiles (clock_pkg)
SLOTS = [(0, 4, "H"), (5, 4, "H"), (10, 1, ":"), (12, 4, "M"), (17, 4, "M"), (22, 1, ":"),
         (24, 4, "S"), (29, 4, "S")]


def sim_frame(run, dst):
    img = Image.open(os.path.join(run, "frame.ppm"))
    img.save(os.path.join(dst, "sim-frame.png"), optimize=True)
    return img


def screen_layout(img, dst):
    fig = plt.figure(figsize=(12.8, 7.9), facecolor=BG)
    ax = fig.add_axes((0.04, 0.02, 0.92, 0.86))
    ax.imshow(img, interpolation="nearest")
    for c in range(1, 40):
        ax.axvline(c * TW - 0.5, color="#5A7DB8", lw=0.5, alpha=0.6)
    for r in range(1, 30):
        ax.axhline(r * TH - 0.5, color="#5A7DB8", lw=0.5, alpha=0.6)
    x0, y0 = COL0 * TW - 0.5, ROW0 * TH - 0.5
    ax.add_patch(Rectangle((x0, y0), NCOLS * TW, NROWS * TH, fill=False, ec="#FFD400", lw=2.5,
                           ls="--"))
    for c, w, name in SLOTS:
        ax.add_patch(Rectangle((x0 + c * TW, y0), w * TW, NROWS * TH, fill=False, ec="#7FD6FF",
                               lw=1.5))
        ax.text(x0 + (c + w / 2) * TW, y0 - 10, name, color="white", ha="center", va="bottom",
                fontsize=15, fontweight="bold")
    ax.text(x0, y0 + NROWS * TH + 8, f"the clock: {NCOLS} x {NROWS} tiles, from column {COL0}, "
            f"row {ROW0}", color="#FFD400", va="top", fontsize=13)
    ax.text(x0 + 4 * TW, y0 + NROWS * TH + 44,
            "a digit: 4 x 9 tiles = 128 x 216 pixels; a colon: 1 tile wide; a blank tile between",
            color="#7FD6FF", va="top", fontsize=12)
    ax.set_xticks([c * TW + TW / 2 for c in range(0, 40, 3)], [str(c) for c in range(0, 40, 3)])
    ax.set_yticks([r * TH + TH / 2 for r in range(0, 30, 3)], [str(r) for r in range(0, 30, 3)])
    ax.tick_params(labelsize=9, colors="#555555")
    ax.set_xlabel("tile column", fontsize=10)
    fig.suptitle("The screen: 40 x 30 tiles of 32 x 24 pixels (blue lines), "
                 "the clock in the middle (from the bench)", fontsize=15, y=0.97)
    fig.savefig(os.path.join(dst, "screen-layout.png"), dpi=100, facecolor=BG)
    plt.close(fig)


def blanking(run, dst):
    rows = list(csv.DictReader(open(os.path.join(run, "writes.csv"))))
    kinds = {12288: "the characters (once)", 2048: "clear the map (once)",
             297: "draw the time (each second)"}
    passes = {}
    for r in rows:
        n = int(r["writes"])
        if n in kinds and n not in passes:
            passes[n] = r
    blank = int(rows[0]["blank_clocks"])
    fig, axs = plt.subplots(4, 1, figsize=(12, 6.8), facecolor=BG,
                            gridspec_kw={"height_ratios": [1.2, 1, 1, 1]})
    # one frame, in lines
    ax = axs[0]
    ax.set_facecolor(BG)
    ax.add_patch(Rectangle((0, 0), VA, 1, fc="#BFD7F5", ec=INK))
    ax.add_patch(Rectangle((VA, 0), VT - VA, 1, fc="#333333", ec=INK, hatch="//"))
    ax.text(VA / 2, 0.5, f"the picture: {VA} lines, the frame buffer reads its RAMs. "
            "No writes here!", ha="center", va="center", fontsize=12)
    ax.annotate(f"blanking: {VT - VA} lines\n= {blank} clocks", xy=(VA + 10, 1),
                xytext=(VA - 160, 1.55), fontsize=11, ha="center",
                arrowprops={"arrowstyle": "->", "color": INK})
    ax.set_xlim(0, VT)
    ax.set_ylim(0, 2.2)
    ax.set_yticks([])
    ax.set_title("One frame, 16.5 ms at 60.48 MHz: a line is 1360 clocks", fontsize=13,
                 loc="left")
    ax.set_xlabel("line", fontsize=10)
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    # each pass, in the blanking, in clocks
    for ax, n in zip(axs[1:], (12288, 2048, 297)):
        ax.set_facecolor(BG)
        ax.add_patch(Rectangle((0, 0), blank, 1, fc="#DDDDDD", ec=INK, hatch="//"))
        r = passes.get(n)
        if r:
            a, b = int(r["first"]), int(r["last"])
            ax.add_patch(Rectangle((a, 0), b - a + 1, 1, fc="#FF5500", ec=INK))
            ax.text(b + 300, 0.5, f"{n} writes, clocks {a} to {b}: "
                    f"{100 * (b - a + 1) / blank:.0f}% of the blanking", va="center",
                    fontsize=11, bbox={"fc": "white", "ec": "none", "pad": 2})
        ax.set_xlim(0, blank)
        ax.set_ylim(0, 1)
        ax.set_yticks([])
        ax.set_title(kinds[n], fontsize=12, loc="left")
        for s in ("top", "right", "left"):
            ax.spines[s].set_visible(False)
    axs[-1].set_xlabel("clocks into the blanking (orange: the painter writes; grey: idle)",
                       fontsize=10)
    fig.suptitle("Writes only in the blanking, each pass in one: never half a time on screen",
                 fontsize=14)
    fig.tight_layout(rect=(0, 0, 1, 0.95))
    fig.savefig(os.path.join(dst, "blanking.png"), dpi=100, facecolor=BG)
    plt.close(fig)


def divide(run, dst):
    steps = list(csv.DictReader(open(os.path.join(run, "conv.csv"))))
    bits = list(csv.DictReader(open(os.path.join(run, "bits.csv"))))
    what = ["days", "hours", "minutes", "hours: tens", "minutes: tens", "seconds: tens"]
    rest = ["the time of day", "the rest, in seconds", "seconds", "hours: ones", "minutes: ones",
            "seconds: ones"]
    fig, axs = plt.subplots(2, 1, figsize=(12, 9.2), facecolor=BG,
                            gridspec_kw={"height_ratios": [1.15, 1]})
    ax = axs[0]
    ax.axis("off")
    ax.set_title(f"{steps[0]['dividend']} seconds to HH:MM:SS: six long divisions, "
                 "64 clocks each, one subtractor", fontsize=14, loc="left")
    head = ["step", "dividend", "÷", "quotient", "remainder"]
    cells = []
    for i, s in enumerate(steps):
        cells.append([s["step"], s["dividend"], s["divisor"], f"{s['quotient']}  ({what[i]})",
                      f"{s['remainder']}  ({rest[i]})"])
    t = ax.table(cellText=cells, colLabels=head, loc="center", cellLoc="left",
                 colWidths=[0.07, 0.16, 0.1, 0.3, 0.33])
    t.auto_set_font_size(False)
    t.set_fontsize(12)
    t.scale(1, 1.9)
    for (r, c), cell in t.get_celld().items():
        cell.set_edgecolor("#999999")
        if r == 0:
            cell.set_facecolor("#DCE8F7")
            cell.set_text_props(fontweight="bold")
        elif c in (3, 4) and r >= 4:
            cell.set_facecolor("#FFE2CC")
    h = [int(s["quotient"]) for s in steps[3:]]
    o = [int(s["remainder"]) for s in steps[3:]]
    ax.text(0.5, -0.02, f"the digits (orange):  {h[0]}{o[0]} : {h[1]}{o[1]} : {h[2]}{o[2]}",
            transform=ax.transAxes, ha="center", fontsize=15, fontweight="bold")

    ax = axs[1]
    ax.axis("off")
    last = bits[-6:]
    ax.set_title(f"Step 5 bit by bit: {steps[5]['dividend']} ÷ 10 in binary. "
                 "The last 6 of its 64 clocks (before them, all bits are 0)",
                 fontsize=13, loc="left")
    head = ["clock", "rem", "+ next bit", "= trial", "10 fits?", "rem after", "quotient so far"]
    cells = []
    for b in last:
        tr = int(b["trial"])
        fit = b["fits"] == "1"
        cells.append([b["clock"], f"{int(b['rem']):b}", b["next_bit"], f"{tr:b} ({tr})",
                      "yes: - 10, quotient bit 1" if fit else "no: quotient bit 0",
                      f"{int(b['rem_after'])}", b["quotient_bits"].lstrip("0") or "0"])
    t = ax.table(cellText=cells, colLabels=head, loc="center", cellLoc="left",
                 colWidths=[0.07, 0.09, 0.1, 0.13, 0.27, 0.1, 0.16])
    t.auto_set_font_size(False)
    t.set_fontsize(12)
    t.scale(1, 1.8)
    for (r, c), cell in t.get_celld().items():
        cell.set_edgecolor("#999999")
        if r == 0:
            cell.set_facecolor("#DCE8F7")
            cell.set_text_props(fontweight="bold")
    q = int(last[-1]["quotient_bits"], 2)
    ax.text(0.5, -0.02, f"quotient {last[-1]['quotient_bits'].lstrip('0')} = {q}, "
            f"remainder {last[-1]['rem_after']}: the digits {q} and {last[-1]['rem_after']}",
            transform=ax.transAxes, ha="center", fontsize=13)
    fig.tight_layout(h_pad=3)
    fig.savefig(os.path.join(dst, "divide.png"), dpi=100, facecolor=BG)
    plt.close(fig)


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: draw-sim.py <2.sim/output> <out dir>")
    run, dst = os.path.join(sys.argv[1], "noon"), sys.argv[2]
    os.makedirs(dst, exist_ok=True)
    img = sim_frame(run, dst)
    screen_layout(img, dst)
    blanking(run, dst)
    divide(run, dst)
    print(f"draw-sim.py: sim-frame.png, screen-layout.png, blanking.png, divide.png in {dst}")


if __name__ == "__main__":
    main()
