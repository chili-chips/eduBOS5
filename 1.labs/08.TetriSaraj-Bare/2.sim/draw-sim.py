#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 8's field pictures, from the bench's log: tb_soc.sv (APP=tetris)
# prints the field as the screen shows it at a few moments, a line a row:
# "tetris: field <moment> <row> <40 characters>" (. empty, I T O Z S L J
# the pieces, = the wall, # a full column). Drawn in the game's colours:
#
#   lab8-entry.png  piece 1 enters on the right and falls toward the wall;
#                   piece 2 enters on the left (moments entry1, piece1,
#                   entry2)
#   lab8-clear.png  a column clear, step by step: piece 15 enters, lands and
#                   fills column 18, which flashes, then goes; the rest of
#                   that side moves one column to the wall (stacked, flash,
#                   cleared)
#
# usage:  python3 draw-sim.py <the bench's log> <out dir>
# Needs Python 3 with matplotlib.

import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

BG = "#FFFEF2"
INK = "#222222"
RED = "#C00000"
# the 16 CGA colours of eduSOC's video (4.sw/drivers/video.h), as tetris_game.h
# uses them: a block's fill, its edge (top and right)
CGA = {"black": "#000000", "blue": "#0000AA", "green": "#00AA00", "cyan": "#00AAAA",
       "red": "#AA0000", "magenta": "#AA00AA", "brown": "#AA5500", "light_grey": "#AAAAAA",
       "dark_grey": "#555555", "light_blue": "#5555FF", "light_green": "#55FF55",
       "light_cyan": "#55FFFF", "light_red": "#FF5555", "light_magenta": "#FF55FF",
       "yellow": "#FFFF55", "white": "#FFFFFF"}
# block_fill and block_edge of tetris_game.h, by the log's character
LOOK = {"I": ("light_green", "green"), "T": ("light_blue", "blue"), "O": ("light_red", "red"),
        "Z": ("yellow", "brown"), "S": ("magenta", "blue"), "L": ("light_magenta", "magenta"),
        "J": ("brown", "red"), "=": ("light_grey", "dark_grey"), "#": ("white", "light_grey")}


def read_log(path):
    """{moment: {row: string}}"""
    f = {}
    with open(path, errors="replace") as fh:
        for line in fh:
            i = line.find("tetris: field ")
            if i < 0:
                continue
            w = line[i:].split()
            # the rows HDMI shows: 1 to 22, the play rows (the LCD also shows
            # the walls, rows 0 and 23)
            if len(w) == 5 and len(w[4]) == 40 and 1 <= int(w[3]) <= 22:
                f.setdefault(w[2], {})[int(w[3])] = w[4]
    return f


def field(ax, rows, title):
    ys = sorted(rows)
    ax.set_xlim(-0.2, 40.2)
    ax.set_ylim(ys[-1] + 1.2, ys[0] - 0.2)
    ax.set_aspect("equal")
    ax.axis("off")
    ax.add_patch(plt.Rectangle((0, ys[0]), 40, len(ys), facecolor="black", edgecolor="#333333"))
    for y in ys:
        for x, ch in enumerate(rows[y]):
            if ch == ".":
                ax.plot([x + 0.85], [y + 0.15], marker="s", markersize=1.2, color=CGA["dark_grey"])
                continue
            fill, edge = LOOK.get(ch, ("light_cyan", "cyan"))
            ax.add_patch(plt.Rectangle((x, y), 1, 1, facecolor=CGA[fill], lw=0))
            ax.add_patch(plt.Rectangle((x, y), 1, 0.13, facecolor=CGA[edge], lw=0))
            ax.add_patch(plt.Rectangle((x + 0.87, y), 0.13, 1, facecolor=CGA[edge], lw=0))
    ax.set_title(title, fontsize=12, color=INK, loc="left")


def blocks(rows, ch=None):
    """(x, y) of the blocks of a piece (or of the character ch)"""
    return [(x, y) for y, r in rows.items() for x, c in enumerate(r)
            if (c == ch if ch else c in "ITOZSLJ")]


def arrow(ax, x0, x1, y, text, col=RED):
    ax.annotate("", xy=(x1, y), xytext=(x0, y),
                arrowprops=dict(arrowstyle="-|>", color=col, lw=2.2, mutation_scale=18))
    ax.text((x0 + x1) / 2, y - 0.7, text, ha="center", va="bottom", fontsize=10, color=col,
            weight="bold", bbox=dict(facecolor="black", edgecolor="none", alpha=0.6, pad=1.5))


def draw_entry(f, out):
    fig, axs = plt.subplots(1, 3, figsize=(18, 5.0), dpi=100)
    fig.patch.set_facecolor(BG)
    e1, p1, e2 = f["entry1"], f["piece1"], f["entry2"]
    field(axs[0], e1, "1. piece 1, an O, enters on the right")
    b = blocks(e1)
    yc = sum(y for _, y in b) / len(b) + 0.5
    arrow(axs[0], min(x for x, _ in b) - 0.5, 23, yc, "it falls toward the wall")
    field(axs[1], p1, "2. moved, then 5 steps toward the wall")
    b = blocks(p1)
    yc = sum(y for _, y in b) / len(b) + 0.5
    arrow(axs[1], 38.6, max(x for x, _ in b) + 1.4, yc, "5 steps")
    field(axs[2], e2, "3. piece 1 dropped; piece 2, an O, enters on the left")
    b = [(x, y) for x, y in blocks(e2) if x < 19]
    yc = sum(y for _, y in b) / len(b) + 0.5
    arrow(axs[2], max(x for x, _ in b) + 1.5, 17, yc, "toward the wall")
    fig.suptitle("Pieces enter at the left or the right edge, at a random row, and fall sideways to the "
                 "wall in the middle (from the simulation; the "
                 "field as the HDMI screen shows it)", fontsize=13, color=INK, x=0.01,
                 ha="left")
    fig.subplots_adjust(left=0.01, right=0.99, top=0.88, bottom=0.02, wspace=0.05)
    fig.savefig(out, facecolor=BG)
    plt.close(fig)
    print(f"draw-sim.py: {out}")


def draw_clear(f, out):
    fig, axs = plt.subplots(1, 3, figsize=(18, 5.0), dpi=100)
    fig.patch.set_facecolor(BG)
    st, fl, cl = f["stacked"], f["flash"], f["cleared"]
    field(axs[0], st, "1. 14 pieces stacked; piece 15 (a Z) enters")
    field(axs[1], fl, "2. it lands: column 18 is full, it flashes")
    field(axs[2], cl, "3. column 18 goes, the rest moves to the wall; piece 16")
    ys = sorted(fl)
    for ax in axs[1:]:
        ax.add_patch(plt.Rectangle((17 if ax is axs[1] else 0, 1), 1, 22, facecolor="none",
                                   edgecolor=RED, lw=2.2, ls="--"))
    arrow(axs[2], 1.0, 17.5, ys[-1] + 0.1, "one column to the wall")
    fig.suptitle("A column clear: 1 point for the piece, 40 for the column, score 55 (from the simulation; "
                 "the field as the HDMI screen shows it)", fontsize=13, color=INK, x=0.01, ha="left")
    fig.subplots_adjust(left=0.01, right=0.99, top=0.88, bottom=0.02, wspace=0.05)
    fig.savefig(out, facecolor=BG)
    plt.close(fig)
    print(f"draw-sim.py: {out}")


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: draw-sim.py <the bench's log> <out dir>")
    f = read_log(sys.argv[1])
    need = ["entry1", "piece1", "entry2", "stacked", "flash", "cleared"]
    miss = [m for m in need if m not in f]
    if miss:
        sys.exit("draw-sim.py: no field at " + ", ".join(miss) + " in " + sys.argv[1])
    draw_entry(f, sys.argv[2] + "/lab8-entry.png")
    draw_clear(f, sys.argv[2] + "/lab8-clear.png")


if __name__ == "__main__":
    main()
