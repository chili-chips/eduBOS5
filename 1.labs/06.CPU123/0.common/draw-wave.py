#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Draw a timing diagram from a CPU123 bench's trace (TRACE=1: wave.csv, one
# row a clock, the values the bench saw at that clock edge), for a lab's
# 0.doc. A clock row on top, then one row a column: a 1-bit column as a
# line, any other as boxes with the value in them, a new box where the
# value changes. Black on white: no meaning in colour.
#
#   draw-wave.py CSV PNG [--title T] [--clocks FIRST:LAST] [--hex A,B]
#                [--dec C] [--states COL=NAME0,NAME1,...] [--only A,B,...]
#                [--rom COL=ROM.sv|prog_pkg.sv ...] [--asm COL=HEX:TEXT;...]
#
# --clocks  the clocks to draw (the CSV's "clock" column), default all
# --hex     these columns in hex; --dec in decimal (others: 1-bit lines)
# --states  a column shown by name: its value 0 is NAME0, 1 NAME1, ...
# --only    these columns only, in this order (default: all, CSV order)
# --rom     a column of instructions, shown as the assembly that the lab's
#           ROM.sv (make-rom.sh) or prog_pkg.sv (make-mem.sh) gives each
#           one in its comment; the reset's NOP, 0x00000033, shows as
#           "nop". Once for each such column
# --asm     the same, from a list: for a ROM written by hand
# Python 3 with matplotlib.

import argparse
import csv
import re

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("csv")
    ap.add_argument("png")
    ap.add_argument("--title", default="")
    ap.add_argument("--clocks", default="")
    ap.add_argument("--hex", default="")
    ap.add_argument("--dec", default="")
    ap.add_argument("--states", action="append", default=[])
    ap.add_argument("--only", default="")
    ap.add_argument("--rom", action="append", default=[])
    ap.add_argument("--asm", default="")
    a = ap.parse_args()

    with open(a.csv) as f:
        rows = list(csv.DictReader(f))
    if a.clocks:
        lo, hi = (int(x) for x in a.clocks.split(":"))
        rows = [r for r in rows if lo <= int(r["clock"]) <= hi]
    if not rows:
        raise SystemExit("draw-wave.py: no clocks to draw")
    hexc = set(filter(None, a.hex.split(",")))
    decc = set(filter(None, a.dec.split(",")))
    states = {}
    for s in a.states:
        col, names = s.split("=", 1)
        states[col] = names.split(",")
    asm, romcols = {}, set()
    for r in a.rom:
        romcol, romfile = r.split("=", 1)
        romcols.add(romcol)
        with open(romfile) as f:
            for m in re.finditer(r"32'h([0-9a-f]{8})[;,]?\s*//\s*(?:0x[0-9a-f]+:\s*)?(.*)",
                                 f.read()):
                asm[int(m.group(1), 16)] = m.group(2).strip()
    if a.asm:
        romcol, pairs = a.asm.split("=", 1)
        romcols.add(romcol)
        for pair in pairs.split(";"):
            h, t = pair.split(":", 1)
            asm[int(h, 16)] = t.strip()
    if romcols:
        asm.setdefault(0x33, "nop")
    cols = [c for c in rows[0] if c != "clock"]
    if a.only:
        cols = a.only.split(",")

    def unknown(v):  # x or z in a 4-state simulator's value
        return re.search(r"[xzXZ]", v) is not None

    def label(c, v):
        if unknown(v):
            return v
        if c in romcols and int(v, 16) in asm:
            return asm[int(v, 16)]
        if c in states:
            i = int(v)
            return states[c][i] if i < len(states[c]) else v
        if c in hexc:
            return "%x" % int(v, 16)
        if c in decc:
            return str(int(v, 16)) if c in hexc else str(int(v))
        return v

    n = len(rows)
    h = len(cols) + 1
    fig, ax = plt.subplots(figsize=(2.0 + 0.9 * n, 0.55 * h + 0.9), dpi=110)
    ax.set_xlim(-0.2, n + 0.1)
    ax.set_ylim(-0.6, h)
    ax.axis("off")
    x0 = 0.0

    def ytop(k):  # row k from the top, 0 = clock
        return h - 1 - k

    # the clock: a rising edge at each sample, dashed guides down
    y = ytop(0)
    xs, ys = [], []
    for i in range(n):
        xs += [x0 + i, x0 + i, x0 + i + 0.5, x0 + i + 0.5]
        ys += [y + 0.1, y + 0.75, y + 0.75, y + 0.1]
        ax.plot([x0 + i, x0 + i], [-0.4, y + 0.1], color="#bbbbbb", lw=0.6, ls=":")
        ax.text(x0 + i + 0.5, y + 0.9, rows[i]["clock"], ha="center", va="bottom", fontsize=7,
                color="#555555")
    xs.append(x0 + n)
    ys.append(y + 0.1)
    ax.plot(xs, ys, color="black", lw=1.2)
    ax.text(x0 - 0.3, y + 0.4, "clk", ha="right", va="center", fontsize=10, family="monospace")

    for k, c in enumerate(cols, start=1):
        y = ytop(k)
        ax.text(x0 - 0.3, y + 0.4, c, ha="right", va="center", fontsize=10, family="monospace")
        vals = [r[c] for r in rows]
        bit = c not in hexc and c not in decc and c not in states \
            and all(v in ("0", "1") for v in vals)
        if bit:
            xs, ys = [], []
            for i, v in enumerate(vals):
                lvl = y + (0.75 if v == "1" else 0.1)
                xs += [x0 + i, x0 + i + 1]
                ys += [lvl, lvl]
            ax.plot(xs, ys, color="black", lw=1.4)
            continue
        i = 0
        while i < n:
            j = i
            while j + 1 < n and vals[j + 1] == vals[i]:
                j += 1
            xa, xb = x0 + i, x0 + j + 1
            d = 0.12
            ax.fill([xa, xa + d, xb - d, xb, xb - d, xa + d],
                    [y + 0.42, y + 0.75, y + 0.75, y + 0.42, y + 0.1, y + 0.1],
                    facecolor="#f8d7d7" if unknown(vals[i]) else "#f2f2f2",
                    edgecolor="black", lw=1.0)
            txt = label(c, vals[i])
            room = (xb - xa) * 12
            if len(txt) > room:
                txt = txt[:max(1, int(room) - 1)] + "…" if room >= 2 else ""
            ax.text((xa + xb) / 2, y + 0.42, txt, ha="center", va="center", fontsize=8,
                    family="monospace")
            i = j + 1

    if a.title:
        ax.set_title(a.title, fontsize=12, loc="left")
    fig.tight_layout()
    fig.savefig(a.png, facecolor="white")
    print("draw-wave.py: %s, %d clocks" % (a.png, n))


if __name__ == "__main__":
    main()
