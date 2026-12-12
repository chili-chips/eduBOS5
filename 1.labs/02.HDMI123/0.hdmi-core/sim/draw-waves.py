#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The HDMI labs' wave pictures, from the bench's FST (WAVES=1 PICS=1 bash
# <lab>/2.sim/run-sim.sh writes it and calls this), as the back end did it:
#   lab 0  waves-line-end.png   the end of a line: x, blank, H sync, the
#                               symbols on channel 0, clock by clock
#   lab 1  waves-frame-end.png  the end of a frame, line by line: y, blank,
#                               V sync, frame_done
#          waves-serial.png     two pixels at the pins: the TMDS clock pair,
#                               data pair 0, its 10 bits per pixel clock
#   lab 2  waves-frame-step.png the end of a frame: frame_done, then the
#                               ball's step, in the blanking
#
# usage:  python3 draw-waves.py <lab> <tb_hdmi.fst> <out dir>
# Needs fst2vcd (OSS CAD Suite) on PATH, and matplotlib.

import os
import subprocess
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

BG = "#FFFEF2"
INK = "#222222"
GRID = "#D8D2B8"
ORANGE, ORANGE_BG = "#E07000", "#FFF1E0"
BLUE, BLUE_BG = "#1F6FD1", "#E6F0FB"
GREEN, GREEN_BG = "#5A8F3C", "#F2F8EE"
PURPLE, PURPLE_BG = "#9673A6", "#F1E8F6"
RED = "#C05000"
MONO = "DejaVu Sans Mono"

# the signals each lab's pictures need: (scope suffix, name)
DUT = "tb_hdmi.dut"
HDMI = "tb_hdmi.dut.u_hdmi"
WANT = {
    0: [(DUT, "clk_pix"), (DUT, "x"), (DUT, "y"), (HDMI, "blank"), (HDMI, "hsync"),
        (HDMI, "tmds")],
    1: [(DUT, "clk_pix"), (DUT, "x"), (DUT, "y"), (DUT, "frame_done"), (HDMI, "blank"),
        (HDMI, "hsync"), (HDMI, "vsync"), (HDMI, "tmds"), (HDMI, "clk_ser"),
        ("tb_hdmi", "hdmi_clk_p"), ("tb_hdmi", "hdmi_dat_p")],
    2: [(DUT, "clk_pix"), (DUT, "x"), (DUT, "y"), (DUT, "frame_done"), (DUT, "ball_y"),
        (DUT, "falling"), (DUT, "led_n"), (HDMI, "blank"), (HDMI, "vsync")],
}
CTL = {0b1101010100: 0, 0b0010101011: 1, 0b0101010100: 2, 0b1010101011: 3}
UNIT = {"s": 1e9, "ms": 1e6, "us": 1e3, "ns": 1.0, "ps": 1e-3, "fs": 1e-6}  # in ns


def read_fst(fst, want):
    """{name: [(tick, value or None)]}, one tick in ns"""
    p = subprocess.Popen(["fst2vcd", fst], stdout=subprocess.PIPE, text=True, errors="replace")
    scope, codes, sig, t, defs, tick, want_ts = [], {}, {}, 0, True, 1.0, False
    for line in p.stdout:
        if defs:
            w = line.split()
            if line.startswith("$timescale"):
                w = w[1:]  # "$timescale 1ps $end" or the number on the next line
                want_ts = True
            if want_ts and w and w[0] != "$end":
                num = int("".join(c for c in w[0] if c.isdigit()))
                unit = w[0].lstrip("0123456789") or w[1]
                tick = num * UNIT[unit]
                want_ts = False
            elif line.startswith("$scope"):
                scope.append(w[2])
            elif line.startswith("$upscope"):
                scope.pop()
            elif line.startswith("$var"):
                name = w[4].split("[")[0]
                path = ".".join(scope)
                for suf, n in want:
                    if n == name and (path == suf or path.endswith("." + suf)):
                        codes.setdefault(w[3], []).append(name)
            elif line.startswith("$enddefinitions"):
                defs = False
            continue
        c = line[0]
        if c == "#":
            t = int(line[1:])
            continue
        if c in "bB":
            v, code = line[1:].split()
        elif c in "01xXzZ":
            v, code = c, line[1:].strip()
        else:
            continue
        names = codes.get(code)
        if names:
            val = None if any(ch in v for ch in "xXzZ") else int(v, 2)
            for name in names:
                sig.setdefault(name, []).append((t, val))
    p.wait()
    missing = [n for _, n in want if n not in sig]
    if missing:
        sys.exit(f"draw-waves.py: not in {fst}: {', '.join(missing)}")
    return sig, tick


class Waves:
    def __init__(self, fst, want):
        self.sig, self.tick = read_fst(fst, want)
        self.pos = [t for t, v in self.sig["clk_pix"] if v == 1]
        self.period = min(b - a for a, b in zip(self.pos[50:60], self.pos[51:61]))

    def at(self, name, t):
        v = None
        for tt, vv in self.sig[name]:
            if tt > t:
                break
            v = vv
        return v

    def changes(self, name, t0, t1):
        seg = [(t0, self.at(name, t0))]
        for t, v in self.sig[name]:
            if t0 < t <= t1 and v != seg[-1][1]:
                seg.append((t, v))
        return seg

    def first(self, name, val, after=0):
        for t, v in self.sig[name]:
            if t > after and v == val:
                return t
        return None


def bus(ax, y, segs, x, t1, fmt, col, fill, size=9, min_w=0.0):
    xs = [x(t) for t, _ in segs] + [x(t1)]
    s = 0.25
    for i, (_, v) in enumerate(segs):
        a, b = xs[i], xs[i + 1]
        lo, hi = y, y + 0.62
        sa = min(s, (b - a) / 3) if i > 0 else 0
        sb = min(s, (b - a) / 3) if i + 1 < len(segs) else 0
        poly = [(a, lo + 0.31), (a + sa, hi), (b - sb, hi), (b, lo + 0.31), (b - sb, lo),
                (a + sa, lo)]
        ax.add_patch(plt.Polygon(poly, closed=True, fc=fill, ec=col, lw=1.1))
        if b - a >= min_w:
            ax.text((a + b) / 2, y + 0.31, fmt(v), ha="center", va="center", fontsize=size,
                    family=MONO, color=INK, clip_on=True)


def bit(ax, y, segs, x, t1, col, lw=1.6):
    px, py = [], []
    xs = [x(t) for t, _ in segs] + [x(t1)]
    for i, (_, v) in enumerate(segs):
        lv = y + (0.62 if v == 1 else 0.0)
        px += [xs[i], xs[i + 1]]
        py += [lv, lv]
    ax.plot(px, py, color=col, lw=lw, solid_joinstyle="miter")


def frame(ax, x0, x1, rows):
    ax.set_facecolor(BG)
    ax.set_xlim(x0, x1)
    ax.set_ylim(-0.5, len(rows) + 0.1)
    ax.set_yticks([len(rows) - 1 - i + 0.31 for i in range(len(rows))], rows)
    ax.tick_params(axis="y", length=0, labelsize=11)
    ax.tick_params(axis="x", labelsize=9, colors="#555555")
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    ax.spines["bottom"].set_color("#888888")


def brace(ax, a, b, y, text, col):
    ax.annotate("", xy=(a, y), xytext=(b, y),
                arrowprops={"arrowstyle": "<->", "color": col, "lw": 1.3,
                            "shrinkA": 0, "shrinkB": 0})
    ax.text((a + b) / 2, y + 0.08, text, ha="center", va="bottom", fontsize=10, color=col,
            fontweight="bold")


def kind(v):
    if v is None:
        return "x"
    k = CTL.get(v & 0x3FF)
    return "pixels" if k is None else f"C{k}"


def line_end(w, dst, mode_h):
    """lab 0: the end of a line, clock by clock"""
    ha, fp, sync, bp = mode_h
    ht = ha + fp + sync + bp
    # the first x = ha - 10 in the dump, past its first line
    tx = [t for t, v in w.sig["x"] if v == ha - 10]
    tref = w.pos[[i for i, p in enumerate(w.pos) if p > tx[0]][0]]  # x = ha - 10 from here
    n0, n1 = -1, ht - ha + 22
    x = lambda t: (t - tref) / w.period  # noqa: E731
    t0, t1 = tref + n0 * w.period, tref + n1 * w.period
    w.sig["ch0"] = [(t, None if v is None else v & 0x3FF) for t, v in w.sig["tmds"]]
    rows = ["x (counter)", "blank", "hsync", "TMDS ch 0"]
    fig, ax = plt.subplots(figsize=(16, 4.6), facecolor=BG)
    frame(ax, n0, n1, rows)
    segs = w.changes("x", t0, t1)
    xs = segs

    def xfmt(v):
        return "" if v is None else str(v)
    # x: label every 10th clock only
    bus(ax, 3, xs, x, t1, lambda v: "", BLUE, BLUE_BG)
    for t, v in xs:
        if v is not None and (v % 10 == 0 or v in (ha, ha + fp, ha + fp + sync, 0)):
            ax.text(x(t) + 0.5, 3.31, xfmt(v), ha="center", va="center", fontsize=8,
                    family=MONO, rotation=90, color=INK)
    bit(ax, 2, w.changes("blank", t0, t1), x, t1, PURPLE)
    bit(ax, 1, w.changes("hsync", t0, t1), x, t1, RED)
    bus(ax, 0, [(t, kind(v)) for t, v in w.changes("ch0", t0, t1)], x, t1, str, GREEN,
        GREEN_BG, 10, min_w=3)
    # the parts of the line, in clocks of x
    c = lambda xv: (xv - (ha - 10))  # noqa: E731
    yb = 4.05
    brace(ax, c(ha - 10), c(ha), yb, "visible", BLUE)
    brace(ax, c(ha), c(ha + fp), yb, f"front {fp}", ORANGE)
    brace(ax, c(ha + fp), c(ha + fp + sync), yb, f"H sync {sync}", RED)
    brace(ax, c(ha + fp + sync), c(ht), yb, f"back porch {bp}", ORANGE)
    brace(ax, c(ht), n1, yb, "next line", BLUE)
    ax.set_ylim(-0.5, 4.6)
    ax.set_xlabel(f"pixel clocks from x = {ha - 10}; blank and hsync come a clock after x, "
                  "the TMDS symbols a clock after them", fontsize=11)
    fig.suptitle(f"The end of a line, from the bench: {ha} visible pixels, then {fp + sync + bp}"
                 " of blanking with the H sync in it", fontsize=14, x=0.01, ha="left")
    fig.tight_layout(rect=(0, 0, 1, 0.94))
    fig.savefig(os.path.join(dst, "waves-line-end.png"), dpi=100, facecolor=BG)
    plt.close(fig)


def frame_end(w, dst):
    """lab 1: the end of a frame, in lines"""
    tfd = w.first("frame_done", 1)
    tref = tfd
    # the line period: two H sync starts
    starts = [t for (t, v), (_, pv) in zip(w.sig["hsync"][1:], w.sig["hsync"])
              if v != pv and v == w.sig["hsync"][1][1]]
    lp = min(b - a for a, b in zip(starts, starts[1:]))
    ht = round(lp / w.period)
    y_end = w.first("vsync", w.at("vsync", tfd), after=w.first("vsync", 1 - w.at("vsync", tfd),
                                                                after=tfd))
    # from where the dump starts again: line 719, the last visible one
    a, b = (w.first("y", 719) - tref) / lp, (y_end - tref) / lp + 2
    x = lambda t: (t - tref) / lp  # noqa: E731
    t0, t1 = tref + a * lp, tref + b * lp
    rows = ["y (line)", "blank", "hsync", "vsync", "frame_done"]
    fig, ax = plt.subplots(figsize=(16, 4.8), facecolor=BG)
    frame(ax, a, b, rows)
    bus(ax, 4, w.changes("y", t0, t1), x, t1, lambda v: "" if v is None else str(v), BLUE,
        BLUE_BG, 9, min_w=0.6)
    bit(ax, 3, w.changes("blank", t0, t1), x, t1, PURPLE, 0.8)
    bit(ax, 2, w.changes("hsync", t0, t1), x, t1, RED, 0.8)
    bit(ax, 1, w.changes("vsync", t0, t1), x, t1, RED)
    bit(ax, 0, w.changes("frame_done", t0, t1), x, t1, GREEN)
    ax.annotate("frame_done: one clock,\nx = 0 of line 720", xy=(x(tfd), 0.62),
                xytext=(x(tfd) + 1.5, 0.75), fontsize=10, color=GREEN,
                arrowprops={"arrowstyle": "->", "color": GREEN}, va="center")
    ax.set_xlabel(f"lines from frame_done (one line: {ht} pixel clocks)", fontsize=11)
    fig.suptitle("The end of a frame, from the bench: the last visible line, then the "
                 "blanking lines with the V sync", fontsize=14, x=0.01, ha="left")
    fig.tight_layout(rect=(0, 0, 1, 0.94))
    fig.savefig(os.path.join(dst, "waves-frame-end.png"), dpi=100, facecolor=BG)
    plt.close(fig)


def serial(w, dst):
    """lab 1: two pixels at the pins, bit by bit"""
    # two pixels in the middle of the last visible line (white: 0xFF)
    t_mid = w.first("x", 640, after=w.first("y", 719))
    edges = [t for t, v in w.sig["hdmi_clk_p"] if v == 1 and t > t_mid]
    e0, e1, e2 = edges[0], edges[1], edges[2]
    per = (edges[10] - e0) / 10  # the mean of 10 periods: the FST has 1 ps steps
    x = lambda t: (t - e0) / per * 10  # noqa: E731  # in bit times
    t0, t1 = e0 - per * 0.15, e2 + per * 0.15
    rows = ["clk_pix", "clk_ser (5x)", "TMDS clock pair", "data pair 0", "the bits"]
    fig, ax = plt.subplots(figsize=(16, 4.8), facecolor=BG)
    frame(ax, x(t0), x(t1), rows)
    bit(ax, 4, w.changes("clk_pix", t0, t1), x, t1, "#4CAF50", 1.2)
    bit(ax, 3, w.changes("clk_ser", t0, t1), x, t1, "#4CAF50", 1.2)
    bit(ax, 2, w.changes("hdmi_clk_p", t0, t1), x, t1, PURPLE)
    w.sig["dat0"] = [(t, None if v is None else v & 1) for t, v in w.sig["hdmi_dat_p"]]
    bit(ax, 1, w.changes("dat0", t0, t1), x, t1, BLUE)
    words = []
    for e in (e0, e1):
        word = 0
        for k in range(10):
            ts = e + per * (k + 0.5) / 10
            b = w.at("dat0", ts)
            word |= (b or 0) << k
            ax.text(x(ts), 0.31, f"b{k}\n{b}", ha="center", va="center", fontsize=9,
                    family=MONO, color=INK)
            ax.axvline(x(e + per * k / 10), color=GRID, lw=0.6, zorder=0)
        words.append(word)
        ax.axvline(x(e), color=RED, lw=1.4, ls="--", zorder=1)
    for i, word in enumerate(words):
        k = CTL.get(word)
        ax.text(5 + 10 * i, -0.38, f"symbol {i + 1}: {word:010b} (b9..b0)" +
                (f", control {k}" if k is not None else ""), ha="center", va="center",
                fontsize=10, family=MONO, color=BLUE)
    ax.set_ylim(-0.6, 5.1)
    ax.set_xlabel("bit times (one tenth of a pixel clock); red: a symbol starts at each "
                  "rising edge of the TMDS clock", fontsize=11)
    mhz = 1000.0 / (per * w.tick)  # the PLL model in 1 ps steps: 74.24, not 74.25
    mhz = 74.25 if abs(mhz - 74.25) < 0.05 else mhz  # mode 0, CEA: 74.25 MHz
    fig.suptitle(f"Two pixels at the pins: 10 bits per pixel clock ({mhz:.2f} MHz), bit 0 "
                 f"first, {mhz * 10:.1f} Mbit/s on each data pair", fontsize=14, x=0.01,
                 ha="left")
    fig.tight_layout(rect=(0, 0, 1, 0.94))
    fig.savefig(os.path.join(dst, "waves-serial.png"), dpi=100, facecolor=BG)
    plt.close(fig)
    return words


def frame_step(w, dst):
    """lab 2: frame_done, then the ball's step, in the blanking"""
    tfd = w.first("frame_done", 1)
    starts = [t for (t, v), (_, pv) in zip(w.sig["y"][1:], w.sig["y"]) if v != pv]
    lp = min(b - a for a, b in zip(starts, starts[1:]))
    tv = w.first("vsync", 1 - w.at("vsync", tfd), after=tfd)
    tve = w.first("vsync", w.at("vsync", tfd), after=tv)
    a, b = (w.first("y", 719) - tfd) / lp, (tve - tfd) / lp + 1.5
    x = lambda t: (t - tfd) / lp  # noqa: E731
    t0, t1 = tfd + a * lp, tfd + b * lp
    w.sig["led0"] = [(t, None if v is None else 1 - (v & 1)) for t, v in w.sig["led_n"]]
    rows = ["y (line)", "blank", "frame_done", "ball_y", "falling", "LED0 lit", "vsync"]
    fig, ax = plt.subplots(figsize=(16, 5.2), facecolor=BG)
    frame(ax, a, b, rows)
    bus(ax, 6, w.changes("y", t0, t1), x, t1, lambda v: "" if v is None else str(v), BLUE,
        BLUE_BG, 9, min_w=0.6)
    bit(ax, 5, w.changes("blank", t0, t1), x, t1, PURPLE, 0.8)
    bit(ax, 4, w.changes("frame_done", t0, t1), x, t1, GREEN)
    bus(ax, 3, w.changes("ball_y", t0, t1), x, t1, lambda v: "" if v is None else str(v),
        ORANGE, ORANGE_BG, 10, min_w=0.5)
    one = lambda v: "x" if v is None else str(v)  # noqa: E731
    bus(ax, 2, w.changes("falling", t0, t1), x, t1, one, ORANGE, ORANGE_BG, 10, min_w=0.5)
    bus(ax, 1, w.changes("led0", t0, t1), x, t1, one, ORANGE, ORANGE_BG, 10, min_w=0.5)
    bit(ax, 0, w.changes("vsync", t0, t1), x, t1, RED)
    ax.axvline(0, color=GREEN, lw=1.4, ls="--", zorder=1)
    ax.text(0.1, 6.95, "frame_done: the game takes its step here", fontsize=10, color=GREEN,
            va="center")
    ax.set_ylim(-0.5, 7.2)
    ax.set_xlabel("lines from frame_done (x = 0 of line 720, the first line below the screen)",
                  fontsize=11)
    fig.suptitle("Once a frame: the ball moves at frame_done, while the screen is blank",
                 fontsize=14, x=0.01, ha="left")
    fig.tight_layout(rect=(0, 0, 1, 0.94))
    fig.savefig(os.path.join(dst, "waves-frame-step.png"), dpi=100, facecolor=BG)
    plt.close(fig)


def main():
    if len(sys.argv) != 4:
        sys.exit("usage: draw-waves.py <lab> <tb_hdmi.fst> <out dir>")
    lab, fst, dst = int(sys.argv[1]), sys.argv[2], sys.argv[3]
    if lab not in WANT:
        return  # no wave pictures for this lab
    os.makedirs(dst, exist_ok=True)
    w = Waves(fst, WANT[lab])
    if lab == 0:
        line_end(w, dst, (1280, 8, 32, 40))  # MODE_1280X720_RB2, the lab's mode
        print(f"draw-waves.py: waves-line-end.png in {dst}")
    elif lab == 1:
        frame_end(w, dst)
        words = serial(w, dst)
        print(f"draw-waves.py: waves-frame-end.png, waves-serial.png in {dst} "
              f"(symbols {words[0]:010b}, {words[1]:010b})")
    else:
        frame_step(w, dst)
        print(f"draw-waves.py: waves-frame-step.png in {dst}")


if __name__ == "__main__":
    main()
