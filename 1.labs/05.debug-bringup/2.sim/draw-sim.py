#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 5's pictures and waveforms, from the bench's captures (run-sim.sh
# writes output/<simulator>/captures.txt: the lines "fcapz: capture <n>
# sample <k> <64 bits in hex>", k from -24 to 8, 0 the trigger) and from the
# probe map, 6.build/eduSOC.fcapz.prob:
#
#   draw-sim.py probes <eduSOC.fcapz.prob> <png>   the 64 probe bits
#   draw-sim.py waves <captures.txt> <doc dir>     lab5-capture-1.png (S1 to
#                                                  LED1), lab5-capture-2.png
#                                                  (halt), as waves
#   draw-sim.py vcd <captures.txt> <n> <vcd>       capture n as a VCD, the
#                                                  probes by name, as fCAPZ's
#                                                  host saves one
#
# Needs Python 3 with matplotlib (probes, waves); vcd: standard library only.

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROB = os.path.join(HERE, "..", "..", "..", "6.build", "eduSOC.fcapz.prob")
PERIOD_PS = 9259  # a sample: 108 MHz
BG = "#FFFEF2"
INK = "#222222"
GRID = "#D8D2B8"
ORANGE, ORANGE_BG = "#E07000", "#FFF1E0"
BLUE, BLUE_BG = "#1F6FD1", "#E6F0FB"
GREEN, GREEN_BG = "#5A8F3C", "#F2F8EE"
PURPLE, PURPLE_BG = "#9673A6", "#F1E8F6"
RED = "#C00000"
MONO = "DejaVu Sans Mono"


def probes():
    """[(name, lsb, width)], from the probe file"""
    with open(PROB) as f:
        p = json.load(f)
    return [(q["name"], q["lsb"], q["width"]) for q in p["probes"]]


def captures(path):
    """{n: [(k, 64-bit sample)]}, oldest first"""
    c = {}
    with open(path) as f:
        for line in f:
            w = line.split()
            if len(w) == 6 and w[1] == "capture" and w[3] == "sample":
                c.setdefault(int(w[2]), []).append((int(w[4]), int(w[5], 16)))
    return c


def field(s, name):
    for n, lsb, w in probes():
        if n == name:
            return (s >> lsb) & ((1 << w) - 1)
    raise KeyError(name)


# ------------------------------------------------------------------ probes
def draw_probes(prob, png):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    global PROB
    PROB = prob
    colours = {"pc": (ORANGE, ORANGE_BG), "halt": (RED, "#FBE3E3"), "halted": (RED, "#FBE3E3"),
               "dmem_vld": (PURPLE, PURPLE_BG), "bus_vld": (PURPLE, PURPLE_BG),
               "bus_rdy": (PURPLE, PURPLE_BG), "write": (PURPLE, PURPLE_BG),
               "uart_vld": (PURPLE, PURPLE_BG), "led0": (BLUE, BLUE_BG), "led1": (BLUE, BLUE_BG),
               "s1": (BLUE, BLUE_BG), "s2": (BLUE, BLUE_BG), "cpu_rst_n": (RED, "#FBE3E3"),
               "nsec_hi": (GREEN, GREEN_BG), "addr": (PURPLE, PURPLE_BG),
               "wdat": (PURPLE, PURPLE_BG)}
    fig, ax = plt.subplots(figsize=(16, 5.6), dpi=100)
    fig.patch.set_facecolor(BG)
    ax.set_facecolor(BG)
    ax.set_xlim(-0.5, 32.5)
    ax.set_ylim(-3.6, 3.0)
    ax.axis("off")
    for row, (hi, y) in enumerate(((63, 1.4), (31, -1.6))):
        for b in range(32):
            x = 31 - b
            ax.text(x, y + 1.02, str(hi - 31 + b), ha="center", va="bottom", fontsize=7.5, color="#777777",
                    family=MONO)
        for n, lsb, w in probes():
            lo, top = lsb, lsb + w - 1
            if top < hi - 31 or lo > hi:
                continue
            a, b = max(lo, hi - 31), min(top, hi)
            x0, x1 = 31 - (b - (hi - 31)) - 0.45, 31 - (a - (hi - 31)) + 0.45
            ec, fc = colours.get(n, (INK, "white"))
            ax.add_patch(plt.Rectangle((x0, y - 0.0), x1 - x0, 1.0, facecolor=fc, edgecolor=ec, lw=1.6))
            label = n if w == 1 else f"{n}[{top - lsb}:0]"
            vert = w == 1
            ax.text((x0 + x1) / 2, y + 0.5, label, ha="center", va="center", fontsize=8 if vert else 11,
                    rotation=90 if vert else 0, color=ec, family=MONO, weight="bold")
        ax.text(-0.6, y + 0.5, f"bits {hi}:{hi - 31}", ha="right", va="center", fontsize=10, color=INK)
    ax.add_patch(plt.Rectangle((-0.5, -1.75), 32, 1.5, facecolor="none", edgecolor=RED, lw=1.2, ls="--"))
    ax.text(15.5, -2.15, "the trigger compares these 32 bits: a value under a mask, or an edge",
            ha="center", va="center", fontsize=11, color=RED)
    notes = ("pc: the fetch address (IMEM, 16 KB)     addr: the data address: its page (47:44), the word "
             "offset (43:34)     wdat: the store data, low half\n"
             "halt: the EIO's request, halted: the CPU stopped     bus_vld, bus_rdy, write: a CPU access "
             "to the fabric     dmem_vld: to DMEM\n"
             "led0, led1: as the CSR drives them     s1, s2: the buttons, debounced     nsec_hi: the RTC's "
             "nsec[29:24]     uart_vld: the UART bus master")
    ax.text(15.5, -3.0, notes, ha="center", va="center", fontsize=9.5, color="#444444", linespacing=1.6)
    fig.suptitle("The 64 probe bits of the ELA (6.build/eduSOC.fcapz.prob)", fontsize=15, color=INK,
                 x=0.02, ha="left", y=0.97)
    fig.subplots_adjust(left=0.06, right=0.99, top=0.88, bottom=0.02)
    fig.savefig(png, facecolor=BG)
    plt.close(fig)
    print(f"draw-sim.py: {png}")


# ------------------------------------------------------------------- waves
def addr_text(v):
    """the probe's address bits back as an address: its page, the offset's
    low 12 bits (the ELA keeps no more)"""
    return f"{v >> 12:X}..{(v & 0xFFF):03X}"


def stores(smp):
    """the stores: (sample, address bits, data) at the first sample of each"""
    out = []
    for (k, s), (_, p) in zip(smp[1:], smp):
        if field(s, "bus_vld") and field(s, "write") and not (field(p, "bus_vld") and field(p, "write")):
            out.append((k, field(s, "addr"), field(s, "wdat")))
    return out


def lanes(ax, smp, rows, plt, label_x, ticks):
    """the rows of samples smp on ax: bits as waves, buses as boxes"""
    ks = [k for k, _ in smp]
    x0, x1 = ks[0] - 0.5, ks[-1] + 0.5
    ax.set_facecolor(BG)
    ax.set_xlim(label_x, x1 + 0.3)
    ax.set_ylim(-0.7, len(rows) * 1.0 + 0.2)
    ax.axis("off")
    if len(ks) < 80:
        for k in ks:
            ax.plot([k - 0.5, k - 0.5], [-0.25, len(rows) - 0.15], color=GRID, lw=0.6, zorder=0)
    if ks[0] <= 0 <= ks[-1]:
        ax.axvspan(-0.5, 0.5, color="#F6C9C9", zorder=0)
    y_of = {}
    for i, (name, kind, col) in enumerate(rows):
        y = (len(rows) - 1 - i) * 1.0
        y_of[name] = y
        ax.text(x0 - (x1 - x0) * 0.004 - 0.3, y + 0.3, name, ha="right", va="center", fontsize=12,
                family=MONO, color=col, weight="bold")
        vals = [field(s, name) for _, s in smp]
        if kind == "bit":
            px, py = [], []
            for j, v in enumerate(vals):
                px += [ks[j] - 0.5, ks[j] + 0.5]
                py += [y + 0.6 * v] * 2
            ax.plot(px, py, color=col, lw=1.6 if len(ks) > 80 else 2.0)
            ax.fill_between(px, y, py, color=col, alpha=0.12, lw=0)
            continue
        j = 0
        while j < len(vals):
            e = j
            while e + 1 < len(vals) and vals[e + 1] == vals[j]:
                e += 1
            a, b = ks[j] - 0.5, ks[e] + 0.5
            ax.add_patch(plt.Polygon([(a + 0.12, y), (b - 0.12, y), (b, y + 0.3), (b - 0.12, y + 0.6),
                                      (a + 0.12, y + 0.6), (a, y + 0.3)], closed=True,
                                     facecolor="white", edgecolor=col, lw=1.4))
            t = addr_text(vals[j]) if name == "addr" else f"{vals[j]:X}"
            if b - a >= len(t) * 0.42 + 0.3:
                ax.text((a + b) / 2, y + 0.3, t, ha="center", va="center", fontsize=9, family=MONO,
                        color=INK)
            j = e + 1
    for k in ks:
        if k % ticks == 0 and k - ks[0] >= ticks // 4:
            ax.text(k, -0.45, str(k), ha="center", va="center", fontsize=9, color="#666666")
    ax.text(x0 - 0.3, -0.45, "sample", ha="right", va="center", fontsize=9, color="#666666")
    return y_of


def mark(ax, k, y, text, col, dx=1.2, dy=0.75):
    ax.annotate(text, xy=(k, y + 0.3), xytext=(k + dx, y + dy), fontsize=10.5, color=col,
                weight="bold", arrowprops=dict(arrowstyle="->", color=col, lw=1.4))


def draw_waves(cap, doc):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    c = captures(cap)

    # capture 1: the whole window, then its last samples up close
    smp = c[1]
    ks = [k for k, _ in smp]
    rows = [("s1", "bit", BLUE), ("bus_vld", "bit", PURPLE), ("write", "bit", PURPLE),
            ("led1", "bit", BLUE)]
    zrows = [("bus_vld", "bit", PURPLE), ("write", "bit", PURPLE), ("addr", "hex", PURPLE),
             ("wdat", "hex", PURPLE), ("led1", "bit", BLUE), ("pc", "hex", ORANGE)]
    fig, (a1, a2) = plt.subplots(2, 1, figsize=(16, 8.6), dpi=100,
                                 gridspec_kw=dict(height_ratios=[len(rows) + 1.6, len(zrows) + 0.6]))
    fig.patch.set_facecolor(BG)
    span = ks[-1] - ks[0]
    y_of = lanes(a1, smp, rows, plt, ks[0] - 0.09 * span, 40)
    s1 = next(k for (k, s), (_, p) in zip(smp[1:], smp) if field(s, "s1") and not field(p, "s1"))
    mark(a1, s1, y_of["s1"], f"1. S1 rises (sample {s1})", BLUE, dx=8, dy=0.85)
    st = [x for x in stores(smp) if x[0] > s1]
    uart = [x for x in st if x[1] == 0x2104]
    led = [x for x in st if x[1] == 0x2200 and x[2] & 2]
    for k, _, d in uart:
        a1.text(k, y_of["write"] + 0.95, chr(d & 0xFF), ha="center", fontsize=13, family=MONO,
                color=PURPLE, weight="bold")
    if uart:
        a1.text(uart[0][0] - 95, y_of["bus_vld"] + 0.72, "2. the CPU prints \"[S1]\": a store a "
                "character", ha="left", fontsize=10.5, color=PURPLE, weight="bold")
    if led:
        mark(a1, led[-1][0], y_of["write"], "3. LED1's bit to 0x2000_0200", PURPLE, dx=-110,
             dy=y_of["bus_vld"] - y_of["write"] + 0.72)
    mark(a1, 0, y_of["led1"], "4. LED1: the trigger, sample 0", RED, dx=-95, dy=0.85)
    a1.add_patch(plt.Rectangle((-24.5, -0.25), 41, len(rows) - 0.1, facecolor="none", edgecolor=INK,
                               lw=1.0, ls="--"))
    a1.text(-4, len(rows) - 0.1, "below, up close", ha="center", fontsize=9.5, color=INK)
    zoom = [(k, s) for k, s in smp if k >= -24]
    y2 = lanes(a2, zoom, zrows, plt, -24 - 4.6, 4)
    if led:
        mark(a2, led[-1][0], y2["write"], "the store: address 2..200, data 2 (LED1)", PURPLE, dx=2,
             dy=0.66)
    mark(a2, 0, y2["led1"], "LED1, one sample after the store's answer", RED, dx=1.5, dy=0.66)
    fig.suptitle("Capture 1: S1 pressed through the EIO, the trigger on LED1 (from the simulation: "
                 "the %d samples the PC reads back)" % len(smp), fontsize=14, color=INK, x=0.01,
                 ha="left")
    fig.subplots_adjust(left=0.01, right=0.995, top=0.94, bottom=0.02, hspace=0.08)
    png = os.path.join(doc, "lab5-capture-1.png")
    fig.savefig(png, facecolor=BG)
    plt.close(fig)
    print(f"draw-sim.py: {png}")

    # capture 2: all of it
    smp = c[2]
    rows = [("halt", "bit", RED), ("halted", "bit", RED), ("pc", "hex", ORANGE),
            ("dmem_vld", "bit", PURPLE), ("bus_vld", "bit", PURPLE), ("addr", "hex", PURPLE)]
    fig, ax = plt.subplots(figsize=(16, 1.2 + 0.72 * len(rows)), dpi=100)
    fig.patch.set_facecolor(BG)
    ks = [k for k, _ in smp]
    y_of = lanes(ax, smp, rows, plt, ks[0] - 5.2, 4)
    h = next(k for k, s in smp if field(s, "halt"))
    if h < 0:
        mark(ax, h, y_of["halt"], "halt, from the PC", RED, dx=1.2, dy=0.8)
    mark(ax, 0, y_of["halted"], "halted: the trigger" + (", in the same sample as halt" if h == 0 else ""),
         RED, dx=1.2, dy=0.8)
    pc = field(dict(smp)[0], "pc")
    ax.text(ks[-1] / 2, y_of["pc"] + 0.95, f"from here: pc {pc:04X} in every sample, no load or store",
            ha="center", fontsize=10.5, color=ORANGE, weight="bold")
    fig.suptitle("Capture 2: halt raised through the EIO, the trigger on halted (from the simulation: "
                 "the %d samples the PC reads back)" % len(smp), fontsize=14, color=INK, x=0.01, ha="left")
    fig.subplots_adjust(left=0.01, right=0.995, top=1 - 0.55 / (1.2 + 0.72 * len(rows)), bottom=0.02)
    png = os.path.join(doc, "lab5-capture-2.png")
    fig.savefig(png, facecolor=BG)
    plt.close(fig)
    print(f"draw-sim.py: {png}")


# --------------------------------------------------------------------- vcd
def write_vcd(cap, n, path):
    smp = captures(cap)[n]
    ps = probes()
    ids = {name: chr(34 + i) for i, (name, _, _) in enumerate(ps)}
    with open(path, "w", newline="\n") as f:
        f.write("$comment fCAPZ ELA capture %d of lab 5 (eduSOC.fcapz.prob), sample 0 the trigger,"
                " at time %d ps $end\n" % (n, -smp[0][0] * PERIOD_PS))
        f.write("$timescale 1ps $end\n$scope module ela $end\n")
        f.write("$var wire 1 ! sample_clk $end\n")
        for name, _, w in ps:
            f.write(f"$var wire {w} {ids[name]} {name}{'' if w == 1 else f' [{w - 1}:0]'} $end\n")
        f.write("$upscope $end\n$enddefinitions $end\n")
        last = {}
        for j, (k, s) in enumerate(smp):
            f.write(f"#{j * PERIOD_PS}\n1!\n")
            for name, lsb, w in ps:
                v = (s >> lsb) & ((1 << w) - 1)
                if last.get(name) != v:
                    f.write((f"{v}{ids[name]}\n" if w == 1 else f"b{v:b} {ids[name]}\n"))
                    last[name] = v
            f.write(f"#{j * PERIOD_PS + PERIOD_PS // 2}\n0!\n")
        f.write(f"#{len(smp) * PERIOD_PS}\n")
    print(f"draw-sim.py: {path}, {len(smp)} samples")


def main():
    a = sys.argv[1:]
    if len(a) == 3 and a[0] == "probes":
        draw_probes(a[1], a[2])
    elif len(a) == 3 and a[0] == "waves":
        draw_waves(a[1], a[2])
    elif len(a) == 4 and a[0] == "vcd":
        write_vcd(a[1], int(a[2]), a[3])
    else:
        sys.exit("usage: draw-sim.py probes <prob> <png> | waves <captures.txt> <doc dir> | "
                 "vcd <captures.txt> <n> <vcd>")


if __name__ == "__main__":
    main()
