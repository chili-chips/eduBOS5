#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 14, as draw.io files (lab14-*.drawio). Three of them
# come from the bench: one frame on the pins (i2s.csv), the FIFO's level
# (level.csv) and the first samples of C4 (tone.csv), from
# TRACE=1 bash 2.sim/run-sim.sh.
#
#   python3 0.doc/draw-lab14.py [trace_dir] [out_dir]
#
# trace_dir: default 2.sim/output; out_dir: default 0.doc. Then export
# each to PNG with draw.io (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import csv
import html
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TRACE = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "2.sim", "output")
OUT = sys.argv[2] if len(sys.argv) > 2 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # logic, our blocks
BLU = ("#DAE8FC", "#6C8EBF")  # the right channel, hardware
GRN = ("#D5E8D4", "#82B366")  # outputs, good
LAV = ("#E1D5E7", "#9673A6")  # the I2S master
GRY = ("#F5F5F5", "#666666")  # spare
ORA = ("#FAD7AC", "#D79B00")  # clocks
RED = ("#F8CECC", "#B85450")  # too far off
DARK = ("#2B2B2B", "#000000")  # chips that are not ours
PURPLE = "#9033D6"

CLK_HZ = 108_000_000
HALF = 35  # clocks in half a BCLK period
RATE = CLK_HZ / (64 * HALF)  # 48 214.29 Hz


def box_style(c, fs=16, extra=""):
    return (f"rounded=1;arcSize=10;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=2;shadow=1;fontSize={fs};{FONT}{extra}")


def cell_style(c, fs=15, extra=""):  # a cell of a strip: square corners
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


def read_csv(name):
    """the rows of a trace file, numbers; X and Z read as 1"""
    rows = []
    with open(os.path.join(TRACE, name)) as f:
        for r in csv.reader(f):
            if not r or not r[0][0].isdigit():
                continue
            rows.append([float(r[0])] + [0 if c == "0" else (1 if c in "1xzXZ" else int(c))
                                         for c in r[1:]])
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


def cents(ratio):
    return 1200 * math.log2(ratio)


#--------------------------------------------------------------------------
# 1. The chip, block by block
#--------------------------------------------------------------------------
def draw_blocks():
    d = Drawing("lab14-blocks", 1640, 690)
    d.banner("lab_14: a note out of the speaker",
             "no CPU: a tone source fills a FIFO, the I2S master empties it, a sample every "
             "20.7 µs")
    fx0, fx1, fy0, fy1 = 200, 1250, 110, 670
    d.box(fx0, fy0, fx1 - fx0, fy1 - fy0, "",
          "rounded=0;whiteSpace=wrap;html=1;fillColor=#FEFCEF;strokeColor=#000000;strokeWidth=2;")
    d.text(fx0 + 20, fy1 - 40, 640, 30, "<b>GW2AR-18 FPGA</b>: one clock, 108 MHz, to every "
           "block", 15, color="#555555")
    # the clock
    d.box(20, 130, 130, 60, "<b>27 MHz</b><br>oscillator", box_style(GRN, 15))
    d.pin(160, 140, 4)
    d.box(240, 125, 280, 70, "<b>fpga_pll</b><br>27 MHz × 4 = 108 MHz", box_style(ORA, 15))
    d.line([(150, 160), (160, 160)], wire_style(arrow=True))
    d.line([(200, 160), (240, 160)], wire_style(arrow=True))
    # the buttons
    for i, (s, p, what) in enumerate((("S1", 88, "the next note"), ("S2", 87, "louder"))):
        y = 260 + i * 120
        d.text(20, y - 5, 130, 50, f"<b>{s}</b>: {what}", 15)
        d.pin(160, y, p)
        d.box(240, y - 10, 200, 60, "<b>button_press</b><br>one pulse a press",
              box_style(GRN, 14))
        d.line([(200, y + 20), (240, y + 20)], wire_style(arrow=True))
    d.box(480, 250, 150, 60, "<b>note</b><br>0 C4 ... 7 C5", box_style(YEL, 14))
    d.box(480, 370, 150, 60, "<b>vol</b><br>0 ... 3", box_style(YEL, 14))
    d.line([(440, 280), (480, 280)], wire_style(arrow=True))
    d.line([(440, 400), (480, 400)], wire_style(arrow=True))
    # the source and the master
    d.box(670, 250, 220, 180, "<b>tone_source</b><br>a square wave in tune:<br>acc += 2f, flip at R<br>"
          "refills the FIFO at 16, to full", box_style(YEL, 15))
    d.line([(630, 280), (670, 280)], wire_style(arrow=True))
    d.line([(630, 400), (670, 400)], wire_style(arrow=True))
    d.box(990, 230, 240, 400, "", box_style(LAV, extra="shadow=0;"))
    d.text(1005, 236, 210, 30, "<b>i2s_master</b>", 17)
    d.box(1010, 275, 200, 80, "<b>FIFO</b><br>32 samples, 0.66 ms", box_style(GRY, 14))
    d.box(1010, 385, 200, 80, "<b>frame</b><br>32 bits, MSB first", box_style(GRY, 14))
    d.box(1010, 495, 200, 110, "<b>BCLK divider</b><br>flip every 35 clocks; slot 0 to 31; "
          "LRCK = slot ≥ 16", box_style(ORA, 14))
    d.line([(1110, 355), (1110, 385)], wire_style(arrow=True), "slot 1")
    d.line([(890, 300), (1010, 300)], wire_style(arrow=True), "wr, sample")
    d.line([(1010, 335), (890, 335)], wire_style(arrow=True), "level, full")
    # the pins and the amplifier
    for i, (p, name) in enumerate(((56, "BCLK"), (55, "LRCK"), (54, "DIN"), (51, "PA_EN"))):
        y = 380 + i * 50
        d.pin(1270, y, p, h=36)
        d.line([(1230, y + 18), (1270, y + 18)], wire_style(arrow=True))
        d.line([(1310, y + 18), (1370, y + 18)], wire_style(arrow=True))
        d.text(1310, y - 4, 60, 18, name, 12, "center")
    d.box(1370, 370, 160, 210, "<b>MAX98357A</b><br>I2S in, 3 W class D out; PA_EN high: "
          "the left channel", box_style(DARK, 14, "fontColor=#FFFFFF;"))
    d.box(1560, 430, 70, 90, "🔊", box_style(GRY, 34, "shadow=0;"))
    d.line([(1530, 475), (1560, 475)], wire_style("#000000", 3))
    # the LEDs
    d.box(680, 130, 300, 70, "<b>LEDs</b>: note, vol, a click (LED5)", box_style(GRN, 15))
    d.pin(1270, 145, "15<br>..20", h=40)
    d.line([(980, 165), (1270, 165)], wire_style(arrow=True))
    d.line([(555, 250), (555, 215), (720, 215), (720, 200)], wire_style(arrow=True), "note, vol")
    d.line([(1110, 230), (1110, 185), (980, 185)], wire_style(arrow=True), "underrun")
    d.text(1320, 135, 300, 60, "LED0..LED5: a lit LED is a 1", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 2. One frame on the pins (from the bench)
#--------------------------------------------------------------------------
def draw_frame():
    rows = read_csv("i2s.csv")  # t, bclk, lrck, din
    lr = signal(rows, 2)
    falls = [t for t, v in lr if v == 0]
    t_f0 = rows[0][0]  # the trace starts at an LRCK fall
    bclk = signal(rows, 1)
    rises = [t for t, v in bclk if v == 1 and t > t_f0]
    per = rises[1] - rises[0]
    t0, t1 = t_f0 - per * 0.6, t_f0 + 33.6 * per
    d = Drawing("lab14-frame", 1700, 600)
    d.banner("One frame: one sample, left then right",
             f"from the bench: BCLK {CLK_HZ / 2e6 / HALF:.3f} MHz, 32 BCLKs a frame, "
             f"{64e6 * HALF / CLK_HZ:.2f} µs: {RATE:.0f} frames a second")
    x0, x1 = 120, 1680
    xt = lambda t: x0 + (t - t0) * (x1 - x0) / (t1 - t0)
    lanes = (("BCLK", 1, 140), ("LRCK", 2, 220), ("DIN", 3, 300))
    for name, k, y in lanes:
        d.text(20, y, 90, 30, f"<b>{name}</b>", 16)
        wave(d, signal(rows, k), t0, t1, xt, y, y + 30,
             {1: "#000000", 2: "#9673A6", 3: "#B85450"}[k])
    # the bits, at their rising edges: slot 0 is the right word's last bit
    din = signal(rows, 3)
    vals = []
    for i, t in enumerate(rises[:33]):
        v = [nv for tt, nv in din if tt <= t][-1]
        vals.append(v)
        slot = i % 32
        name = "R0" if slot == 0 else (f"L{16 - slot}" if slot <= 16 else f"R{32 - slot}")
        c = BLU if slot == 0 or slot > 16 else YEL
        d.box(xt(t - per / 2), 345, xt(t + per / 2) - xt(t - per / 2), 26, name, cell_style(c, 11))
        d.text(xt(t) - 10, 372, 20, 18, str(v), 12, "center", "#444444")
        # the sampling edge
        d.line([(xt(t), 132), (xt(t), 168)], wire_style("#2E7D32", 1, dashed=True))
    left = int("".join(map(str, vals[1:17])), 2)
    right = int("".join(map(str, vals[17:32] + vals[32:33])), 2)
    sl = left - 65536 if left & 0x8000 else left
    sr = right - 65536 if right & 0x8000 else right
    # the words
    xa, xb = xt(rises[1] - per / 2), xt(rises[16] + per / 2)
    d.box(xa, 400, xb - xa, 40, f"<b>left word</b>: {left:04x} = {sl:+d}", cell_style(YEL, 15))
    xa, xb = xt(rises[17] - per / 2), xt(rises[32] + per / 2)
    d.box(xa, 400, xb - xa, 40, f"<b>right word</b>: {right:04x} = {sr:+d}", cell_style(BLU, 15))
    # the one-BCLK delay
    d.num(xt(t_f0) - 15, 452, 1)
    d.line([(xt(t_f0), 255), (xt(t_f0), 450)], wire_style("#9033D6", 2, dashed=True))
    d.line([(xt(rises[0] + per / 2), 345), (xt(rises[0] + per / 2), 300)],
           wire_style("#9033D6", 2, dashed=True))
    d.text(xt(t_f0) + 4, 258, 120, 24, "<b>1 BCLK</b>", 13, color=PURPLE)
    t_r = [t for t, v in lr if v == 1 and t > t_f0][0]
    d.num(xt(t_r) - 15, 452, 2)
    d.line([(xt(t_r), 255), (xt(t_r), 450)], wire_style("#9033D6", 2, dashed=True))
    d.text(20, 500, 1660, 80,
           "<b>1</b> LRCK falls: the left word's time. Its MSB comes <b>one BCLK later</b>; the "
           "BCLK in between still carries the right word's last bit, R0. That delay is what makes "
           "it I2S. <b>2</b> LRCK rises: the right word, one BCLK later again. "
           "DIN and LRCK change when BCLK falls; the amplifier takes them when it rises "
           "(green), half a BCLK later. 16 bits a word, MSB first, two's complement.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 3. The sample rate from counting, and its rounding error
#--------------------------------------------------------------------------
def draw_divider():
    d = Drawing("lab14-divider", 1500, 690)
    d.banner("The sample rate from counting",
             "108 MHz is not a multiple of 48 kHz: the nearest whole divider leaves an error")
    # the chain
    chain = (("<b>clk</b><br>108 MHz", ORA), ("<b>÷ 70</b><br>BCLK flips every 35 clocks", YEL),
             ("<b>BCLK</b><br>1.543 MHz", ORA), ("<b>÷ 32</b><br>32 bits a frame", YEL),
             (f"<b>LRCK</b><br>{RATE:,.0f} Hz".replace(",", " "), GRN))
    for i, (t, c) in enumerate(chain):
        x = 40 + i * 290
        d.box(x, 120, 220, 80, t, box_style(c, 16))
        if i:
            d.line([(x - 70, 160), (x, 160)], wire_style(arrow=True))
    d.text(40, 215, 1420, 40, f"sample rate = 108 MHz / (64 × BCLK_HALF). For 48 000 Hz, "
           f"BCLK_HALF = 108 000 000 / 3 072 000 = <b>{CLK_HZ / 64 / 48000:.3f}</b>: not a whole "
           "number of clocks", 17)
    # the choices
    y0 = 280
    hdr = ("BCLK_HALF", "sample rate", "off 48 kHz", "in pitch", "")
    cw = (160, 200, 180, 180, 620)
    x = 40
    for w, h in zip(cw, hdr):
        d.box(x, y0, w, 40, f"<b>{h}</b>", cell_style(GRY, 15))
        x += w
    rows = []
    for half, note in ((34, "too fast"), (35, "<b>lab 14</b>: the nearest"), (36, "too slow"),
                       (70, "<b>eduSOC</b>: half the rate, twice the CPU clocks a sample")):
        rate = CLK_HZ / (64 * half)
        ref = 48000 if half < 60 else 24000
        rows.append((half, rate, (rate / ref - 1) * 100, cents(rate / ref), note,
                     GRN if half in (35, 70) else RED))
    for i, (half, rate, pc, ct, note, c) in enumerate(rows):
        y = y0 + 40 + i * 40
        cells = (str(half), f"{rate:,.2f} Hz".replace(",", " "), f"{pc:+.2f} %",
                 f"{ct:+.1f} cents", note)
        x = 40
        for w, t in zip(cw, cells):
            d.box(x, y, w, 40, t, cell_style(c, 15))
            x += w
    d.text(40, y0 + 205, 1340, 30, "(eduSOC's row against 24 000 Hz. A cent is 1/100 of a "
           "semitone; a trained ear hears 5 to 10.)", 14, color="#555555")
    # the cure
    d.box(40, 550, 690, 110, "<b>Live with it</b>: a source that knows the true rate is in tune. "
          "tone_source counts with 48\u00a0214.29 Hz (482\u00a0143 tenths). A sound made for 48 000 Hz "
          "plays 0.45 % fast: an hour of music ends 16 s early", box_style(GRN, 15))
    d.box(770, 550, 690, 110, "<b>Or make it exact</b>: an audio clock, 12.288 MHz = 256 × 48 kHz "
          "(a second PLL, as sound cards have), or a divider that counts 35 and 36 in turn, "
          "35.156 on average: Try it yourself", box_style(BLU, 15))
    d.save(OUT)


#--------------------------------------------------------------------------
# 4. The FIFO's level (from the bench)
#--------------------------------------------------------------------------
def draw_fifo():
    rows = read_csv("level.csv")  # t, level
    t0 = rows[0][0]
    span = 2.0e6  # ns: 2 ms
    rows = [r for r in rows if r[0] <= t0 + span]
    d = Drawing("lab14-fifo", 1600, 700)
    d.banner("The FIFO: filled in bursts, emptied on time",
             "from the bench: the level over 2 ms. A sample out every 20.7 µs; at 16, the source "
             "fills it again")
    x0, x1, yb, yt = 120, 1560, 560, 150  # level 0 at yb, 32 at yt
    xt = lambda t: x0 + (t - t0) * (x1 - x0) / span
    yl = lambda v: yb - v * (yb - yt) / 32
    for v, label in ((0, "0: empty, a click"), (16, "16: refill"), (32, "32: full")):
        d.line([(x0, yl(v)), (x1, yl(v))], wire_style("#999999", 1, dashed=True))
        d.text(10, yl(v) - 14, 108, 28, label, 13, "right")
    pts = []
    v = rows[0][1]
    pts.append((xt(t0), yl(v)))
    for t, nv in rows[1:]:
        pts.append((xt(t), yl(v)))
        pts.append((xt(t), yl(nv)))
        v = nv
    pts.append((x1, yl(v)))
    d.line(pts, wire_style("#9673A6", 3))
    d.text(x0 + 20, yl(10), 700, 40, "<b>the margin</b>: 16 samples, 332 µs before a click", 16,
           color="#555555")
    for ms in range(0, 3):
        x = xt(t0 + ms * 1e6)
        d.text(x - 40, yb + 8, 80, 24, f"{ms} ms", 14, "center")
    # notes
    burst = next(t for (t, a), (t2, b) in zip(rows, rows[1:]) if b > a)
    d.num(xt(burst) - 15, yl(33) - 34, 1)
    d.text(40, 600, 1520, 80,
           "<b>1</b> At 16 the source writes a sample a clock: 16 samples in 0.15 µs, a burst. "
           "Then each frame takes one, every 20.7 µs. The deadline: with 16 left, the writer has "
           "16 × 20.7 = 332 µs to come back. A CPU busy elsewhere for longer lets it run empty: "
           "a silent frame, a click (LED5).", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 5. The square wave in tune (from the bench)
#--------------------------------------------------------------------------
def draw_tone():
    rows = read_csv("tone.csv")  # n, left
    s = [int(r[1]) if r[1] < 32768 else int(r[1]) for r in rows]
    n = 1000
    s = s[:n]
    runs = []
    i = 0
    while i < n:
        j = i
        while j < n and s[j] == s[i]:
            j += 1
        runs.append((i, j - i, s[i]))
        i = j
    d = Drawing("lab14-tone", 1600, 640)
    d.banner("C4, 261.63 Hz, from whole samples",
             f"from the bench: a half period is {RATE:.2f} / (2 × 261.6) = 92.15 samples; "
             "the runs are 92 or 93")
    x0, x1, ym, amp = 60, 1560, 300, 120
    xn = lambda k: x0 + k * (x1 - x0) / n
    pts = []
    for k, v in enumerate(s):
        y = ym - amp * (1 if v > 0 else -1)
        if pts and pts[-1][1] != y:
            pts.append((xn(k), pts[-1][1]))
        pts.append((xn(k), y))
    pts.append((xn(n), pts[-1][1]))
    d.line([(x0, ym), (x1, ym)], wire_style("#999999", 1, dashed=True))
    d.line(pts, wire_style("#B85450", 3))
    d.text(x0, ym - amp - 40, 200, 30, f"+{max(s)}", 14)
    d.text(x0, ym + amp + 8, 200, 30, f"{min(s)}", 14)
    for k, (start, ln, v) in enumerate(runs):
        whole = start + ln < n  # the first run starts with the sound
        y = ym - amp - 34 if v > 0 else ym + amp + 6
        if whole:
            d.text(xn(start), y, xn(start + ln) - xn(start), 28, f"<b>{ln}</b>", 16, "center",
                   "#000000" if ln == 92 else PURPLE)
    d.text(x1 - 260, ym + amp + 40, 260, 30, f"{n} samples, {n / RATE * 1000:.2f} ms", 14,
           "right", "#555555")
    d.box(60, 490, 1490, 120,
          "Each sample, <b>acc += 2f</b> (5232, in tenths of a Hz). When acc reaches the rate "
          "<b>R</b> (482 143), the wave flips and R comes off acc: <b>the rest stays</b>. So the "
          "0.15 that a run of 92 misses piles up, and every 7th run or so is 93 (purple). On "
          "average 92.15: the note is in tune. A plain counter to 92 would play 262.0 Hz, 2.7 "
          "cents sharp; for C5, 46 instead of 46.07, 2.7 cents.", box_style(YEL, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 6. The speaker: how to wire it, and the power it gets
#--------------------------------------------------------------------------
# The MAX98357A data sheet: the DAC's full scale is 2.1 dBV, the gain 6 dB
# (GAIN_SLOT on VDD, as on the board): a full-scale sine is 2.54 V rms,
# 3.59 V peak. A square wave's power is peak^2 / R.
FS_PEAK = 10 ** ((2.1 + 6) / 20) * math.sqrt(2)


def watts(swing, ohms):
    return (FS_PEAK * swing / 32768) ** 2 / ohms


def fmt_w(w):
    return f"{w * 1000:.1f} mW" if w < 0.01 else (f"{w * 1000:.0f} mW" if w < 1 else f"{w:.1f} W")


def draw_speaker():
    d = Drawing("lab14-speaker", 1600, 690)
    d.banner("A speaker on the Tang Nano 20K: two wires, no amplifier to add",
             "the MAX98357A on the board is the amplifier: 5 V from USB-C, gain 6 dB")
    # the board
    d.box(40, 130, 620, 340, "",
          "rounded=1;arcSize=6;whiteSpace=wrap;html=1;fillColor=#1F2A38;strokeColor=#000000;"
          "strokeWidth=2;shadow=1;")
    d.text(60, 425, 400, 30, "<b>TANG NANO 20K</b>", 16, color="#FFFFFF")
    chip = "fontColor=#FFFFFF;"
    d.box(70, 190, 160, 170, "<b>GW2AR-18</b><br>FPGA", box_style(("#3A3A3A", "#000000"), 16, chip))
    d.box(380, 190, 170, 170, "<b>MAX98357A</b><br>I2S DAC +<br>class D amp",
          box_style(("#3A3A3A", "#000000"), 16, chip))
    for i, (name, p) in enumerate((("BCLK", 56), ("LRCK", 55), ("DIN", 54), ("PA_EN", 51))):
        y = 215 + i * 38
        d.line([(230, y), (380, y)], wire_style("#FFFFFF", 2, arrow=True))
        d.text(240, y - 22, 140, 20, f"{name} · pin {p}", 13, "center", "#FFFFFF")
    d.text(380, 368, 270, 50, "VDD, GAIN_SLOT: 5 V (USB)<br>PA_EN high: on, left channel",
           13, color="#FFD966")
    # the pads, J4
    for name, y in (("P", 230), ("N", 320)):
        d.line([(550, y), (600, y)], wire_style("#FFFFFF", 3))
        d.box(600, y - 18, 36, 36, f"<b>{name}</b>",
              "ellipse;whiteSpace=wrap;html=1;aspect=fixed;fillColor=#F5C242;"
              f"strokeColor=#8C6D00;strokeWidth=3;fontSize=15;{FONT}")
    d.text(560, 150, 100, 50, "<b>J4</b><br>\"SPK\"", 14, "center", "#FFD966")
    # the wires and the speaker
    d.line([(636, 230), (900, 230)], wire_style("#C00000", 4))
    d.line([(636, 320), (900, 320)], wire_style("#000000", 4))
    d.text(740, 200, 160, 25, "SPEAKER_P", 14, "center")
    d.text(740, 290, 160, 25, "SPEAKER_N", 14, "center")
    d.box(900, 215, 40, 120, "", "rounded=0;whiteSpace=wrap;html=1;fillColor=#808080;"
          "strokeColor=#404040;strokeWidth=2;")
    d.box(940, 175, 80, 200, "", "shape=trapezoid;perimeter=trapezoidPerimeter;direction=south;"
          "whiteSpace=wrap;html=1;fixedSize=1;size=45;fillColor=#BDBDBD;strokeColor=#404040;"
          "strokeWidth=2;")
    d.text(1025, 220, 70, 110, ")))", 44, "center", "#9673A6")
    d.box(880, 385, 220, 70, "<b>4 to 8 Ω</b><br>rated ≥ the power it gets", box_style(GRN, 16))
    # not to GND
    d.line([(735, 320), (735, 400)], wire_style("#C00000", 2, dashed=True))
    d.text(718, 342, 34, 34, "<b>✗</b>", 28, "center", "#C00000")
    d.box(680, 400, 110, 40, "<b>GND</b>", box_style(GRY, 15, "shadow=0;"))
    d.text(660, 470, 460, 30, "<b>Neither wire to GND</b>: the amp drives both ends", 15,
           "left", "#C00000")
    # what the amp gives, per S2 step
    x0, y0, cw, rh = 1150, 140, (100, 100, 100, 100), 40
    d.text(x0, y0 - 10, 400, 30, "<b>What the amp gives</b> (lab 14's square wave)", 15)
    heads = ("S2 step", "swing", "into 8 Ω", "into 4 Ω")
    rows = [(str(v), f"±{1024 << v}", 1024 << v) for v in range(4)]
    rows.append(("full scale", "±32767", 32767))
    y = y0 + 25
    x = x0
    for k, hd in enumerate(heads):
        d.box(x, y, cw[k], rh, f"<b>{hd}</b>", cell_style(GRY, 14))
        x += cw[k]
    for step, sw, a in rows:
        y += rh
        x = x0
        cells = (step, sw, watts(a, 8), watts(a, 4))
        for k, c in enumerate(cells):
            if k < 2:
                d.box(x, y, cw[k], rh, c, cell_style(GRY if k == 0 else YEL, 14))
            else:
                d.box(x, y, cw[k], rh, fmt_w(c), cell_style(GRN if c <= 0.5 else RED, 14))
            x += cw[k]
    d.text(x0, y + rh + 5, 400, 70, "green: fine for a <b>0.5\u00a0W</b> speaker; red: too much. "
           "Full scale into 4\u00a0Ω is the amp's limit.", 14)
    # the rules
    rules = (("4 to 8 Ω", "never below 4 Ω"),
             ("Rated power", "at least what the amp gives at your loudest level"),
             ("Two wires", "one to P, one to N; neither to GND"),
             ("No headphones", "on the pads: up to 3.6 V, far too loud"))
    for i, (h, t) in enumerate(rules):
        x = 40 + i * 385
        d.num(x, 550, i + 1)
        d.box(x + 40, 530, 330, 70, f"<b>{h}</b><br>{t}", box_style(YEL, 15))
    d.text(40, 615, 1520, 50,
           "Tang Nano 20K schematic v3923, AUDIO sheet: VDD and GAIN_SLOT on +5 V, OUTP/OUTN to "
           "J4. MAX98357A data sheet: full scale 2.1 dBV + 6 dB gain = 2.54 V rms sine, 3.6 V "
           "peak; a square wave's power: peak² / R.", 13, color="#555555")
    d.save(OUT)


if __name__ == "__main__":
    draw_blocks()
    draw_frame()
    draw_divider()
    draw_fifo()
    draw_tone()
    draw_speaker()
