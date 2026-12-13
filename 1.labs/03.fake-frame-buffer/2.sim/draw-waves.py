#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 3's wave pictures, from the bench's own waves (run-sim.sh WAVES=1
# writes output/tb_ffb.fst; PICS=1 runs this):
#
#   draw-waves.py <tb_ffb.fst> <doc dir>
#
#   ffb-latency.png   the end of a line and the start of the next, a clock
#                     a column: the counters 2 pixels ahead of x, the map's
#                     answer (id), the character set's answer (rgb), pix
#   ffb-fsm-waves.png line_fsm at work: the first blanking (paint, clear,
#                     draw), then a step of the line in the next one (erase,
#                     draw), up close
#
# Needs fst2vcd (OSS CAD Suite) on PATH, Python 3 with matplotlib.

import os
import re
import subprocess
import sys

BG = "#FFFEF2"
INK = "#222222"
GRID = "#D8D2B8"
ORANGE = "#E07000"
BLUE = "#1F6FD1"
GREEN = "#2D7A2D"
PURPLE = "#9673A6"
GREY = "#777777"
RED = "#C00000"
MONO = "DejaVu Sans Mono"
STATES = {0: "S_PAINT", 1: "S_CLEAR", 2: "S_DRAW", 3: "S_WAIT", 4: "S_ERASE"}
BLANK = 21 * 1360  # clocks in a V blanking, 1280 x 720 RB2
STATE_FILL = {0: "#FFD8A8", 1: "#DAE8FC", 2: "#D5E8D4", 3: "#EEEEEE", 4: "#F8CECC"}


# ---------------------------------------------------------------------- VCD
class Vcd:
    """the value changes of some signals, from fst2vcd: {path: [(time, int)]}"""

    def __init__(self, fst, want):
        p = subprocess.Popen(["fst2vcd", fst], stdout=subprocess.PIPE, text=True, errors="replace")
        scope, ids, self.ch = [], {}, {}
        t = 0
        header = True
        for line in p.stdout:
            w = line.split()
            if not w:
                continue
            if header:
                if w[0] == "$scope":
                    scope.append(w[2])
                elif w[0] == "$upscope":
                    scope.pop()
                elif w[0] == "$var":
                    path = ".".join(scope + [re.sub(r"\[\d+:\d+\]$", "", w[4])])
                    if path in want:
                        ids.setdefault(w[3], []).append(path)
                        self.ch[path] = []
                elif w[0] == "$enddefinitions":
                    header = False
                continue
            c = w[0][0]
            if c == "#":
                t = int(w[0][1:])
            elif c in "bB":
                if w[1] in ids:
                    v = w[0][1:]
                    n = int(v, 2) if set(v) <= set("01") else None
                    for path in ids[w[1]]:
                        self.ch[path].append((t, n))
            elif c in "01xzXZ" and w[0][1:] in ids:
                n = int(c) if c in "01" else None
                for path in ids[w[0][1:]]:
                    self.ch[path].append((t, n))
        p.wait()
        missing = [x for x in want if x not in self.ch]
        if missing:
            sys.exit("draw-waves.py: not in %s: %s" % (fst, ", ".join(missing)))

    def at(self, path, times):
        """the value of path at each time (sorted), after the changes at it"""
        out, ch, i, v = [], self.ch[path], 0, None
        for t in times:
            while i < len(ch) and ch[i][0] <= t:
                v = ch[i][1]
                i += 1
            out.append(v)
        return out


# -------------------------------------------------------------------- lanes
def lanes(ax, plt, ks, rows, label_x, colour_of=None, tick=None, xlab=None):
    """rows of per-clock values on ax: (name, values, kind, colour); kind:
    bit, dec, hex, state, rgb (a box in its own colour)"""
    x0, x1 = ks[0] - 0.5, ks[-1] + 0.5
    ax.set_facecolor(BG)
    ax.set_xlim(label_x, x1 + 0.3)
    ax.set_ylim(-0.8, len(rows) + 0.1)
    ax.axis("off")
    if len(ks) < 80:
        for k in ks:
            ax.plot([k - 0.5, k - 0.5], [-0.25, len(rows) - 0.15], color=GRID, lw=0.6, zorder=0)
    y_of = {}
    for i, (name, vals, kind, col) in enumerate(rows):
        y = (len(rows) - 1 - i) * 1.0
        y_of[name] = y
        ax.text(x0 - (x1 - x0) * 0.006, y + 0.3, name, ha="right", va="center", fontsize=12, family=MONO,
                color=col, weight="bold")
        if kind == "bit":
            px, py = [], []
            for k, v in zip(ks, vals):
                px += [k - 0.5, k + 0.5]
                py += [y + 0.6 * (v or 0)] * 2
            ax.plot(px, py, color=col, lw=2.0 if len(ks) < 200 else 1.2)
            ax.fill_between(px, y, py, color=col, alpha=0.12, lw=0)
            continue
        j = 0
        while j < len(vals):
            e = j
            while e + 1 < len(vals) and vals[e + 1] == vals[j]:
                e += 1
            a, b = ks[j] - 0.5, ks[e] + 0.5
            v = vals[j]
            sl = min(0.12, (b - a) * 0.2) if len(ks) < 200 else 0
            fc = "white"
            if kind == "state" and v is not None:
                fc = STATE_FILL.get(v, "white")
            if kind == "rgb" and v is not None:
                fc = "#%02X%02X%02X" % rgb888(v)
            ax.add_patch(plt.Polygon([(a + sl, y), (b - sl, y), (b, y + 0.3), (b - sl, y + 0.6), (a + sl, y + 0.6),
                                      (a, y + 0.3)], closed=True, facecolor=fc, edgecolor=col, lw=1.3))
            if v is None:
                t = "x"
            elif kind == "state":
                t = STATES.get(v, str(v))
            elif kind == "hex" or kind == "rgb":
                t = "%03X" % v if kind == "rgb" else "%X" % v
            else:
                t = str(v)
            span = (b - a) / (x1 - x0) * 1500  # about the pixels it has
            fs = 9.5 if span >= len(t) * 7.5 + 4 else 7 if span >= len(t) * 5.6 + 3 else 0
            if fs:
                tc = INK
                if kind == "rgb" and v is not None and sum(rgb888(v)) < 300:
                    tc = "white"
                ax.text((a + b) / 2, y + 0.3, t, ha="center", va="center", fontsize=fs, family=MONO, color=tc)
            j = e + 1
    if tick:
        for k in ks:
            if k % tick == 0:
                ax.text(k, -0.5, str(k), ha="center", va="center", fontsize=9, color="#666666")
        if xlab:
            ax.text(x0 - (x1 - x0) * 0.006, -0.5, xlab, ha="right", va="center", fontsize=9, color="#666666")
    return y_of


def rgb888(v):
    """RGB444 (or a 24-bit pix) to 8 bits a colour"""
    if v < 0x1000:
        return tuple(((v >> s) & 0xF) * 17 for s in (8, 4, 0))
    return ((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF)


def mark(ax, k, y, text, col, dx, dy, ha="left"):
    ax.annotate(text, xy=(k, y + 0.3), xytext=(k + dx, y + dy), fontsize=10.5, color=col, weight="bold", ha=ha,
                arrowprops=dict(arrowstyle="->", color=col, lw=1.4))


# ------------------------------------------------------------------ latency
def latency(v, posedges, doc, plt):
    """the last pixels of line 1, the first of line 2, of the first checked frame"""
    T = "tb_ffb."
    xs = v.at(T + "x", posedges)
    ys = v.at(T + "y", posedges)
    # cycle k: the clock whose x, y the bench shows; values after its edge
    ck = v.at(T + "checking", posedges)
    c0 = next(i for i in range(len(posedges)) if ck[i] == 1)  # the first checked frame
    start = next(i for i in range(c0, len(posedges)) if ys[i] == 1 and xs[i] == 1352)
    sel = list(range(start, start + 8 + 42))
    tm = [posedges[i] for i in sel]
    ks = list(range(len(sel)))
    get = lambda n: v.at(T + n, tm)
    rows = [("x", get("x"), "dec", GREY), ("y", get("y"), "dec", GREY),
            ("px", get("dut.px"), "dec", ORANGE), ("col", get("dut.col"), "dec", ORANGE),
            ("py", get("dut.py"), "dec", ORANGE),
            ("id", get("dut.id"), "dec", GREEN), ("px_q", get("dut.px_q"), "dec", GREEN),
            ("rgb", get("dut.rgb"), "rgb", PURPLE), ("pix", get("pix"), "rgb", RED)]
    h = 2.6 + 0.62 * len(rows)
    fig, ax = plt.subplots(figsize=(16, h), dpi=100)
    fig.patch.set_facecolor(BG)
    y_of = lanes(ax, plt, ks, rows, -4.6)
    ax.set_ylim(-2.3, len(rows) + 0.1)
    xv = rows[0][1]
    # one pixel's path: the counters at x = 30 point at x = 32 (px 0, col 1)
    k0 = next(k for k in ks if xv[k] == 30)
    def box(k, name, n, dx=0.6):  # a red box on clock k of a row, and its step number n
        ax.add_patch(plt.Rectangle((k - 0.5, y_of[name] - 0.12), 1, 0.84, facecolor="none", edgecolor=RED, lw=2.2))
        if n:
            ax.text(k + dx, y_of[name] + 0.3, n, ha="left", va="center", fontsize=11, color=RED, weight="bold",
                    bbox=dict(boxstyle="round,pad=0.15", facecolor="white", edgecolor=RED))

    box(k0, "col", "0")
    box(k0, "px", "")
    box(k0 + 1, "id", "1")
    box(k0 + 2, "rgb", "2", 1.7)
    box(k0 + 2, "pix", "")
    box(k0 + 2, "x", "")
    ax.annotate("", xy=(k0 + 1, y_of["id"] + 0.72), xytext=(k0, y_of["col"] - 0.12),
                arrowprops=dict(arrowstyle="->", color=RED, lw=1.6))
    ax.annotate("", xy=(k0 + 2, y_of["rgb"] + 0.72), xytext=(k0 + 1, y_of["id"] - 0.12),
                arrowprops=dict(arrowstyle="->", color=RED, lw=1.6))
    ax.text(ks[0] - 4.3, -1.25, "One pixel, x = 32 (red boxes).  0: when x is 30, the counters already point at "
            "x + 2 = 32: px 0 of col 1, the map address {row, col}.  "
            "1: the map answers, id = the character of tile 1.\n"
            "2: the character set answers with its colour (rgb), just as x is 32: pix, for this x, in the same clock.  "
            "At x 1357 the counters start the next line: col and py move at 1358, 2 pixels before x does.",
            fontsize=10.5, color=RED, va="center", ha="left", linespacing=1.6)
    fig.suptitle("RAM latency, hidden: the counters run 2 pixels ahead (from the bench, the first checked frame: "
                 "the end of line 1, the start of line 2, a clock a column)", fontsize=13.5, color=INK, x=0.01,
                 ha="left")
    fig.subplots_adjust(left=0.01, right=0.995, top=1 - 0.5 / h, bottom=0.01)
    png = os.path.join(doc, "ffb-latency.png")
    fig.savefig(png, facecolor=BG)
    plt.close(fig)
    print("draw-waves.py: %s" % png)


# ---------------------------------------------------------------------- FSM
def fsm_waves(v, posedges, doc, plt):
    T = "tb_ffb."
    vb = v.at(T + "vblank", posedges)
    rises = [i for i in range(len(posedges)) if vb[i] == 1 and (i == 0 or vb[i - 1] == 0)]
    r0 = rises[0]  # the first blanking: its first clock
    gap = next((i for i in range(r0 + 1, len(posedges)) if posedges[i] - posedges[i - 1] > 2 * (posedges[1] -
                posedges[0])), len(posedges))
    f0 = min(r0 + BLANK, gap)  # its end, or the end of its dump window
    r1 = next(i for i in rises if i > f0)  # the next blanking

    fig, (a1, a2, a3) = plt.subplots(3, 1, figsize=(16, 13.2), dpi=100,
                                     gridspec_kw=dict(height_ratios=[3.9, 8.0, 8.0]))
    fig.patch.set_facecolor(BG)
    get = lambda n, t: v.at(T + n, t)

    # 1. the first blanking, all of it: a column every 64 clocks
    step = 64
    tm = [posedges[i] for i in range(r0, f0)]
    st = get("u_fsm.state", tm)
    req = get("fsm_req", tm)
    ks = list(range(0, len(tm), step))
    rows = [("state", [st[k] for k in ks], "state", PURPLE),
            ("req", [max(r or 0 for r in req[k:k + step]) for k in ks], "bit", BLUE)]
    ks2 = list(range(len(ks)))
    y_of = lanes(a1, plt, ks2, rows, -0.075 * len(ks2))
    turns = [j for j in range(1, len(st)) if st[j] != st[j - 1]]
    names = ", ".join("%s from %d" % (STATES.get(st[j], "?"), j) for j in [0] + turns)
    for j in turns:
        a1.plot([j / step - 0.5] * 2, [y_of["req"] - 0.2, y_of["state"] + 0.8], color=PURPLE, lw=1, ls="--")
    a1.annotate("S_DRAW: 40 clocks", xy=(turns[1] / step, y_of["state"] + 0.6), xytext=(turns[1] / step + 12,
                y_of["state"] + 0.2), fontsize=10.5, color=PURPLE, weight="bold",
                arrowprops=dict(arrowstyle="->", color=PURPLE, lw=1.4))
    for c in range(0, len(tm), 4096):
        a1.text(c / step - 0.5, -0.5, str(c), ha="center", va="center", fontsize=9, color="#666666")
    a1.text(-0.5 - 0.006 * len(ks2), -0.5, "clock", ha="right", va="center", fontsize=9, color="#666666")
    a1.text(-0.5, len(rows) + 0.1, "1. The first blanking, %d clocks, vblank 1 all along: %s"
            % (len(tm), names), fontsize=11.5, color=INK, weight="bold", ha="left")
    # 2. the next blanking: a step of the line, every clock
    def zoom(ax, a, b, title):
        sel = list(range(a, b))
        tm = [posedges[i] for i in sel]
        ks = [i - r1 for i in sel]
        rows = [("vblank", get("vblank", tm), "bit", ORANGE), ("state", get("u_fsm.state", tm), "state", PURPLE),
                ("c_col", get("u_fsm.c_col", tm), "dec", PURPLE), ("line_row", get("line_row", tm), "dec", PURPLE),
                ("req", get("fsm_req", tm), "bit", BLUE), ("addr", get("fsm_addr", tm), "hex", BLUE),
                ("wdata", get("fsm_wdata", tm), "hex", BLUE)]
        y = lanes(ax, plt, ks, rows, ks[0] - max(0.075 * (ks[-1] - ks[0]), 1.5), tick=5 if len(ks) < 80 else 10,
                  xlab="clock")
        ax.text(ks[0], len(rows) + 0.05, title, fontsize=11.5, color=INK, weight="bold", ha="left")
        return y

    zoom(a2, r1 - 4, r1 + 92, "2. The next blanking: one step of the line (bench: STEP_FRAMES 1). vblank rises: "
         "S_ERASE writes 0 to row 0, 40 clocks; S_DRAW writes row 1, 40 clocks")
    zoom(a3, r1 + 37, r1 + 51, "3. Up close, the turn: the last erase writes (map 0x024 .. 0x027: row 0), then "
         "the first draw writes (0x040: row 1, col 0, character 2)")
    fig.suptitle("line_fsm at work (from the bench: tb_ffb, waves of its first two blankings)", fontsize=14,
                 color=INK, x=0.01, ha="left")
    fig.subplots_adjust(left=0.01, right=0.995, top=0.955, bottom=0.01, hspace=0.12)
    png = os.path.join(doc, "ffb-fsm-waves.png")
    fig.savefig(png, facecolor=BG)
    plt.close(fig)
    print("draw-waves.py: %s" % png)


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: draw-waves.py <tb_ffb.fst> <doc dir>")
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    T = "tb_ffb."
    want = [T + n for n in ("clk", "checking", "x", "y", "pix", "vblank", "line_row", "fsm_req", "fsm_addr",
                            "fsm_wdata",
                            "dut.px", "dut.col", "dut.py", "dut.id", "dut.px_q", "dut.rgb", "u_fsm.state",
                            "u_fsm.c_col")]
    v = Vcd(sys.argv[1], want)
    # the rising edges; a dump window that opens with clk at 1 opens on one
    ck = v.ch[T + "clk"]
    half = min(b[0] - a[0] for a, b in zip(ck, ck[1:]) if b[0] > a[0])
    posedges = [t for (t, c), (tp, p) in zip(ck[1:], ck) if c == 1 and (p == 0 or t - tp > 2 * half)]
    latency(v, posedges, sys.argv[2], plt)
    fsm_waves(v, posedges, sys.argv[2], plt)


if __name__ == "__main__":
    main()
