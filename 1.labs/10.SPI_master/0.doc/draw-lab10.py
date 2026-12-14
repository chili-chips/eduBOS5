#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 10, as draw.io files (lab10-*.drawio). Two of them
# come from the bench: the ID command on the wire (spi_id.csv) and the four
# SPI modes (mode0.csv to mode3.csv), from TRACE=1 bash 2.sim/run-sim.sh.
#
#   python3 0.doc/draw-lab10.py [trace_dir] [out_dir]
#
# trace_dir: default 2.sim/output; out_dir: default 0.doc. Then export
# each to PNG with draw.io (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import csv
import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TRACE = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "2.sim", "output")
OUT = sys.argv[2] if len(sys.argv) > 2 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # logic
BLU = ("#DAE8FC", "#6C8EBF")  # hardware
GRN = ("#D5E8D4", "#82B366")  # outputs
LAV = ("#E1D5E7", "#9673A6")
GRY = ("#F5F5F5", "#666666")  # spare
ORA = ("#FAD7AC", "#D79B00")  # the PLL, as in lab 7
DARK = ("#2B2B2B", "#000000")  # chips that are not ours
PURPLE = "#9033D6"
SAMPLE = "#2E7D32"  # sampling edges
SHIFT = "#E65100"  # shifting edges


def box_style(c, fs=16, extra=""):
    return (f"rounded=1;arcSize=10;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=2;shadow=1;fontSize={fs};{FONT}{extra}")


def cell_style(c, fs=15, extra=""):  # a cell of a register or a byte strip: square corners
    return (f"rounded=0;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=1;fontSize={fs};{FONT}{extra}")


def text_style(fs=16, align="left", color="#000000", extra=""):
    return (f"text;html=1;whiteSpace=wrap;strokeColor=none;fillColor=none;{FONT}"
            f"fontSize={fs};align={align};verticalAlign=middle;fontColor={color};{extra}")


def wire_style(color="#000000", width=2, arrow=False, dashed=False, extra=""):
    end = "endArrow=classic;endFill=1;" if arrow else "endArrow=none;"
    d = "dashed=1;" if dashed else ""
    return (f"{end}html=1;rounded=0;strokeWidth={width};strokeColor={color};{d}"
            f"fontSize=14;{FONT}labelBackgroundColor=#FFFFFF;{extra}")


class Drawing:
    def __init__(self, name, w, h):
        self.name, self.w, self.h = name, w, h
        self.cells = []
        self.n = 1

    def _id(self):
        self.n += 1
        return f"c{self.n}"

    def box(self, x, y, w, h, text, style):
        i = self._id()
        self.cells.append(
            f'<mxCell id="{i}" value="{html.escape(text, quote=True)}" style="{style}" '
            f'vertex="1" parent="1"><mxGeometry x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" '
            f'height="{h:.1f}" as="geometry" /></mxCell>')
        return i

    def text(self, x, y, w, h, text, fs=16, align="left", color="#000000", extra=""):
        return self.box(x, y, w, h, text, text_style(fs, align, color, extra))

    def line(self, pts, style, text=""):
        i = self._id()
        mid = "".join(f'<mxPoint x="{x:.1f}" y="{y:.1f}" />' for x, y in pts[1:-1])
        arr = f'<Array as="points">{mid}</Array>' if mid else ""
        self.cells.append(
            f'<mxCell id="{i}" value="{html.escape(text, quote=True)}" style="{style}" '
            f'edge="1" parent="1"><mxGeometry relative="1" as="geometry">'
            f'<mxPoint x="{pts[0][0]:.1f}" y="{pts[0][1]:.1f}" as="sourcePoint" />'
            f'<mxPoint x="{pts[-1][0]:.1f}" y="{pts[-1][1]:.1f}" as="targetPoint" />'
            f'{arr}</mxGeometry></mxCell>')
        return i

    def banner(self, title, sub):
        self.box(20, 20, self.w - 40, 70,
                 f"<b>{title}</b><br><span style=\"font-size:16px\">{sub}</span>",
                 "whiteSpace=wrap;html=1;rounded=1;arcSize=12;fillColor=#9033D6;"
                 f"strokeColor=none;fontColor=#FFFFFF;{FONT}fontSize=24;")

    def num(self, x, y, n, d=30):  # a numbered step: a purple circle
        self.box(x, y, d, d, f"<b>{n}</b>",
                 f"ellipse;whiteSpace=wrap;html=1;aspect=fixed;fillColor={PURPLE};"
                 f"strokeColor=none;fontColor=#FFFFFF;fontSize=16;{FONT}")

    def pin(self, x, y, n, w=40, h=40):  # an FPGA pin, as in lab 7
        self.box(x, y, w, h, f"<b>{n}</b>",
                 "rounded=0;whiteSpace=wrap;html=1;fillColor=#0050EF;strokeColor=#001DBC;"
                 f"fontColor=#FFFFFF;fontSize=15;{FONT}")

    def save(self, out):
        body = "\n".join(self.cells)
        xml = (f'<mxfile host="drawio" type="device"><diagram name="{self.name}" id="{self.name}">'
               f'<mxGraphModel dx="{self.w}" dy="{self.h}" grid="0" gridSize="10" guides="1" '
               f'tooltips="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" '
               f'pageWidth="{self.w}" pageHeight="{self.h}" background="#ffffff" math="0" '
               f'shadow="0"><root><mxCell id="0" /><mxCell id="1" parent="0" />\n{body}\n'
               f'</root></mxGraphModel></diagram></mxfile>\n')
        path = os.path.join(out, f"{self.name}.drawio")
        with open(path, "w") as f:
            f.write(xml)
        print("wrote", path)


def bits(b):  # MSB first
    return [(b >> (7 - i)) & 1 for i in range(8)]


def read_trace(path, mode=None):
    """[(t_ns, cs_n, sck, mosi, miso)], X and Z read as 1"""
    rows = []
    with open(path) as f:
        for r in csv.reader(f):
            if not r or r[0].startswith("t_ns"):
                continue
            if mode is not None:
                r = r[1:]
            v = [1 if c not in ("0",) else 0 for c in r[1:5]]
            rows.append((float(r[0]), *v))
    return rows


def signal(rows, k):
    """the changes of column k: [(t, value)]"""
    out = []
    for r in rows:
        if not out or out[-1][1] != r[k]:
            out.append((r[0], r[k]))
    return out


def wave(d, changes, t0, t1, xt, y_hi, y_lo, color="#000000", width=2):
    """a digital wave from its changes, between t0 and t1; xt: time to x"""
    v = changes[0][1]
    for t, nv in changes:
        if t <= t0:
            v = nv
    pts = [(xt(t0), y_hi if v else y_lo)]
    for t, nv in changes:
        if t0 < t < t1 and nv != v:
            y = y_hi if v else y_lo
            pts.append((xt(t), y))
            pts.append((xt(t), y_hi if nv else y_lo))
            v = nv
    pts.append((xt(t1), y_hi if v else y_lo))
    d.line(pts, wire_style(color, width))


#--------------------------------------------------------------------------
# 1. What SPI is: two shift registers in a ring
#--------------------------------------------------------------------------
def draw_ring():
    d = Drawing("lab10-spi-ring", 1240, 700)
    d.banner("Two shift registers, one ring",
             "each SCK clock moves every bit one place to the left; after 8 clocks the bytes have swapped")
    cw = 50
    mx, sx, ry = 100, 740, 270  # the two registers' left ends, their top
    d.box(70, 150, 460, 270, "", box_style(GRY))
    d.box(710, 150, 460, 270, "", box_style(GRY))
    d.text(90, 165, 420, 30, "<b>SPI master</b>: the FPGA (spi_master)", 18)
    d.text(730, 165, 420, 30, "<b>SPI slave</b>: the flash", 18)
    d.text(mx, 230, 400, 30, "holds 9f, the command: bit 7 goes out first", 15)
    d.text(sx, 230, 400, 30, "holds 0b, its answer: bit 7 goes out first", 15)
    for i, b in enumerate(bits(0x9F)):
        d.box(mx + i * cw, ry, cw, cw, f"<b>{b}</b>", cell_style(YEL, 20))
        d.text(mx + i * cw, ry + cw, cw, 20, f"b{7 - i}", 12, "center", "#666666")
    for i, b in enumerate(bits(0x0B)):
        d.box(sx + i * cw, ry, cw, cw, f"<b>{b}</b>", cell_style(BLU, 20))
        d.text(sx + i * cw, ry + cw, cw, 20, f"b{7 - i}", 12, "center", "#666666")
    yc = ry + cw / 2
    # MOSI: out of the master's left end, over the top, into the slave's right end
    d.line([(mx, yc), (45, yc), (45, 125), (1200, 125), (1200, yc), (sx + 8 * cw, yc)],
           wire_style("#B85450", 3, True))
    d.text(450, 108, 340, 30, "<b>MOSI</b>: master out, slave in", 16, "center",
           extra="fillColor=#FFFFFF;")
    # MISO: out of the slave's left end, into the master's right end
    d.line([(sx, yc), (mx + 8 * cw, yc)], wire_style("#6C8EBF", 3, True))
    d.text(530, yc - 50, 180, 44, "<b>MISO</b>:<br>slave out, master in", 15, "center")
    # SCK and CS_n: the master drives both
    for y, name, what in ((365, "SCK", "one bit a clock"), (405, "CS_n", "low: you, listen")):
        d.line([(530, y), (710, y)], wire_style("#000000", 2, True))
        d.text(530, y - 24, 180, 22, f"<b>{name}</b>: {what}", 14, "center")
    # after 8 clocks
    y2 = 500
    d.text(40, 450, 1160, 30, "<b>After 8 SCK clocks:</b> every bit went once round the ring", 18)
    for i, b in enumerate(bits(0x0B)):
        d.box(mx + i * cw, y2, cw, cw, f"<b>{b}</b>", cell_style(BLU, 20))
    for i, b in enumerate(bits(0x9F)):
        d.box(sx + i * cw, y2, cw, cw, f"<b>{b}</b>", cell_style(YEL, 20))
    d.text(mx, y2 + cw + 8, 420, 50, "the master now holds <b>0b</b>: rx_data", 16)
    d.text(sx, y2 + cw + 8, 420, 50, "the flash now holds <b>9f</b>: a command to obey", 16)
    d.text(40, 640, 1160, 40,
           "Out and in at once: SPI is full duplex. A real flash answers a byte later, "
           "once it knows the command (the next picture).", 15, color="#555555")
    d.save(OUT)


#--------------------------------------------------------------------------
# 2. One command on the wire: 9f, then the ID (from the bench)
#--------------------------------------------------------------------------
def draw_transaction():
    rows = read_trace(os.path.join(TRACE, "spi_id.csv"))
    rows = [r for r in rows if r[0] > 100]  # after the reset
    t_fall = next(r[0] for r in rows if r[1] == 0)
    t_rise = next(r[0] for r in rows if r[0] > t_fall and r[1] == 1)
    rows = [(t_fall - 200, 1, 0, rows[0][3], 1)] + rows  # before CS_n falls
    t0, t1 = t_fall - 120, t_rise + 120
    d = Drawing("lab10-transaction", 1600, 600)
    us = (t_rise - t_fall) / 1000
    d.banner("Read the ID: one byte out, three bytes back",
             f"from the bench: SCK 13.5 MHz, a bit every 74 ns; CS_n is low for {us:.2f} µs")
    x0, x1 = 120, 1570
    xt = lambda t: x0 + (t - t0) * (x1 - x0) / (t1 - t0)
    lanes = (("CS_n", 1, 130), ("SCK", 2, 200), ("MOSI", 3, 270), ("MISO", 4, 410))
    for name, k, y in lanes:
        d.text(20, y, 90, 30, f"<b>{name}</b>", 16)
        wave(d, signal(rows, k), t0, t1, xt, y, y + 30, "#000000" if k < 3 else
             ("#B85450" if k == 3 else "#6C8EBF"))
    sck = signal(rows, 2)
    rises = [t for t, v in sck if v == 1 and t_fall < t < t_rise]
    half = rises[1] - rises[0] if len(rises) > 1 else 37
    half = half / 2
    # each bit's value, at its rising edge, and the bytes
    for k, y in ((3, 270), (4, 410)):
        ch = signal(rows, k)
        val = []
        for t in rises:
            v = [nv for tt, nv in ch if tt <= t][-1]
            val.append(v)
            d.text(xt(t) - 10, y + 32, 20, 18, str(v), 12, "center", "#444444")
        for b in range(len(rises) // 8):
            xa, xb = xt(rises[8 * b] - half), xt(rises[8 * b + 7] + half)
            byte = int("".join(map(str, val[8 * b:8 * b + 8])), 2)
            if k == 3:
                c, label = (YEL, "<b>9f</b>: read the ID") if b == 0 else \
                    (GRY, "00: a dummy, it only clocks")
            else:
                c, label = ((GRY, f"{byte:02x}: nothing yet") if b == 0 else
                            (BLU, ["", "<b>0b</b>: the maker, XTX", "<b>40</b>: the type",
                                   "<b>17</b>: the size, 2<sup>23</sup> bytes = 8 MB"][b]))
            d.box(xa, y + 54, xb - xa, 30, label, cell_style(c, 14))
    # the steps
    d.num(xt(t_fall) - 15, 92, 1)
    d.num(xt(rises[3]) - 15, 236, 2)
    d.num(xt(rises[12]) - 15, 368, 3)
    d.num(xt(t_rise) - 15, 92, 4)
    d.text(20, 520, 1560, 60,
           "<b>1</b> CS_n falls: the flash listens. <b>2</b> The master sends 9f, bit 7 first; the "
           "flash reads MOSI at each rising SCK edge. <b>3</b> The flash answers on MISO, a new "
           "bit at each falling edge: 0b 40 17. <b>4</b> CS_n rises: the command is over. "
           "Between bytes, SCK rests 2 clocks longer: spi_master's turn-around.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 3. The four SPI modes (from the bench: the byte a5 at div 1)
#--------------------------------------------------------------------------
def draw_modes():
    d = Drawing("lab10-modes", 1400, 860)
    d.banner("Four modes: where SCK rests, which edge samples",
             "CPOL: the level SCK rests at. CPHA 0: sample on the first edge of a bit, 1: on "
             "the second. From the bench: the byte a5, MSB first")
    pw, ph = 650, 320
    notes = {0: "the flash, SD cards", 1: "", 2: "", 3: "the DS2 gamepad (LSB first)"}
    for m in range(4):
        cpol, cpha = m >> 1, m & 1
        px, py = 30 + cpha * (pw + 40), 120 + cpol * (ph + 30)
        d.box(px, py, pw, ph, "", box_style(GRY, extra="shadow=0;"))
        t = f"<b>mode {m}</b>: CPOL {cpol}, CPHA {cpha}"
        if notes[m]:
            t += f" · {notes[m]}"
        d.text(px + 15, py + 8, pw - 30, 30, t, 17)
        rows = read_trace(os.path.join(TRACE, f"mode{m}.csv"), mode=True)
        t_fall = rows[0][0]
        t_rise = next(r[0] for r in rows if r[1] == 1)
        t0, t1 = t_fall - 25, t_rise + 15
        x0, x1 = px + 90, px + pw - 20
        xt = lambda t, t0=t0, t1=t1, x0=x0, x1=x1: x0 + (t - t0) * (x1 - x0) / (t1 - t0)
        rows = [(t0, 1, cpol, rows[0][3], 1)] + rows  # before CS_n falls
        lanes = (("CS_n", 1, py + 55), ("SCK", 2, py + 125), ("MOSI", 3, py + 195))
        for name, k, y in lanes:
            d.text(px + 15, y, 70, 30, f"<b>{name}</b>", 15)
            wave(d, signal(rows, k), t0, t1, xt, y, y + 30,
                 "#B85450" if k == 3 else "#000000")
        # the edges: sample (green) and shift (orange)
        sck = [(t, v) for t, v in signal(rows, 2) if t_fall < t < t_rise]
        n = 0
        for t, v in sck:
            first = (v != cpol)
            if first != bool(cpha):  # CPHA 0: the first edge; CPHA 1: the second
                d.line([(xt(t), py + 115), (xt(t), py + 235)], wire_style(SAMPLE, 2, dashed=True))
                bit = [r[3] for r in rows if r[0] <= t][-1]
                d.text(xt(t) - 12, py + 240, 24, 20, f"<b>{bit}</b>", 13, "center", SAMPLE)
                n += 1
            else:
                d.line([(xt(t), py + 115), (xt(t), py + 160)], wire_style(SHIFT, 1, dashed=True))
        d.text(px + 15, py + 270, pw - 30, 40,
               ("SCK rests <b>low</b>" if cpol == 0 else "SCK rests <b>high</b>") + "; sampled on "
               + ("the <b>first</b> edge: the first bit must be out before it" if cpha == 0 else
                  "the <b>second</b> edge: the first edge shifts the bit out"), 14)
    # the legend
    y = 825
    d.line([(40, y), (90, y)], wire_style(SAMPLE, 2, dashed=True))
    d.text(100, y - 15, 520, 30, "a sampling edge: both ends read the bit here (1 0 1 0 0 1 0 1)", 15)
    d.line([(720, y), (770, y)], wire_style(SHIFT, 1, dashed=True))
    d.text(780, y - 15, 520, 30, "a shifting edge: both ends put out the next bit", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 4. The divider: SCK from counting
#--------------------------------------------------------------------------
def draw_divider():
    d = Drawing("lab10-divider", 1400, 660)
    d.banner("SCK from counting, like lab 7's baud",
             "one clock, 108 MHz: a counter says when SCK changes. No second clock")
    d.box(30, 120, 520, 250, "", box_style(YEL, extra="shadow=0;"))
    d.text(55, 130, 480, 36, "<b>How fast is SCK?</b>", 20)
    d.text(55, 170, 480, 80,
           "SCK = 108 MHz / (2 × (div + 1))<br>div = 3: half a period is <b>4 clocks</b>, "
           "SCK = <b>13.5 MHz</b>", 17)
    for i, (dv, f) in enumerate(((1, "27 MHz, the fastest: div ≥ 1"), (3, "13.5 MHz: lab 10, eduSOC"),
                                 (53, "1 MHz: slow enough for any wire"))):
        d.text(55, 260 + i * 32, 480, 30, f"div {dv}: {f}", 16)
    d.box(590, 120, 780, 250, "", box_style(BLU, extra="shadow=0;"))
    d.text(615, 130, 700, 36, "<b>The divider: a down-counter in spi_master</b>", 20)
    d.box(620, 200, 120, 60, "<b>clk</b><br>108 MHz", box_style(GRN, 15))
    d.box(800, 185, 230, 90, "<b>cnt</b><br>3, 2, 1, 0, 3, 2 ...<br>minus 1 each clock",
          box_style(ORA, 15))
    d.box(1090, 200, 130, 60, "<b>cnt == 0?</b>", box_style(YEL, 15))
    d.line([(740, 230), (800, 230)], wire_style(arrow=True))
    d.line([(1030, 230), (1090, 230)], wire_style(arrow=True))
    d.line([(1220, 230), (1260, 230)], wire_style(arrow=True))
    d.text(1265, 195, 100, 70, "<b>an SCK edge</b>: flip sck_int", 15)
    d.line([(1155, 260), (1155, 320), (915, 320), (915, 275)], wire_style(arrow=True))
    d.text(940, 322, 200, 26, "then load div", 15, "center")
    # clock by clock
    d.box(30, 400, 1340, 240, "", box_style(GRN, extra="shadow=0;fillColor=#F1F8EF;"))
    d.text(55, 405, 800, 34, "<b>Clock by clock</b>, div = 3", 18)
    x0, cw, n = 200, 52, 22
    d.text(55, 448, 140, 30, "<b>clk</b>", 15)
    d.text(55, 498, 140, 30, "<b>cnt</b>", 15)
    d.text(55, 548, 140, 30, "<b>sck_int</b>", 15)
    d.text(55, 588, 140, 30, "<b>SCK pin</b>", 15)
    pts = []
    for i in range(n):  # clk: rises at the left of each cell
        x = x0 + i * cw
        pts += [(x, 478), (x, 452), (x + cw / 2, 452), (x + cw / 2, 478)]
    d.line(pts + [(x0 + n * cw, 478)], wire_style())
    s, s_pin = 0, 0
    sp, pp = [(x0, 578)], [(x0, 618)]
    for i in range(n):
        v = 3 - (i % 4)
        c = ORA if v == 0 else ("#FFFFFF", "#000000")
        d.box(x0 + i * cw, 498, cw, 30, str(v), cell_style(c, 15))
        if v == 0 and i + 1 < n:  # the edge at the next clock
            x = x0 + (i + 1) * cw
            sp += [(x, 578 - 26 * s), (x, 578 - 26 * (1 - s))]
            s = 1 - s
            if i + 2 <= n:
                xp = x0 + (i + 2) * cw
                pp += [(xp, 618 - 26 * s_pin), (xp, 618 - 26 * (1 - s_pin))]
                s_pin = 1 - s_pin
    sp.append((x0 + n * cw, 578 - 26 * s))
    pp.append((x0 + n * cw, 618 - 26 * s_pin))
    d.line(sp, wire_style("#000000"))
    d.line(pp, wire_style("#B85450"))
    d.text(x0 + 10 * cw, 405, 560, 34,
           "cnt == 0: SCK flips at the next clock. The pin follows a clock later, from a flop "
           "at the pin.", 14)
    d.save(OUT)


#--------------------------------------------------------------------------
# 5. The block diagram
#--------------------------------------------------------------------------
def draw_blocks():
    d = Drawing("lab10-blocks", 1560, 780)
    d.banner("lab_10: read the flash, print it", "no CPU: two small state machines, one clock")
    fx0, fx1, fy0, fy1 = 200, 1260, 110, 760
    d.box(fx0, fy0, fx1 - fx0, fy1 - fy0, "",
          "rounded=0;whiteSpace=wrap;html=1;fillColor=#FEFCEF;strokeColor=#000000;strokeWidth=2;")
    d.text(fx0 + 20, fy1 - 40, 600, 30, "<b>GW2AR-18 FPGA</b>: one clock, 108 MHz, to every block", 15,
           color="#555555")
    # band A: the clock, the LEDs
    d.box(20, 130, 130, 60, "<b>27 MHz</b><br>oscillator", box_style(GRN, 15))
    d.pin(180, 140, 4)
    d.box(260, 125, 280, 70, "<b>fpga_pll</b><br>27 MHz × 4 = 108 MHz", box_style(ORA, 15))
    d.line([(150, 160), (180, 160)], wire_style(arrow=True))
    d.line([(220, 160), (260, 160)], wire_style(arrow=True))
    d.box(980, 125, 220, 70, "<b>LEDs</b><br>got[2]: 0x17 = 010111", box_style(GRN, 15))
    d.pin(1240, 140, "15<br>..20", h=40)
    d.line([(1200, 160), (1240, 160)], wire_style(arrow=True))
    d.line([(1280, 160), (1320, 160)], wire_style(arrow=True))
    d.text(1325, 130, 230, 60, "LED0..LED5: a lit LED is a 1", 15)
    # band B: the flash
    d.box(240, 280, 240, 110, "<b>want</b><br>a read is due: at power-up, at S1; it waits for "
          "the printer", box_style(YEL, 14))
    d.box(560, 250, 300, 170, "<b>flash_reader</b><br>the FSM: 9f + 3 bytes; a gap; 03 + "
          "address + 16 bytes. Keeps the answers in got[0..18]", box_style(YEL, 15))
    d.box(980, 250, 220, 170, "<b>spi_master</b><br>one byte at a time; SCK from a divider; "
          "a flop at each pin", box_style(LAV, 15))
    d.line([(480, 335), (560, 335)], wire_style(arrow=True), "go")
    d.line([(860, 300), (980, 300)], wire_style(arrow=True), "cs, start, tx")
    d.line([(980, 370), (860, 370)], wire_style(arrow=True), "rx, busy")
    d.line([(760, 250), (760, 160), (980, 160)], wire_style(arrow=True), "got[2]")
    for i, (p, name) in enumerate(((59, "SCK"), (60, "CS_n"), (61, "MOSI"), (62, "MISO"))):
        y = 255 + i * 42
        d.pin(1240, y, p, h=36)
        if name == "MISO":
            d.line([(1320, y + 18), (1280, y + 18)], wire_style(arrow=True))
            d.line([(1240, y + 18), (1200, y + 18)], wire_style(arrow=True))
        else:
            d.line([(1200, y + 18), (1240, y + 18)], wire_style(arrow=True))
            d.line([(1280, y + 18), (1320, y + 18)], wire_style(arrow=True))
        d.text(1200, y - 2, 40, 18, name, 11, "center")
    d.box(1320, 250, 220, 170, "<b>SPI flash</b><br>XT25F64F, 8 MB<br>the bitstream lives here",
          box_style(DARK, 15, "fontColor=#FFFFFF;"))
    # band C: the text
    d.box(560, 500, 300, 110, "<b>line_printer</b><br>a template; each # a hex digit of got",
          box_style(YEL, 15))
    d.box(980, 500, 220, 110, "<b>uart_tx</b> (lab 7)<br>115200 baud, 8N1", box_style(LAV, 15))
    d.line([(710, 420), (710, 500)], wire_style(arrow=True), "done, got")
    d.line([(860, 535), (980, 535)], wire_style(arrow=True), "valid, data")
    d.line([(980, 580), (860, 580)], wire_style(arrow=True), "take")
    d.line([(560, 555), (400, 555), (400, 390)], wire_style(arrow=True), "busy")
    d.pin(1240, 535, 69)
    d.line([(1200, 555), (1240, 555)], wire_style(arrow=True))
    d.line([(1280, 555), (1320, 555)], wire_style(arrow=True))
    d.box(1320, 495, 220, 120, "<b>BL616</b><br>USB-serial: to the PC's terminal",
          box_style(DARK, 15, "fontColor=#FFFFFF;"))
    # band D: S1
    d.text(20, 640, 160, 50, "<b>S1</b>: read again", 15)
    d.pin(180, 645, 88)
    d.box(260, 630, 240, 70, "<b>button_press</b><br>(GPIO lab 3) one pulse a press",
          box_style(GRN, 14))
    d.line([(150, 665), (180, 665)], wire_style(arrow=True))
    d.line([(220, 665), (260, 665)], wire_style(arrow=True))
    d.line([(300, 630), (300, 390)], wire_style(arrow=True), "press")
    d.save(OUT)


#--------------------------------------------------------------------------
# 6. flash_reader's state machine
#--------------------------------------------------------------------------
def draw_fsm():
    d = Drawing("lab10-fsm", 1400, 600)
    d.banner("flash_reader: two commands, a byte at a time",
             "n counts the bytes of a command. Each byte: pulse start, wait until busy falls, n + 1")
    d.box(40, 170, 170, 80, "<b>S_IDLE</b><br>CS_n high", box_style(GRY, 16))
    d.box(320, 120, 420, 190, "", box_style(YEL, extra="shadow=0;"))
    d.text(340, 128, 380, 28, "<b>S_ID</b>: CS_n low, 4 bytes", 17)
    d.box(870, 160, 230, 100, "<b>S_GAP</b><br>CS_n high, 8 clocks: the flash ends the command",
          box_style(LAV, 14))
    d.box(40, 370, 1320, 180, "", box_style(YEL, extra="shadow=0;"))
    d.text(60, 378, 900, 28, "<b>S_READ</b>: CS_n low, 20 bytes", 17)
    cw = 58

    def strip(x, y, cells):
        for i, (txt, c) in enumerate(cells):
            d.box(x + i * cw, y, cw, 30, txt, cell_style(c, 14))

    # S_ID
    d.text(340, 160, 60, 24, "n", 13, "right", "#666666")
    for i in range(4):
        d.text(410 + i * cw, 160, cw, 24, str(i), 13, "center", "#666666")
    d.text(340, 188, 65, 30, "<b>out</b>", 14, "right")
    strip(410, 188, [("9f", YEL)] + [("00", GRY)] * 3)
    d.text(340, 226, 65, 30, "<b>in</b>", 14, "right")
    strip(410, 226, [("ff", GRY), ("0b", BLU), ("40", BLU), ("17", BLU)])
    d.text(410, 262, 320, 40, "keep bytes 1-3: the ID, got[0..2]", 14)
    # S_READ
    data = [0xA5 ^ ((i * 0x11) & 0xFF) for i in range(16)]
    x = 140
    d.text(60, 410, 75, 24, "n", 13, "right", "#666666")
    for i in range(20):
        d.text(x + i * cw, 410, cw, 24, str(i), 13, "center", "#666666")
    d.text(60, 438, 75, 30, "<b>out</b>", 14, "right")
    strip(x, 438, [("03", YEL), ("00", LAV), ("00", LAV), ("00", LAV)] + [("00", GRY)] * 16)
    d.text(60, 476, 75, 30, "<b>in</b>", 14, "right")
    strip(x, 476, [("ff", GRY)] * 4 + [(f"{b:02x}", BLU) for b in data])
    d.text(x, 512, 4 * cw, 44, "the command, the address 000000", 13)
    d.text(x + 4 * cw, 512, 16 * cw, 44,
           "keep bytes 4-19: got[3..18] (the bench's flash model; on the board, the bitstream's "
           "first bytes)", 13)
    # the arrows
    d.line([(210, 210), (320, 210)], wire_style(arrow=True), "go")
    d.line([(740, 210), (870, 210)], wire_style(arrow=True), "byte 3 done")
    d.line([(985, 260), (985, 370)], wire_style(arrow=True), "8 clocks")
    d.line([(100, 370), (100, 250)], wire_style(arrow=True), "byte 19 done: print")
    d.text(40, 555, 1320, 40,
           "Out and in at once: the bytes the master sends while the flash answers are dummies (00); "
           "the bytes that come in while the master sends the command mean nothing (ff).", 14,
           color="#555555")
    d.save(OUT)


#--------------------------------------------------------------------------
# 7. Connect it: the board
#--------------------------------------------------------------------------
def draw_board():
    d = Drawing("lab10-board", 1480, 600)
    d.banner("Connect it: one USB-C cable",
             "the flash and its four wires are on the board, next to the FPGA")
    d.box(20, 220, 170, 130, "<b>PC</b><br>a terminal on the board's serial port, 115200 8N1",
          box_style(BLU, 14))
    bx, by, bw, bh = 300, 140, 760, 320
    d.line([(190, 285), (240, 285)], wire_style("#5E6670", 6))
    d.box(bx, by, bw, bh, "", "rounded=1;arcSize=6;whiteSpace=wrap;html=1;shadow=1;"
          "fillColor=#1E2A3A;strokeColor=#0B1118;strokeWidth=2;")
    for i in range(20):  # the header pins
        for y in (by + 14, by + bh - 30):
            d.box(bx + 30 + i * 36, y, 16, 16, "",
                  "ellipse;html=1;fillColor=#F2C94C;strokeColor=#9C7A00;strokeWidth=1.5;")
    d.box(bx - 60, by + 100, 80, 90, "<b>USB-C</b>",
          "rounded=1;arcSize=12;whiteSpace=wrap;html=1;fillColor=#C8CDD2;strokeColor=#5E6670;"
          f"strokeWidth=1.5;fontSize=13;{FONT}")
    chip = ("rounded=1;arcSize=6;whiteSpace=wrap;html=1;fillColor=#333333;strokeColor=#BBBBBB;"
            f"strokeWidth=1.5;fontColor=#FFFFFF;fontSize=15;{FONT}")
    d.box(bx + 110, by + 70, 150, 130, "<b>GW2AR-18<br>FPGA</b>", chip)
    d.box(bx + 330, by + 80, 100, 60, "<b>BL616</b>", chip)
    d.box(bx + 500, by + 70, 130, 70, "<b>flash</b><br>XT25F64F",
          chip.replace("strokeColor=#BBBBBB;strokeWidth=1.5;", "strokeColor=#FFD966;strokeWidth=4;"))
    d.box(bx + bw - 70, by + 60, 100, 150, "<b>HDMI</b>",
          "rounded=1;arcSize=12;whiteSpace=wrap;html=1;fillColor=#C8CDD2;strokeColor=#5E6670;"
          f"strokeWidth=1.5;fontSize=13;{FONT}")
    # the four wires: from the FPGA, under the BL616, up into the flash
    colors = ("#FF6B6B", "#FFD966", "#7EC8E3", "#9BE29B")
    for i, c in enumerate(colors):
        y = by + 160 + i * 10
        x = bx + 520 + i * 25
        d.line([(bx + 260, y), (x, y), (x, by + 140)], wire_style(c, 3))
    # S1 and the LEDs
    d.box(bx + 40, by + 230, 44, 40, "<b>S1</b>",
          "rounded=1;whiteSpace=wrap;html=1;fillColor=#E6E6E6;strokeColor=#888888;"
          f"fontSize=13;{FONT}")
    lit = [1, 1, 1, 0, 1, 0]  # 0x17: LED0 = bit 0
    for i, v in enumerate(lit):
        d.box(bx + 150 + i * 30, by + 240, 20, 20, "",
              "rounded=0;html=1;" + ("fillColor=#FFE066;strokeColor=#FFFFFF;glowing=1;" if v
                                      else "fillColor=#FFFFFF;strokeColor=#888888;"))
    d.text(bx + 330, by + 232, 120, 36, "LED0 .. LED5", 12, color="#FFFFFF")
    # the numbers
    d.num(bx - 45, by + 60, 1)
    d.num(bx + 47, by + 195, 2)
    d.num(bx + 550, by + 30, 3)
    d.num(bx + 440, by + 235, 4)
    lx = 1130
    items = (
        (1, "<b>USB-C</b>: power, the bitstream, and the UART to the PC"),
        (2, "<b>S1</b>: read the flash again"),
        (3, "<b>the flash</b>: four wires to the FPGA"),
        (4, "<b>LED0-LED5</b>: the ID's last byte, 0x17 (a lit LED is a 1)"),
    )
    for i, (n, t) in enumerate(items):
        d.num(lx, 130 + i * 62, n)
        d.text(lx + 40, 120 + i * 62, 290, 52, t, 14)
    d.text(lx, 380, 310, 26, "<b>The flash's pins</b>", 15)
    for i, (c, t) in enumerate(zip(colors, ("59 SCK", "60 CS_n", "61 MOSI", "62 MISO"))):
        d.line([(lx, 420 + i * 26), (lx + 40, 420 + i * 26)], wire_style(c, 4))
        d.text(lx + 50, 408 + i * 26, 250, 24, t, 14)
    d.text(20, 480, 1060, 120,
           "Nothing to wire. At power-up the FPGA reads its own bitstream from this flash, over "
           "the same four pins (MSPI). Then <b>-use_mspi_as_gpio</b> hands them to lab_10. "
           "The first lines go out at power-up: open the terminal, then press S1.", 15)
    d.save(OUT)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    draw_ring()
    draw_transaction()
    draw_modes()
    draw_divider()
    draw_blocks()
    draw_fsm()
    draw_board()
