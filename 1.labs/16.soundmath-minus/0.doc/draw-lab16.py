#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 16, as draw.io files (lab16-*.drawio). Four come from
# the benches' traces (TRACE=1 bash 2.sim/run-sim.sh): the response
# (response.csv), the noise (noise.csv), the voices and the cutoff
# (voices.csv, notes.csv). The bonus's, lab16-timing, from the numbers of
# Gowin's timing reports (below, TIMING_*): it needs no trace.
#
#   python3 0.doc/draw-lab16.py [trace_dir] [out_dir]
#   python3 0.doc/draw-lab16.py --timing [out_dir]    # lab16-timing only
#
# trace_dir: default 2.sim/output; out_dir: default 0.doc. Then export
# each to PNG with draw.io (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import csv
import html
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ONLY_TIMING = len(sys.argv) > 1 and sys.argv[1] == "--timing"
TRACE = (sys.argv[1] if len(sys.argv) > 1 and not ONLY_TIMING
         else os.path.join(HERE, "..", "2.sim", "output"))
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


RATE = 108e6 / (64 * 70)  # 24 107.14 Hz


def rows_of(name):
    with open(os.path.join(TRACE, name)) as f:
        return [[int(c) for c in r] for r in csv.reader(f) if r and r[0].lstrip("-").isdigit()]


def plot(d, x0, y0, w, h, ys, lo, hi, color="#B85450", width=2):
    """ys as a line in the box x0, y0, w, h; lo..hi the value range"""
    n = len(ys)
    pts = [(x0 + w * i / (n - 1), y0 + h * (hi - v) / (hi - lo)) for i, v in enumerate(ys)]
    d.line(pts, wire_style(color, width))


def frame(d, x0, y0, w, h, zero=True):
    d.box(x0, y0, w, h, "", "rounded=0;whiteSpace=wrap;html=1;fillColor=#FFFFFF;"
          "strokeColor=#BBBBBB;strokeWidth=1;")
    if zero:
        d.line([(x0, y0 + h / 2), (x0 + w, y0 + h / 2)], wire_style("#BBBBBB", 1, dashed=True))




def poly(d, pts, color, width=2, dashed=False):
    """pts thinned to one a pixel or so, as a line"""
    keep, last = [], None
    for p in pts:
        px = round(p[0])
        if px != last:
            keep.append(p)
            last = px
    d.line(keep, wire_style(color, width, dashed=dashed))


#--------------------------------------------------------------------------
# 1. The chip, block by block
#--------------------------------------------------------------------------
def draw_blocks():
    d = Drawing("lab16-blocks", 1700, 820)
    d.banner("lab_16: subtractive synthesis",
             "lab 15's voices, plus noise, one voice steering the next, and a filter that "
             "takes away")
    fx0, fx1, fy0, fy1 = 190, 1330, 110, 680
    d.box(fx0, fy0, fx1 - fx0, fy1 - fy0, "",
          "rounded=0;whiteSpace=wrap;html=1;fillColor=#FEFCEF;strokeColor=#000000;strokeWidth=2;")
    d.text(fx0 + 20, fy1 - 36, 700, 30, "<b>GW2AR-18 FPGA</b>: one clock, 108 MHz, to every "
           "block", 15, color="#555555")
    d.box(20, 130, 120, 60, "<b>27 MHz</b><br>oscillator", box_style(GRN, 15))
    d.pin(150, 140, 4)
    d.box(220, 125, 250, 70, "<b>fpga_pll</b><br>27 MHz × 4 = 108 MHz", box_style(ORA, 15))
    d.line([(140, 160), (150, 160)], wire_style(arrow=True))
    d.line([(190, 160), (220, 160)], wire_style(arrow=True))
    for i, (s, p, what) in enumerate((("S1", 88, "the filter's mode"), ("S2", 87, "the peak"))):
        y = 250 + i * 100
        d.text(20, y - 5, 125, 50, f"<b>{s}</b>: {what}", 15)
        d.pin(150, y, p)
        d.box(220, y - 10, 180, 60, "<b>button_press</b>", box_style(GRN, 14))
        d.line([(190, y + 20), (220, y + 20)], wire_style(arrow=True))
    d.box(220, 450, 250, 170,
          "<b>sid_player</b><br>in the CPU's place<br><br>the tune, then 4 bars SID style; "
          "the cutoff swept up and down, a step a sample", box_style(YEL, 14))
    d.line([(470, 500), (520, 500)], wire_style(arrow=True), "play")
    # the voices
    d.box(520, 130, 380, 490, "", box_style(LAV, 14, "verticalAlign=top;"))
    d.text(535, 135, 360, 30, "<b>synth_voices</b> (lab 15), SUBTRACTIVE", 15)
    d.box(540, 175, 340, 55, "<b>phase += step</b>, 4 voices in turn<br>square, saw, "
          "triangle, pulse, sine", box_style(YEL, 13))
    d.box(540, 245, 160, 70, "<b>noise</b><br>an LFSR each,<br>23 bits", box_style(BLU, 13))
    d.box(720, 245, 160, 70, "<b>sync, ring</b><br>the voice before<br>steers", box_style(BLU, 13))
    d.box(540, 330, 340, 55, "<b>× envelope</b> (ADSR) <b>× level</b>", box_style(YEL, 13))
    d.box(540, 400, 160, 70, "<b>dry</b><br>+ the voices<br>not filtered", box_style(YEL, 13))
    d.box(720, 400, 160, 70, "<b>wet</b><br>+ the voices<br>with <i>filt</i>", box_style(YEL, 13))
    d.box(540, 540, 340, 60, "<b>+ mix</b>: dry + filtered,<br>clipped to ±32767", box_style(YEL, 13))
    d.line([(710, 230), (710, 245)], wire_style(arrow=True))
    d.line([(620, 315), (620, 330)], wire_style(arrow=True))
    d.line([(800, 315), (800, 330)], wire_style(arrow=True))
    d.line([(620, 385), (620, 400)], wire_style(arrow=True))
    d.line([(800, 385), (800, 400)], wire_style(arrow=True))
    d.line([(620, 470), (620, 540)], wire_style(arrow=True))
    # the filter
    d.box(950, 300, 360, 220, "<b>synth_filter</b><br><br>one-pole low-pass<br>"
          "state-variable filter: low, band, high<br>one multiplier, 4 products a sample<br>"
          "cutoff and damping kept stable", box_style(LAV, 14))
    d.line([(880, 435), (920, 435), (920, 400), (950, 400)], wire_style(arrow=True), "x")
    d.line([(950, 480), (920, 480), (920, 570), (880, 570)], wire_style(arrow=True), "y")
    d.line([(345, 450), (345, 425), (505, 425), (505, 116), (1130, 116), (1130, 300)],
           wire_style("#D79B00", 2, arrow=True))
    d.line([(400, 370), (485, 370), (485, 121), (1170, 121), (1170, 300)],
           wire_style("#D79B00", 2, arrow=True))
    d.line([(400, 270), (475, 270), (475, 126), (1210, 126), (1210, 300)],
           wire_style("#D79B00", 2, arrow=True))
    d.text(920, 240, 200, 50, "cutoff (the player),<br>mode, damping (S1, S2)", 13,
           "right", "#D79B00")
    # the FIFO and the I2S master
    d.box(1110, 560, 200, 100, "<b>i2s_master</b> (lab 14)<br>FIFO 32 samples<br>24 107 Hz",
          box_style(LAV, 14))
    d.line([(880, 585), (930, 585), (930, 640), (1110, 640)], wire_style(arrow=True), "sample")
    for k, (name, p) in enumerate((("BCLK", 56), ("LRCK", 55), ("DIN", 54), ("PA_EN", 51))):
        y = 140 + k * 45
        d.pin(1350, y, p)
        d.text(1395, y + 8, 70, 24, name, 13)
    d.line([(1310, 610), (1320, 610), (1320, 160), (1350, 160)], wire_style(arrow=True))
    d.box(1470, 130, 120, 180, "<b>MAX98357A</b><br>3 W class D", box_style(DARK, 15,
                                                                           "fontColor=#FFFFFF;"))
    d.box(1610, 180, 70, 80, "speaker", box_style(GRY, 13))
    d.text(1350, 330, 330, 140, "<b>LED0-3</b>: the mode's bits (high, band, low, one-pole)"
           "<br><b>LED4</b>: the peak (Q 8)<br><b>LED5</b>: a click (the FIFO ran empty)", 13)
    d.box(20, 700, 1660, 100,
          "<b>In eduSOC</b> the CPU is the player: <b>csr.synth</b> gains noise (wave 6), "
          "<b>ring</b>, <b>sync</b> and <b>filt</b> bits in shape, and a <b>filter</b> "
          "register: cutoff, damping, mode. <b>synth_audio</b> holds the same voices and "
          "filter. <b>sid.c</b> plays this tune and sweeps the cutoff once a millisecond: a "
          "register write. <b>synth_clocks.c</b> measures the filter in software, "
          "<b>svf_step</b>, against that write.", box_style(GRN, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 2. The filters, and their limits
#--------------------------------------------------------------------------
def draw_svf():
    d = Drawing("lab16-svf", 1640, 940)
    d.banner("The state-variable filter: two integrators in a loop",
             "low-, band- and high-pass at once, from one multiplier; stable inside its limits")
    # the signal flow
    y = 230
    d.text(30, y - 15, 60, 30, "<b>x</b>", 18)
    d.box(90, y - 30, 60, 60, "<b>+</b>", "ellipse;whiteSpace=wrap;html=1;fillColor=#FFFFFF;"
          f"strokeColor=#000000;strokeWidth=2;fontSize=22;{FONT}")
    d.line([(60, y), (90, y)], wire_style(arrow=True))
    d.box(210, y - 30, 90, 60, "<b>× f</b>", box_style(YEL, 18))
    d.box(360, y - 40, 170, 80, "<b>band</b><br>+= f × high", box_style(BLU, 16))
    d.box(590, y - 30, 90, 60, "<b>× f</b>", box_style(YEL, 18))
    d.box(740, y - 40, 170, 80, "<b>low</b><br>+= f × band", box_style(BLU, 16))
    d.line([(150, y), (210, y)], wire_style(arrow=True), "high")
    d.line([(300, y), (360, y)], wire_style(arrow=True))
    d.line([(530, y), (590, y)], wire_style(arrow=True))
    d.line([(680, y), (740, y)], wire_style(arrow=True))
    d.line([(910, y), (980, y)], wire_style(arrow=True))
    d.text(985, y - 15, 120, 30, "<b>low</b>", 18, color="#6C8EBF")
    d.line([(560, y), (560, y - 90), (980, y - 90)], wire_style(arrow=True))
    d.text(985, y - 105, 120, 30, "<b>band</b>", 18, color="#6C8EBF")
    d.line([(180, y), (180, y + 120), (980, y + 120)], wire_style(arrow=True))
    d.text(985, y + 105, 120, 30, "<b>high</b>", 18, color="#6C8EBF")
    d.box(400, y + 55, 90, 50, "<b>× q</b>", box_style(YEL, 18))
    d.line([(560, y), (560, y + 80), (490, y + 80)], wire_style(arrow=True))
    d.line([(400, y + 80), (120, y + 80), (120, y + 30)], wire_style(arrow=True))
    d.line([(940, y), (940, y + 160), (100, y + 160), (100, y + 26)], wire_style(arrow=True))
    d.text(124, y + 34, 30, 30, "<b>−</b>", 22)
    d.text(76, y + 34, 30, 30, "<b>−</b>", 22)
    d.text(1110, 130, 500, 250,
           "<b>The equations</b>, a sample:<br>"
           "&nbsp;&nbsp;low &nbsp;+= f × band<br>"
           "&nbsp;&nbsp;high = x − low − q × band<br>"
           "&nbsp;&nbsp;band += f × high<br>"
           "f = 2 sin(π fc / rate), q = 1/Q.<br>"
           "The one-pole beside it: lp1 += a × (x − lp1).<br>"
           "The mode adds the outputs it picks: low + high is a notch.", 16)
    # the schedule
    sched = [("S_LP1", "lp1 += a × (x − lp1)"), ("S_LOW", "low += f × band"),
             ("S_DAMP", "high = (x − low) − q × band"), ("S_BAND", "band += f × high"),
             ("S_ADD1-3", "out = the mode's outputs, one add a clock"), ("S_OUT", "y = out, clipped")]
    d.text(30, 450, 700, 30, "<b>One multiplier, used four times a sample</b> (3 clocks a "
           "product: operands, multiply, add)", 16)
    for k, (s, what) in enumerate(sched):
        d.box(30 + k * 175, 490, 165, 80, f"<b>{s}</b><br>{what}",
              box_style(YEL if k < 4 else GRN, 13))
    d.text(30, 580, 1050, 60, "17 clocks of the 4480 a sample. The states hold a sample "
           "× 16 (4 bits below it) with room for 16 × a full sample: the peak of Q 16. "
           "A state that would go past saturates; it never wraps.", 15, color="#333333")
    # stability: the f, q plane
    x0, y0, w, h = 1130, 430, 460, 420
    frame(d, x0, y0, w, h, zero=False)
    fmax, qmax = 2.0, 2.0
    def pt(q, f):
        return (x0 + w * q / qmax, y0 + h - h * f / fmax)
    curve = [pt(q, math.sqrt(q * q + 4) - q) for q in np.linspace(0, qmax, 80)]
    poly(d, curve, "#B85450", 3)
    a, b = pt(1 / 16, 0.875), pt(1.5, 0)
    d.box(a[0], a[1], b[0] - a[0], b[1] - a[1], "", "rounded=0;html=1;fillColor=#D5E8D4;"
          "strokeColor=#82B366;strokeWidth=2;opacity=70;")
    d.text(a[0] + 60, a[1] + 110, 280, 60, "<b>the limits</b><br>f ≤ 0.875, 1/16 ≤ q ≤ 1.5",
           15, color="#2E7D32")
    d.text(x0 + 200, y0 + 20, 250, 60, "f² + 2fq = 4:<br>past it, unstable", 15,
           color="#B85450")
    d.line([(x0, y0), (x0, y0 + h)], wire_style("#B85450", 3))
    d.text(x0 + 8, y0 + 40, 120, 80, "q = 0:<br>rings<br>forever", 14, color="#B85450")
    for q in (0.5, 1.0, 1.5, 2.0):
        d.text(pt(q, 0)[0] - 20, y0 + h + 4, 40, 22, f"{q:g}", 13, "center", "#555555")
    for f in (0.5, 1.0, 1.5, 2.0):
        d.text(x0 - 45, pt(0, f)[1] - 11, 40, 22, f"{f:g}", 13, "right", "#555555")
    d.text(x0 + w / 2 - 100, y0 + h + 26, 200, 24, "q = 1/Q (damping / 128)", 14, "center")
    d.text(x0 - 80, y0 - 30, 200, 24, "f (cutoff / 2<sup>16</sup>)", 14)
    d.text(30, 640, 1050, 200,
           "<b>Why limits.</b> The loop feeds band back to itself through f twice; q damps "
           "it. The poles of the loop sit inside the unit circle while q > 0 and f² + 2fq "
           "< 4. At q = 0 nothing damps: a click rings forever, a sine oscillator, not a "
           "filter. Past the red curve the ringing grows each sample until the states "
           "saturate. So the filter takes the CPU's numbers inside the green box: a cutoff up "
           "to f = 0.875 (3474 Hz at 24 107 Hz), a damping from q = 1/16 (Q 16, a peak of 24 "
           "dB) to 1.5. There f² + 2fq ≤ 3.39. The bench asks for damping 0 and cutoff 65535; "
           "the filter stays stable.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 3. The response, measured
#--------------------------------------------------------------------------
def draw_response():
    d = Drawing("lab16-response", 1640, 840)
    d.banner("The filter's response, measured",
             "tb_filter: a sine at each frequency through the RTL, its gain against the "
             "equations' (dashed); fc 1000 Hz")
    with open(os.path.join(TRACE, "response.csv")) as f:
        rows = [r for r in csv.DictReader(f)]
    cols = [("lp1", "#D79B00", "one-pole"), ("low", "#6C8EBF", "low-pass"),
            ("band", "#82B366", "band-pass"), ("high", "#B85450", "high-pass")]
    lo_db, hi_db = -48.0, 24.0
    for k, (q, title) in enumerate((("181", "Q 0.7 (damping 181)"), ("16", "Q 8 (damping 16)"))):
        x0, y0, w, h = 90 + k * 780, 140, 700, 460
        frame(d, x0, y0, w, h, zero=False)
        d.text(x0 + 10, y0 + 6, 500, 26, f"<b>{title}</b>", 16)
        rs = [r for r in rows if r["q"] == q]
        f_lo, f_hi = math.log10(40), math.log10(13000)
        def px(hz):
            return x0 + w * (math.log10(hz) - f_lo) / (f_hi - f_lo)
        def py(g):
            v = 20 * math.log10(max(g, 1e-6))
            v = min(max(v, lo_db), hi_db)
            return y0 + h * (hi_db - v) / (hi_db - lo_db)
        for dbv in range(-40, 25, 20):
            d.line([(x0, py(10 ** (dbv / 20))), (x0 + w, py(10 ** (dbv / 20)))],
                   wire_style("#DDDDDD", 1, dashed=True))
            d.text(x0 - 70, py(10 ** (dbv / 20)) - 11, 65, 22, f"{dbv} dB", 13, "right", "#555555")
        for hz in (100, 1000, 10000):
            d.line([(px(hz), y0), (px(hz), y0 + h)], wire_style("#DDDDDD", 1, dashed=True))
            d.text(px(hz) - 40, y0 + h + 4, 80, 22, f"{hz:g} Hz", 13, "center", "#555555")
        for name, color, _ in cols:
            if q == "16" and name == "lp1":
                continue
            poly(d, [(px(float(r["hz"])), py(float(r[name + "_a"]))) for r in rs], color, 1,
                 dashed=True)
            for r in rs:
                d.box(px(float(r["hz"])) - 3, py(float(r[name])) - 3, 6, 6, "",
                      f"ellipse;html=1;fillColor={color};strokeColor={color};")
    for i, (_, color, label) in enumerate(cols):
        d.text(90 + i * 200, 630, 190, 26, f"<b>● {label}</b>", 15, color=color)
    d.box(90, 680, 700, 130,
          "<b>Q 0.7</b>: no peak. The low-pass falls 12 dB an octave above 1 kHz, the "
          "one-pole 6 dB; the high-pass is its mirror, the band-pass falls 6 dB an octave "
          "both ways. At the cutoff each SVF output is −3 dB. Near half the rate (12 kHz) "
          "the digital filter parts from the analog one: the low-pass levels off at −34 dB, "
          "the high-pass rises 2 dB.",
          box_style(BLU, 15))
    d.box(870, 680, 700, 130,
          "<b>Q 8</b>: a peak of 8 × (18 dB) at the cutoff, in the low-, band- and "
          "high-pass alike. A saw played through it rings at the cutoff: sweep the cutoff "
          "and the ringing moves, the \"wah\". Measured and computed agree within 0.01 dB "
          "at the points the bench checks.", box_style(LAV, 15))
    d.save(OUT)


#--------------------------------------------------------------------------
# 4. Noise, ring modulation, hard sync
#--------------------------------------------------------------------------
def draw_steer():
    d = Drawing("lab16-steer", 1640, 1000)
    d.banner("Noise, and one voice steering another",
             "an LFSR for the hi-hat; hard sync and ring modulation, from the chip's own voices "
             "(tb_lab_16)")
    # the LFSR
    x0, y0, cw = 60, 140, 46
    for b in range(23):
        k = 22 - b
        tap = k in (22, 17)
        out = k in (20, 18, 14, 11, 9, 5, 2, 0)
        c = RED if tap else (GRN if out else GRY)
        d.box(x0 + b * cw, y0, cw, 46, f"{k}", cell_style(c, 13))
    d.text(x0, y0 - 30, 900, 26, "<b>the LFSR</b>, 23 bits, shifts left; bit 22 xor bit 17 "
           "comes in at bit 0", 15)
    xa, xb = x0 + 0 * cw + cw / 2, x0 + 5 * cw + cw / 2
    d.line([(xa, y0 + 46), (xa, y0 + 80)], wire_style("#B85450", 2))
    d.line([(xb, y0 + 46), (xb, y0 + 80)], wire_style("#B85450", 2))
    d.box(x0 + 23 * cw + 20, y0 + 62, 40, 36, "<b>⊕</b>", "ellipse;html=1;fillColor=#FFFFFF;"
          f"strokeColor=#B85450;strokeWidth=2;fontSize=18;{FONT}")
    d.line([(xa, y0 + 80), (x0 + 23 * cw + 20, y0 + 80)], wire_style("#B85450", 2))
    d.line([(x0 + 23 * cw + 40, y0 + 62), (x0 + 23 * cw + 40, y0 + 23),
            (x0 + 23 * cw, y0 + 23)], wire_style("#B85450", 2, arrow=True))
    d.text(x0, y0 + 100, 1100, 50, "<b>green</b>: the 8 bits the sample takes, spread out as "
           "the SID's (neighbors would repeat a step later); 2<sup>23</sup> − 1 = 8 388 607 "
           "states before it repeats (tb_noise counts them)", 14)
    rows = rows_of("noise.csv")[:400]
    xs0, ys0, w, h = 1190, 120, 400, 150
    frame(d, xs0, ys0, w, h)
    plot(d, xs0, ys0, w, h, [r[1] for r in rows], -32768, 32767, "#6C8EBF", 1)
    d.text(xs0, ys0 + h + 2, 400, 24, "400 noise samples, from the seed", 13, color="#555555")
    # ring and sync, from the chip
    v = rows_of("voices.csv")
    notes = rows_of("notes.csv")
    # the first bar: voice 2's first note (sync)
    s0 = next(r[0] for r in notes if r[1] == 3) + 200
    seg = [r for r in v if s0 <= r[0] < s0 + 700]
    traces = [(2, "voice 1: the bass, a pulse, A2 (110 Hz): the master", "#D79B00"),
              (3, "voice 2: a saw set to C4, hard-synced: it starts again with each of "
                  "the bass's periods", "#6C8EBF"),
              (4, "voice 3: a triangle at C5, ring-modulated: its sign flips while voice 2 is "
                  "in its upper half", "#B85450")]
    y = 330
    for col, label, color in traces:
        ys = [r[col] for r in seg]
        m = max(1, max(abs(t) for t in ys))
        frame(d, 60, y, 1530, 150)
        plot(d, 60, y, 1530, 150, ys, -m * 1.1, m * 1.1, color, 2)
        d.text(70, y + 2, 1400, 24, f"<b>{label}</b>", 14, color=color,
               extra="labelBackgroundColor=#FFFFFF;")
        y += 170
    # the master's periods: where the bass's pulse goes high (its phase wraps)
    for k in range(1, len(seg)):
        if seg[k - 1][2] <= 0 < seg[k][2]:
            xk = 60 + 1530 * k / (len(seg) - 1)
            d.line([(xk, 330), (xk, 810)], wire_style("#D79B00", 1, dashed=True))
    d.text(60, 830, 1530, 150,
           "700 samples of the first bar (29 ms), each voice's part as the chip adds it. "
           "<b>Hard sync</b> (dashed: the bass's periods): the saw runs at its own pitch, but "
           "starts again with each of the bass's periods, so the pair sounds at the bass's "
           "pitch with the saw's color; move the saw's step and the color changes, not the "
           "note. <b>Ring modulation</b>: the triangle times ±1, the sign of the voice "
           "before. The sum and difference of the two pitches come out: a bell, a robot. "
           "Voice v follows voice v − 1, voice 0 follows voice 3, as the SID's.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 5. The wah: the cutoff swept under the tune
#--------------------------------------------------------------------------
def draw_wah():
    d = Drawing("lab16-wah", 1640, 900)
    d.banner("The wah: a cutoff that moves while a note holds",
             "the tune's saw, into the filter and out, from tb_lab_16; the player moves the "
             "cutoff a step each sample")
    v = rows_of("voices.csv")
    # the cutoff over the whole bench
    x0, y0, w, h = 90, 130, 1500, 170
    frame(d, x0, y0, w, h, zero=False)
    cuts = [r[7] for r in v]
    top = 45000
    poly(d, [(x0 + w * i / (len(cuts) - 1), y0 + h * (top - c) / top)
             for i, c in enumerate(cuts)], "#D79B00", 2)
    for f in (min(cuts), max(cuts)):
        hz = RATE * math.asin(f / 65536 / 2) / math.pi
        yy = y0 + h * (top - f) / top
        d.text(x0 - 85, yy - 11, 80, 22, f"{hz:.0f} Hz", 13, "right", "#555555")
    d.text(x0 + 10, y0 + 4, 1000, 24, f"<b>the cutoff</b> over the bench's {len(v)} samples "
           f"({len(v) / RATE:.1f} s): up and down, under the tune and the bars", 14,
           color="#D79B00")

    # two moments of the lead (voice 0): the cutoff low, then high
    def loud(i):
        return min(abs(r[1]) for r in v[i:i + 300] if r[1] != 0) if any(
            r[1] != 0 for r in v[i:i + 300]) else 0
    lead = [i for i in range(0, len(v) - 300, 50)
            if max(abs(r[1]) for r in v[i:i + 300]) > 12000
            and sum(1 for r in v[i:i + 300] if r[1] == 0) < 5
            and all(r[2] == 0 and r[3] == 0 and r[4] == 0 for r in v[i:i + 300])]
    lo_i = min(lead, key=lambda i: v[i][7])
    hi_i = max(lead, key=lambda i: v[i][7])
    for k, (i, what) in enumerate(((lo_i, "low"), (hi_i, "high"))):
        xb = 90 + k * 770
        seg = v[i:i + 300]
        hz = RATE * math.asin(v[i + 150][7] / 65536 / 2) / math.pi
        frame(d, xb, 360, 730, 300)
        m = max(1, max(abs(r[5]) for r in seg), max(abs(r[6]) for r in seg))
        plot(d, xb, 360, 730, 300, [r[5] for r in seg], -m * 1.1, m * 1.1, "#BBBBBB", 2)
        plot(d, xb, 360, 730, 300, [r[6] for r in seg], -m * 1.1, m * 1.1, "#9033D6", 3)
        d.text(xb + 10, 364, 700, 26, f"<b>cutoff {what}: {hz:.0f} Hz</b>, 300 samples from "
               f"sample {i}", 15, extra="labelBackgroundColor=#FFFFFF;")
    d.text(90, 670, 900, 26, "<b>grey</b>: the saw into the filter; <b>purple</b>: out of it "
           "(low-pass, Q 1.4)", 14)
    d.box(90, 720, 1500, 150,
          "With the cutoff low, the low-pass takes away the saw's harmonics: nearly a sine, "
          "dark and soft. With it high, most harmonics pass: the saw's edge comes back, "
          "bright. Moving the cutoff while the note holds is the sound of a wah pedal, and of "
          "every synth bass since the Minimoog. The saw's own pitch does not move (0.00 cents "
          "at the filter's input); the pitch heard bends by up to 23 cents while the cutoff "
          "crosses the note, as the filter's phase there moves with it.", box_style(YEL, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 6. The bonus: the critical path, before and after the pipeline register.
# Gowin EDA 1.9.12.04, the timing reports (impl/pnr/*_tr_content.html),
# Path1 and the env path: each step's delay in ns, in order. "L": logic (a
# LUT, the carry chain, the flop's clock to Q), "R": routing
#--------------------------------------------------------------------------
TIMING_PERIOD = 9.259  # 108 MHz
TIMING_BEFORE = [  # lab_16: e.dec -> vs[0].level, slack 0.027
    ("L", 0.232, "clock to Q"), ("R", 1.011, ""), ("L", 1.218, "compare: 22-bit carry chain"),
    ("R", 0.883, ""), ("L", 0.517, "stage"), ("R", 0.904, ""), ("L", 0.517, "level"),
    ("R", 0.889, "fanout 22"), ("L", 0.570, ""), ("R", 0.172, ""), ("L", 0.517, "voice v"),
    ("R", 1.767, "to vs[0]")]
TIMING_AFTER = [  # lab_16_bonus: e.dec -> picked_r.level, slack 1.723
    ("L", 0.232, "clock to Q"), ("R", 0.673, ""), ("L", 1.218, "compare: 22-bit carry chain"),
    ("R", 0.640, ""), ("L", 0.371, "stage"), ("R", 0.908, ""), ("L", 0.555, "level"),
    ("R", 0.422, ""), ("L", 0.453, ""), ("R", 0.909, ""), ("L", 0.549, ""), ("R", 0.001, ""),
    ("L", 0.570, "")]
TIMING_NEXT = [  # lab_16_bonus, Path1: step -> vs[3].left (its enable), slack 1.632
    ("L", 0.232, "clock to Q"), ("R", 0.709, ""), ("L", 0.517, "step"), ("R", 1.218, ""),
    ("L", 0.462, "voice 3"), ("R", 4.454, "the enable: fanout 106")]


def draw_timing():
    d = Drawing("lab16-timing", 1700, 900)
    d.banner("Bonus: timing closure, one pipeline register",
             "lab 16's critical path, from Gowin's timing report: before and after")
    x0, ns = 200, 130.0  # the time axis: 130 px a ns
    x_end = x0 + TIMING_PERIOD * ns

    def bar(y, steps, title, slack):
        d.text(20, y, 175, 44, title, 14, "right")
        t, k = 0.0, 0
        for kind, dt, what in steps:
            c = YEL if kind == "L" else BLU
            d.box(x0 + t * ns, y, dt * ns, 44, "", cell_style(c, 12))
            if what:  # the labels on two rows, so that short steps keep theirs
                d.text(x0 + t * ns, y + 46 + 18 * (k % 2), 190, 20, what, 12, "left", "#555555")
                k += 1
            t += dt
        d.text(x0 + max(t, TIMING_PERIOD) * ns + 10, y + 2, 260, 40,
               f"<b>{t:.2f} ns</b>, slack <b>{slack:.2f}</b>", 15)
        return t

    def period(y0, y1):
        d.line([(x_end, y0), (x_end, y1)], wire_style("#B85450", 3, dashed=True))
        d.text(x_end - 260, y0 - 26, 255, 24, "the clock: 9.26 ns (108 MHz)", 13, "right",
               "#B85450")

    def flop(x, y, name, c=GRN):
        d.box(x, y, 120, 60, f"<b>flop</b><br>{name}", box_style(c, 13))

    def logic(x, y, w, text):
        d.box(x, y, w, 60, text, box_style(YEL, 13))

    def arrow(xa, xb, y):
        d.line([(xa, y), (xb, y)], wire_style(arrow=True))

    # before: one long path
    d.text(20, 105, 1660, 30, "<b>lab_16</b>: env_pick and the write-back in one clock. "
           "Fmax <b>108.3 MHz</b>: 0.3 MHz to spare", 17)
    y = 145
    flop(20, y, "e<br>(env_prep)")
    logic(185, y, 250, "<b>compare</b><br>dec &gt; sus: a carry chain")
    logic(480, y, 250, "<b>env_pick</b><br>the stage, the level")
    logic(775, y, 250, "<b>write-back</b><br>to voice v of 4")
    flop(1070, y, "vs[v]<br>(the voice)")
    for xa, xb in ((140, 185), (435, 480), (730, 775), (1025, 1070)):
        arrow(xa, xb, y + 30)
    period(250, 320)
    bar(255, TIMING_BEFORE, "data path", 0.027)
    d.text(1260, 145, 420, 60, "<b>61% routing</b>: 5.63 ns of wires,<br>3.34 ns of logic, "
           "9 levels", 14, color="#6C8EBF")

    # after: cut in two
    d.text(20, 360, 1660, 30, "<b>lab_16_bonus</b>: a pipeline register, picked_r, after "
           "env_pick; the write-back a clock later (S_KEEP). Fmax <b>131.1 MHz</b>", 17)
    y = 400
    flop(20, y, "e<br>(env_prep)")
    logic(185, y, 250, "<b>compare</b><br>dec &gt; sus: a carry chain")
    logic(480, y, 250, "<b>env_pick</b><br>the stage, the level")
    flop(775, y, "<b>picked_r</b><br>new", ORA)
    logic(940, y, 200, "<b>write-back</b><br>to voice v of 4")
    flop(1185, y, "vs[v]<br>(the voice)")
    for xa, xb in ((140, 185), (435, 480), (730, 775), (895, 940), (1140, 1185)):
        arrow(xa, xb, y + 30)
    d.text(1320, 400, 360, 60, "clock 1: S_PICK<br>clock 2: S_KEEP", 14, color="#D79B00")
    period(505, 680)
    bar(510, TIMING_AFTER, "e to picked_r", 1.723)
    bar(600, TIMING_NEXT, "the new worst:<br>step to vs[3]", 1.632)

    # the key
    d.box(200, 705, 30, 22, "", cell_style(YEL, 12))
    d.text(236, 703, 300, 26, "logic: LUTs, the carry chain, a flop", 14)
    d.box(560, 705, 30, 22, "", cell_style(BLU, 12))
    d.text(596, 703, 400, 26, "routing: the wires between them", 14)

    d.box(20, 760, 1660, 120,
          "<b>Slack</b> = the clock period minus the path's delay. Above 0: timing met. The "
          "pipeline register splits the long path in two, each a clock long. The envelope's "
          "path shrinks from 9.20 ns to 7.50 ns, and the slack grows from 0.03 to 1.72 ns. "
          "Now another path is the worst: the step register enables all 106 bits of voice "
          "3's state, a wire of 4.45 ns. Fmax 108.3 to 131.1 MHz. The cost: 73 flops, and one "
          "clock more a voice: 4 of the 4480 clocks of a sample. The sound does not change.",
          box_style(YEL, 16))
    d.save(OUT)


if __name__ == "__main__":
    draw_timing()
    if not ONLY_TIMING:
        draw_blocks()
        draw_svf()
        draw_response()
        draw_steer()
        draw_wah()
