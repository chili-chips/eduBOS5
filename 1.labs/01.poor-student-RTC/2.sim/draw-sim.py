#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Draw lab 1's wave pictures from the bench's FST (WAVES=1 PICS=1 bash
# run-sim.sh writes it and calls this), clock by clock, as the RTC did it:
#   waves-carries.png  from reset: frac climbs by 28, nsec by 9, and by 10
#                      in the clock after frac's carry
#   waves-second.png   the load (all of set_* in one edge), nsec into sec,
#                      sec_lo into sec_hi
#   waves-latch.png    random reads: sec_lo and sec_hi keep the seconds of
#                      the last read of nsec, even when sec carries
#
# usage:  python3 draw-sim.py <tb_rtc.fst> <out dir>
# Needs fst2vcd (OSS CAD Suite) on PATH, and matplotlib.

import os
import subprocess
import sys

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

SCOPE = "tb_rtc.g_waves.rtc_view"
BG = "#FFFEF2"
INK = "#222222"
GRID = "#D8D2B8"
# the colours of the lab's diagrams
ORANGE, ORANGE_BG = "#E07000", "#FFF1E0"
BLUE, BLUE_BG = "#1F6FD1", "#E6F0FB"
GREEN, GREEN_BG = "#5A8F3C", "#F2F8EE"
PURPLE, PURPLE_BG = "#9673A6", "#F1E8F6"
RED = "#C05000"
MONO = "DejaVu Sans Mono"


def read_fst(fst):
    """the rtc_* signals of the view: {name: [(tick, value or None)]}, and
    one tick in ns"""
    p = subprocess.Popen(["fst2vcd", fst], stdout=subprocess.PIPE, text=True, errors="replace")
    scope, codes, sig, t, defs, tick = [], {}, {}, 0, True, 1.0
    want_ts = False
    for line in p.stdout:
        w = line.split()
        if defs:
            if want_ts and w:
                n = w[0]
                num = int("".join(c for c in n if c.isdigit()))
                unit = n.lstrip("0123456789")
                tick = num * {"s": 1e9, "ms": 1e6, "us": 1e3, "ns": 1.0, "ps": 1e-3,
                              "fs": 1e-6}[unit]
                want_ts = False
            elif line.startswith("$timescale"):
                want_ts = True
            elif line.startswith("$scope"):
                scope.append(w[2])
            elif line.startswith("$upscope"):
                scope.pop()
            elif line.startswith("$var"):
                name = w[4].split("[")[0]
                if ".".join(scope) == SCOPE and name.startswith("rtc_"):
                    codes.setdefault(w[3], []).append(name[4:])
            elif line.startswith("$enddefinitions"):
                defs = False
            continue
        if not w:
            continue
        c = line[0]
        if c == "#":
            t = int(line[1:])
            continue
        if c in "bB":
            v, code = w[0][1:], w[1]
        elif c in "01xXzZ":
            v, code = c, line[1:].strip()
        else:
            continue
        for name in codes.get(code, []):
            val = None if any(ch in v for ch in "xXzZ") else int(v, 2)
            sig.setdefault(name, []).append((t, val))
    p.wait()
    return sig, tick


class Waves:
    def __init__(self, fst):
        self.sig, self.tick = read_fst(fst)
        clk = self.sig["clk"]
        self.pos = [t for t, v in clk if v == 1]
        self.period = self.pos[2] - self.pos[1]

    def at(self, name, t):
        """the value of a signal at tick t (the last change at or before it)"""
        v = None
        for tt, vv in self.sig[name]:
            if tt > t:
                break
            v = vv
        return v

    def rises(self, name, after=0):
        out, last = [], 0
        for t, v in self.sig[name]:
            if v == 1 and last != 1 and t > after:
                out.append(t)
            last = v
        return out

    def next_pos(self, t):
        """the first clock edge after tick t"""
        for p in self.pos:
            if p > t:
                return p
        return None

    def changes(self, name, t0, t1):
        """(tick, value) segments of a signal in [t0, t1]"""
        seg = [(t0, self.at(name, t0))]
        for t, v in self.sig[name]:
            if t0 < t <= t1 and v != seg[-1][1]:
                seg.append((t, v))
        return seg


def dec(v):
    return "x" if v is None else f"{v:,}".replace(",", " ")


def hex32(v):
    return "x" if v is None else f"{v >> 16:04X}_{v & 0xFFFF:04X}"


def hex64(v):
    return "x" if v is None else f"{v >> 32:08X}_{v & 0xFFFFFFFF:08X}"


def lane(ax, y, w, name, t0, t1, tref, kind, fmt=None, col=INK, fill="white", size=9,
         min_w=0.0):
    """one row at height y: kind clk, bit or bus; x in clocks from tref"""
    x = lambda t: (t - tref) / w.period
    seg = w.changes(name, t0, t1)
    xs = [x(t) for t, _ in seg] + [x(t1)]
    if kind in ("clk", "bit"):
        px, py = [], []
        for i, (_, v) in enumerate(seg):
            lv = y + (0.62 if v == 1 else 0.0)
            px += [xs[i], xs[i + 1]]
            py += [lv, lv]
        ax.plot(px, py, color=col, lw=1.6 if kind == "bit" else 1.2, solid_joinstyle="miter")
        return
    s = 0.08  # the slant of a transition, in clocks
    for i, (_, v) in enumerate(seg):
        a, b = xs[i], xs[i + 1]
        lo, hi = y, y + 0.62
        sa = s if i > 0 else 0
        sb = s if i + 1 < len(seg) else 0
        poly = [(a, lo + 0.31), (a + sa, hi), (b - sb, hi), (b, lo + 0.31), (b - sb, lo),
                (a + sa, lo)]
        ax.add_patch(plt.Polygon(poly, closed=True, fc=fill, ec=col, lw=1.2))
        if b - a >= min_w:
            ax.text((a + b) / 2, y + 0.31, fmt(v), ha="center", va="center", fontsize=size,
                    family=MONO, color=INK, clip_on=True)


def frame(ax, x0, x1, rows, title):
    ax.set_facecolor(BG)
    ax.set_xlim(x0, x1)
    ax.set_ylim(-0.6, len(rows) + 0.1)
    ax.set_yticks([len(rows) - 1 - i + 0.31 for i in range(len(rows))], rows)
    ax.tick_params(axis="y", length=0, labelsize=11)
    ax.tick_params(axis="x", labelsize=9, colors="#555555")
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    ax.spines["bottom"].set_color("#888888")
    for k in range(int(x0) - 1, int(x1) + 2):
        ax.axvline(k, color=GRID, lw=0.6, zorder=0)
    ax.set_title(title, fontsize=13, loc="left", fontweight="bold")


def carries(w, dst):
    """from reset: frac, its carry, and nsec's steps of 9 and 10"""
    n = 22
    tref = [t for t, v in w.sig["nsec"] if v][0]  # the first step of nsec: clock 0
    t0, t1 = tref - 0.5 * w.period, tref + (n + 0.5) * w.period
    rows = ["clk", "frac", "frac_carry", "nsec"]
    fig, ax = plt.subplots(figsize=(14, 4.6), facecolor=BG)
    frame(ax, -0.5, n + 0.5, rows, "")
    lane(ax, 3, w, "clk", t0, t1, tref, "clk", col="#4CAF50")
    lane(ax, 2, w, "frac", t0, t1, tref, "bus", dec, ORANGE, ORANGE_BG, 10)
    lane(ax, 1, w, "frac_carry", t0, t1, tref, "bit", col=RED)
    lane(ax, 0, w, "nsec", t0, t1, tref, "bus", dec, BLUE, BLUE_BG, 10)
    # the step of each clock, over nsec
    seg = w.changes("nsec", t0, t1)
    for (ta, va), (tb, vb) in zip(seg, seg[1:]):
        if va is None or vb is None:
            continue
        d = vb - va
        x = (tb - tref) / w.period
        big = d != 9
        ax.text(x, -0.06, f"+{d}", ha="center", va="top", fontsize=10,
                color=RED if big else "#666666", fontweight="bold" if big else "normal")
    ax.set_xlabel("clocks (one clock: 1000 / 108 = 9.259... ns); under nsec: its step",
                  fontsize=11)
    fig.suptitle("From reset: frac climbs by 28; at 108 or more it carries, and nsec steps "
                 "10 ns instead of 9", fontsize=14, x=0.01, ha="left")
    fig.text(0.01, 0.885, "28 carries in every 108 clocks: 108 x 9 + 28 = 1000 ns, exactly "
             "1 µs. From the bench (tb_rtc.fst)", fontsize=11, color="#555555")
    fig.tight_layout(rect=(0, 0, 1, 0.88))
    fig.savefig(os.path.join(dst, "waves-carries.png"), dpi=100, facecolor=BG)
    plt.close(fig)


def second(w, dst):
    """three moments: a load, nsec into sec, sec_lo into sec_hi"""
    loads = w.rises("load")
    l1 = w.next_pos(loads[0])
    c1 = w.next_pos(w.rises("ns_carry", after=l1)[0])
    l2 = w.next_pos(loads[1])
    c2 = w.next_pos(w.rises("ns_carry", after=l2)[0])
    rows = ["clk", "load", "set_sec", "set_nsec", "ns_carry", "nsec", "sec"]
    panels = [(l1, "1. A load: all of set_* in one edge"),
              (c1, "2. nsec passes 1 s: sec + 1"),
              (c2, "3. sec_lo runs over into sec_hi")]
    fig, axs = plt.subplots(1, 3, figsize=(16.5, 5.4), facecolor=BG, sharey=True)
    for ax, (tref, title) in zip(axs, panels):
        a, b = -2.5, 3.5
        t0, t1 = tref + a * w.period, tref + b * w.period
        frame(ax, a, b, rows, title)
        ax.title.set_fontsize(12)
        lane(ax, 6, w, "clk", t0, t1, tref, "clk", col="#4CAF50")
        lane(ax, 5, w, "load", t0, t1, tref, "bit", col=PURPLE)
        # set_sec: set_sec_hi and set_sec_lo side by side
        w.sig["set_sec"] = merge(w.sig["set_sec_hi"], w.sig["set_sec_lo"])
        lane(ax, 4, w, "set_sec", t0, t1, tref, "bus", hex64, PURPLE, PURPLE_BG, 8)
        lane(ax, 3, w, "set_nsec", t0, t1, tref, "bus", dec, PURPLE, PURPLE_BG, 8)
        lane(ax, 2, w, "ns_carry", t0, t1, tref, "bit", col=RED)
        lane(ax, 1, w, "nsec", t0, t1, tref, "bus", dec, BLUE, BLUE_BG, 8, min_w=0.9)
        lane(ax, 0, w, "sec", t0, t1, tref, "bus", hex64, GREEN, GREEN_BG, 8)
        ax.axvline(0, color=RED, lw=1.5, ls="--", zorder=1)
        ax.set_xticks(range(-2, 4))
        ax.set_xlabel("clocks from the edge (red)", fontsize=10)
    fig.suptitle("Three moments of the bench, clock by clock (sec in hex: sec_hi_sec_lo)",
                 fontsize=14, x=0.01, ha="left")
    fig.tight_layout(rect=(0, 0, 1, 0.94))
    fig.savefig(os.path.join(dst, "waves-second.png"), dpi=100, facecolor=BG)
    plt.close(fig)


def merge(hi, lo):
    """two 32-bit signals as one 64-bit {hi, lo}"""
    ev = sorted(set(t for t, _ in hi) | set(t for t, _ in lo))
    out, h, l, i, j = [], None, None, 0, 0
    for t in ev:
        while i < len(hi) and hi[i][0] <= t:
            h = hi[i][1]
            i += 1
        while j < len(lo) and lo[j][0] <= t:
            l = lo[j][1]
            j += 1
        out.append((t, None if h is None or l is None else (h << 32) | l))
    return out


def latch(w, dst):
    """random reads around a carry of sec: sec_lo, sec_hi hold the read's"""
    w.sig["sec_rd"] = merge(w.sig["sec_hi"], w.sig["sec_lo"])
    loads = w.rises("load")
    best = None
    for tc in w.rises("ns_carry", after=loads[min(6, len(loads) - 1)]):
        e = w.next_pos(tc)  # sec takes the carry here
        # the clock edges that take a read: nsec_read high just before them
        edges = [e + k * w.period for k in range(-22, 25)]
        rd = [k for k, t in zip(range(-22, 25), edges) if w.at("nsec_read", t - 1) == 1]
        before = [k for k in rd if k <= 0]
        after = [k for k in rd if k > 0]
        if (before and after and -14 <= before[-1] <= -4 and 4 <= after[0] <= 14
                and len(rd) <= 8 and w.at("load", edges[0]) == 0):
            best = (e, before[-1], after[0])
            break
    if best is None:
        sys.exit("draw-sim.py: no carry of sec between two reads in step 6")
    e, rb, ra = best
    a, b = -22, 24
    t0, t1 = e + a * w.period, e + b * w.period
    rows = ["nsec_read", "nsec", "ns_carry", "sec", "sec_lo, sec_hi"]
    fig, ax = plt.subplots(figsize=(16, 4.8), facecolor=BG)
    frame(ax, a, b, rows, "")
    lane(ax, 4, w, "nsec_read", t0, t1, e, "bit", col=PURPLE)
    lane(ax, 3, w, "nsec", t0, t1, e, "bus", dec, BLUE, BLUE_BG, 8, min_w=5)
    lane(ax, 2, w, "ns_carry", t0, t1, e, "bit", col=RED)
    lane(ax, 1, w, "sec", t0, t1, e, "bus", hex64, GREEN, GREEN_BG, 10, min_w=4)
    lane(ax, 0, w, "sec_rd", t0, t1, e, "bus", hex64, ORANGE, ORANGE_BG, 10, min_w=4)
    ax.axvline(0, color=RED, lw=1.5, ls="--", zorder=1)
    xr = ra
    ax.annotate("the new second shows only\nafter the next read of nsec",
                xy=(xr + 0.1, 0.1), xytext=(xr + 3, -0.35), fontsize=11, color=ORANGE,
                arrowprops={"arrowstyle": "->", "color": ORANGE}, va="center")
    ax.annotate("sec carries here: a read now\nwould still get the old one", xy=(0, 1.62),
                xytext=(-17, 1.95), fontsize=11, color=RED, va="center",
                arrowprops={"arrowstyle": "->", "color": RED})
    ax.set_xlabel("clocks from the carry of sec (red); nsec counts on every clock", fontsize=11)
    fig.suptitle("Random reads (step 6 of the bench): sec_lo and sec_hi keep the seconds of the "
                 "last read of nsec", fontsize=14, x=0.01, ha="left")
    fig.tight_layout(rect=(0, 0, 1, 0.93))
    fig.savefig(os.path.join(dst, "waves-latch.png"), dpi=100, facecolor=BG)
    plt.close(fig)
    return e


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: draw-sim.py <tb_rtc.fst> <out dir>")
    fst, dst = sys.argv[1:]
    os.makedirs(dst, exist_ok=True)
    w = Waves(fst)
    carries(w, dst)
    second(w, dst)
    e = latch(w, dst)
    print("draw-sim.py: waves-carries.png, waves-second.png, waves-latch.png in %s "
          "(the latch at %.3f us)" % (dst, e * w.tick / 1000))


if __name__ == "__main__":
    main()
