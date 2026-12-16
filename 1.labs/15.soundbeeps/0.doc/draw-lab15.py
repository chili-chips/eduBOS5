#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 15, as draw.io files (lab15-*.drawio). Three come
# from the bench: the sines against the true one (sine.csv), the notes and
# samples of the tune (notes.csv, samples.csv), from TRACE=1 bash
# 2.sim/run-sim.sh; the spectrum from lab 08's song 1 (its .wav file).
#
#   python3 0.doc/draw-lab15.py [trace_dir] [out_dir]
#
# trace_dir: default 2.sim/output; out_dir: default 0.doc. Then export
# each to PNG with draw.io (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import csv
import html
import math
import os
import sys
import wave as wavefile

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
TRACE = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "2.sim", "output")
OUT = sys.argv[2] if len(sys.argv) > 2 else HERE
LAB8_WAV = os.path.join(HERE, "..", "..", "08.TetriSaraj-Bare",
                        "TetriSaraj-song-1-sto-cu-majko-sa-ovim-junakom.wav")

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
WAVES = ["square", "saw", "triangle", "pulse", "sine (table)", "sine (CORDIC)"]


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


#--------------------------------------------------------------------------
# 1. The chip, block by block
#--------------------------------------------------------------------------
def draw_blocks():
    d = Drawing("lab15-blocks", 1700, 820)
    d.banner("lab_15: four voices, a synthesizer",
             "the tune player says which note, how loud and how long; the voices play it, a "
             "sample every 41.5 µs")
    fx0, fx1, fy0, fy1 = 190, 1330, 110, 640
    d.box(fx0, fy0, fx1 - fx0, fy1 - fy0, "",
          "rounded=0;whiteSpace=wrap;html=1;fillColor=#FEFCEF;strokeColor=#000000;strokeWidth=2;")
    d.text(fx0 + 20, fy1 - 36, 700, 30, "<b>GW2AR-18 FPGA</b>: one clock, 108 MHz, to every "
           "block", 15, color="#555555")
    d.box(20, 130, 120, 60, "<b>27 MHz</b><br>oscillator", box_style(GRN, 15))
    d.pin(150, 140, 4)
    d.box(220, 125, 250, 70, "<b>fpga_pll</b><br>27 MHz × 4 = 108 MHz", box_style(ORA, 15))
    d.line([(140, 160), (150, 160)], wire_style(arrow=True))
    d.line([(190, 160), (220, 160)], wire_style(arrow=True))
    for i, (s, p, what) in enumerate((("S1", 88, "the waveform"), ("S2", 87, "pluck / organ"))):
        y = 250 + i * 100
        d.text(20, y - 5, 125, 50, f"<b>{s}</b>: {what}", 15)
        d.pin(150, y, p)
        d.box(220, y - 10, 180, 60, "<b>button_press</b>", box_style(GRN, 14))
        d.line([(190, y + 20), (220, y + 20)], wire_style(arrow=True))
    d.box(220, 450, 250, 160,
          "<b>tune_player</b><br>in the CPU's place<br><br>the tune (a ROM), the note table: "
          "12 steps of the top octave, a shift an octave down", box_style(YEL, 14))
    d.line([(400, 270), (440, 270), (440, 450)], wire_style(arrow=True))
    d.line([(400, 370), (420, 370), (420, 450)], wire_style(arrow=True))
    d.line([(470, 530), (520, 530)], wire_style(arrow=True), "play")
    # the voices
    d.box(520, 130, 560, 480, "", box_style(LAV, 14, "verticalAlign=top;"))
    d.text(535, 135, 540, 30, "<b>synth_voices</b>: 4 voices, one after the other, 24 clocks "
           "each", 15)
    d.box(540, 175, 250, 60, "<b>cfg[4], state[4]</b><br>each voice's note and numbers",
          box_style(GRY, 13))
    d.box(540, 260, 200, 60, "<b>phase += step</b><br>32 bits: the pitch", box_style(YEL, 14))
    d.box(540, 345, 160, 50, "square, saw,<br>triangle, pulse", box_style(YEL, 13))
    d.box(710, 345, 150, 50, "<b>sine_rom</b><br>a quarter, 256", box_style(BLU, 13))
    d.box(870, 345, 190, 50, "<b>cordic_sine</b><br>16 turns, 18 clocks", box_style(BLU, 13))
    d.line([(640, 320), (640, 345)], wire_style(arrow=True))
    d.line([(740, 290), (785, 290), (785, 345)], wire_style(arrow=True))
    d.line([(785, 290), (965, 290), (965, 345)], wire_style(arrow=True))
    d.box(540, 425, 150, 55, "<b>× envelope</b><br>ADSR", box_style(YEL, 14))
    d.box(705, 425, 150, 55, "<b>× level</b><br>0 to 255", box_style(YEL, 14))
    d.box(870, 425, 190, 55, "<b>+ mix</b>, 4 voices<br>clipped to ±32767", box_style(YEL, 14))
    d.line([(615, 395), (615, 425)], wire_style(arrow=True))
    d.line([(785, 395), (785, 410), (615, 410)], wire_style())
    d.line([(965, 395), (965, 410), (785, 410)], wire_style())
    d.line([(690, 452), (705, 452)], wire_style(arrow=True))
    d.line([(855, 452), (870, 452)], wire_style(arrow=True))
    d.text(540, 495, 520, 100, "Two multipliers (the FPGA's DSP blocks), one envelope, one "
           "oscillator adder: shared by the 4 voices. A sample needs about 100 of its 4480 "
           "clocks.", 14, color="#333333")
    # the FIFO and the I2S master
    d.box(1110, 130, 200, 200, "<b>i2s_master</b><br>(lab 14)<br><br>FIFO 32 samples<br>"
          "BCLK = 108 MHz / 140<br>24 107 Hz", box_style(LAV, 14))
    d.line([(1060, 452), (1085, 452), (1085, 230), (1110, 230)], wire_style(arrow=True),
           "sample")
    d.text(1110, 340, 210, 60, "a sample when the FIFO has room and the player is between "
           "notes", 13, color="#555555")
    for k, (name, p) in enumerate((("BCLK", 56), ("LRCK", 55), ("DIN", 54), ("PA_EN", 51))):
        y = 150 + k * 45
        d.pin(1310, y, p)
        d.line([(1350, y + 20), (1400, y + 20)], wire_style(arrow=True), name)
    d.box(1400, 140, 130, 190, "<b>MAX98357A</b><br>3 W class D", box_style(DARK, 15,
                                                                           "fontColor=#FFFFFF;"))
    d.box(1560, 190, 110, 90, "speaker", box_style(GRY, 15))
    d.line([(1530, 235), (1560, 235)], wire_style(arrow=True))
    # LEDs
    d.text(1110, 430, 200, 30, "<b>LED0-5</b>, pins 15-20", 14)
    d.text(1110, 455, 210, 120, "LED0-2: the waveform<br>LED3: organ<br>LED4: a voice sounds"
           "<br>LED5: a click (the FIFO ran empty)", 13)
    # eduSOC
    d.box(20, 670, 1660, 130,
          "<b>In eduSOC</b> the CPU is the player: it writes a note's registers "
          "(<b>csr.synth</b>: step, shape, rise, fall, length) and <b>play</b>, three writes a "
          "note (<b>voices.h</b>). <b>synth_audio</b> holds the same synth_voices; "
          "<b>i2s_audio</b> asks for a sample at each frame and adds it to the FIFO's, so the "
          "CPU's own samples still play. <b>beeps.c</b> plays this tune; "
          "<b>synth_clocks.c</b> measures what a note costs the CPU.", box_style(GRN, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 2. One phase, six waves
#--------------------------------------------------------------------------
def wave_of(k, p):
    """the RTL's waveforms, of the phase's top 16 bits p (synth_pkg.sv, sine_rom.sv)"""
    if k == 0:
        return -32767 if p & 0x8000 else 32767
    if k == 1:
        return p - 32768
    if k == 2:
        t = (32767 - (p & 0x7FFF)) if p & 0x8000 else (p & 0x7FFF)
        return 2 * t - 32768
    if k == 3:
        return 32767 if (p >> 8) < 64 else -32767
    i = p >> 6  # the table's 1024th of a turn
    if k == 4:
        return round(32767 * math.sin(2 * math.pi * (i + 0.5) / 1024))
    return round(32767 * math.sin(2 * math.pi * p / 65536))


def draw_waves():
    d = Drawing("lab15-waves", 1640, 860)
    d.banner("One phase, six waveforms",
             "a 32-bit phase adds step each sample; the waveforms are read off its top bits")
    # the phase accumulator
    d.box(40, 120, 420, 150, "<b>phase += step</b>, each sample<br><br>"
          "f = step × 24 107.14 / 2<sup>32</sup><br>A4: step 78 391 571 → 440.00 Hz<br>"
          "the finest step: 0.0000056 Hz", box_style(YEL, 17))
    x0, y0, w, h = 520, 120, 1060, 150
    frame(d, x0, y0, w, h, zero=False)
    ramp = []
    for i in range(241):
        ramp.append((i * 65536 * 2 // 240) % 65536)
    plot(d, x0 + 10, y0 + 15, w - 20, h - 30, ramp, 0, 65535, "#6C8EBF", 3)
    d.text(x0 + 20, y0 + 5, 500, 26, "the phase: up a step a sample, wraps at a turn", 14,
           color="#333333")
    d.text(x0 + w - 230, y0 + h - 28, 220, 26, "two periods", 13, "right", "#555555")
    formulas = ["top bit: ±1", "the phase itself", "the phase folded",
                "phase &lt; width (64 of 256)", "a quarter from a table, mirrored",
                "16 shift-and-add turns"]
    for k in range(6):
        col, row = k % 3, k // 3
        bx, by = 40 + col * 530, 310 + row * 270
        d.text(bx, by, 500, 30, f"<b>{WAVES[k]}</b>: {formulas[k]}", 16)
        frame(d, bx, by + 35, 500, 200)
        ys = [wave_of(k, (i * 65536 * 2 // 400) % 65536) for i in range(401)]
        plot(d, bx + 10, by + 45, 480, 180, ys, -36000, 36000,
             "#9033D6" if k >= 4 else "#B85450", 3)
    d.save(OUT)


#--------------------------------------------------------------------------
# 3. CORDIC, and the sine two ways
#--------------------------------------------------------------------------
def draw_cordic():
    d = Drawing("lab15-cordic", 1640, 900)
    d.banner("The sine, two ways: a table or CORDIC",
             "CORDIC turns a vector toward the angle, by shifts and adds only")
    # the turns, for 60 degrees
    cx, cy, r = 260, 520, 330
    d.line([(cx - 20, cy), (cx + r + 40, cy)], wire_style("#999999", 1))
    d.line([(cx, cy + 20), (cx, cy - r - 40)], wire_style("#999999", 1))
    target = math.radians(60)
    x, y, z = 1.0, 0.0, target
    K = 1.0
    for i in range(16):
        K /= math.sqrt(1 + 2 ** (-2 * i))
    pts = [(K, 0.0)]
    zs = [z]
    for i in range(6):
        s = 1 if z >= 0 else -1
        x, y = x - s * y * 2 ** -i, y + s * x * 2 ** -i
        z -= s * math.atan(2 ** -i)
        pts.append((x * K, y * K))
        zs.append(z)
    colors = ["#999999", "#D79B00", "#82B366", "#6C8EBF", "#9673A6", "#B85450", "#9033D6"]
    for i, (px, py) in enumerate(pts):
        d.line([(cx, cy), (cx + r * px, cy - r * py)], wire_style(colors[i], 3, arrow=True))
        d.text(cx + r * px + 6, cy - r * py - 14, 60, 24, f"<b>{i}</b>", 14, color=colors[i])
    d.line([(cx, cy), (cx + (r + 30) * math.cos(target), cy - (r + 30) * math.sin(target))],
           wire_style("#000000", 1, dashed=True))
    d.text(cx + 60, cy - 60, 80, 26, "60°", 15)
    d.text(30, 120, 520, 60, "Start at (X0, 0), X0 = 1 / 1.6468; turn by ±atan(2<sup>-i</sup>) "
           "toward the angle: 45°, 26.6°, 14.0°, 7.1° ...", 15)
    tbl = "".join(f"<tr><td>{i}</td><td>{math.degrees(zs[i]):+.2f}°</td></tr>"
                  for i in range(len(zs)))
    d.text(30, 560, 520, 280, "<b>angle left to turn</b><table>" + tbl + "</table>", 14)
    # one stage
    d.box(620, 120, 980, 150,
          "<b>one stage</b>: if z ≥ 0 turn up, else down<br>"
          "x' = x ∓ (y &gt;&gt;&gt; i)&nbsp;&nbsp;&nbsp;&nbsp; y' = y ± (x &gt;&gt;&gt; i)"
          "&nbsp;&nbsp;&nbsp;&nbsp; z' = z ∓ atan(2<sup>-i</sup>)<br>shifts and adds: no table, no multiplier. Pipelined, a stage a step: "
          "a new sine every clock, 18 clocks after its phase", box_style(LAV, 16))
    # the errors, from the bench
    rows = rows_of("sine.csv")
    x0, y0, w, h = 620, 320, 980, 330
    frame(d, x0, y0, w, h, zero=False)
    d.line([(x0, y0 + 40 + (h - 50) / 2), (x0 + w, y0 + 40 + (h - 50) / 2)],
           wire_style("#BBBBBB", 1, dashed=True))
    q = [r for r in rows if r[0] < 16384]  # the first quarter turn
    et = [r[3] - r[1] for r in q]
    ec = [r[2] - r[1] for r in q]
    plot(d, x0 + 10, y0 + 40, w - 20, h - 50, et, -130, 130, "#6C8EBF", 2)
    plot(d, x0 + 10, y0 + 40, w - 20, h - 50, ec, -130, 130, "#B85450", 3)
    d.text(x0 + 15, y0 + 8, 700, 26, "the error against round(32767 sin), the first quarter "
           "turn (tb_sine)", 14, color="#333333")
    d.text(x0 + 15, y0 + h - 60, 950, 26, "<b>table</b>: each entry is the sine at the middle "
           "of its 1024th of a turn; at the start of one it is off by up to 101, where the "
           "sine is steepest", 14, color="#6C8EBF")
    d.text(x0 + 15, y0 + h - 34, 450, 26, "<b>CORDIC</b>: ±2", 14, color="#B85450")
    t = ("<table border=\"1\" cellpadding=\"4\" style=\"border-collapse:collapse\">"
         "<tr><th></th><th>sine_rom</th><th>cordic_sine</th></tr>"
         "<tr><td>logic (Yosys, synth_gowin)</td><td>23 LUT, 16 ALU, 17 FF</td>"
         "<td>811 LUT, 1723 ALU, 895 FF</td></tr>"
         "<tr><td>block RAM</td><td>1 (4 Kbit of 18)</td><td>0</td></tr>"
         "<tr><td>clocks</td><td>2</td><td>18</td></tr>"
         "<tr><td>largest error, RMS (of 32767)</td><td>101, 41.0</td><td>2, 0.64</td></tr>"
         "</table>")
    d.text(620, 680, 980, 180, t, 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 4. The envelope and the mix, from the bench
#--------------------------------------------------------------------------
def envelope(attack, decay, sustain, release, length, n):
    """the envelope, n samples, by synth_pkg's rules (env_prep, env_pick)"""
    top = (1 << 22) - 1
    sus = (sustain << 14) | (sustain << 6) | (sustain >> 2)
    level, stage, key, left = 0, "A", 1, length
    out = []
    for _ in range(n):
        if key and left == 1:
            key, left, stage = 0, 0, ("R" if stage != "I" else "I")
        elif key and left:
            left -= 1
        if stage == "A":
            level += attack
            if level > top:
                level, stage = top, "D"
        elif stage == "D":
            if level - decay > sus:
                level -= decay
            else:
                level, stage = sus, "S"
        elif stage == "S":
            level = sus
        elif stage == "R":
            if level - release > 0:
                level -= release
            else:
                level, stage = 0, "I"
        out.append(level / top)
    return out


def draw_adsr():
    d = Drawing("lab15-adsr", 1640, 900)
    d.banner("How a note starts and dies: ADSR",
             "the envelope scales the waveform each sample; the voices are added and clipped")
    unit = 3929  # the board's unit, 163 ms
    n = int(RATE * 0.75)
    pluck = envelope(58254, 435, 0, 5800, 2 * unit - unit // 4, n)
    organ = envelope(17399, 2000, 255, 3480, 4 * unit - unit // 4, n)
    x0, y0, w, h = 60, 130, 1520, 330
    frame(d, x0, y0, w, h, zero=False)
    px = lambda i: x0 + 10 + (w - 20) * i / n  # noqa: E731
    plot(d, x0 + 10, y0 + 40, w - 20, h - 60, organ[::8], 0, 1, "#6C8EBF", 3)
    plot(d, x0 + 10, y0 + 40, w - 20, h - 60, pluck[::8], 0, 1, "#B85450", 3)
    for ms in range(0, 751, 100):
        d.text(px(ms * RATE / 1000) - 30, y0 + h + 2, 60, 22, f"{ms} ms", 13, "center",
               "#555555")
    d.text(x0 + 15, y0 + 6, 1400, 28, "the envelopes of lab_15's two sounds, by synth_pkg's "
           "rules, for a note of 2 units (pluck) and 4 units (organ); a unit is 163 ms", 15)
    for lab, i, color in (("A", 36, "#B85450"), ("D", 2500, "#B85450"),
                          ("R", 2 * unit - unit // 4 + 60, "#B85450"),
                          ("S", 8000, "#6C8EBF"), ("R", 4 * unit - unit // 4 + 300, "#6C8EBF")):
        lv = (pluck if color == "#B85450" else organ)[min(i, n - 1)]
        dy = 8 if lab == "S" else -30  # S under its line, the others above
        d.text(px(i) + 4, y0 + 40 + (h - 60) * (1 - lv) + dy, 40, 26, f"<b>{lab}</b>", 18,
               color=color)
    d.text(x0 + 700, y0 + 120, 700, 26, "<b>pluck</b>: 3 ms up, then down to 0 in 400 ms; "
           "the key goes up at 285 ms", 15, color="#B85450")
    d.text(x0 + 700, y0 + 70, 700, 26, "<b>organ</b>: 10 ms up, held; the key goes up at "
           "611 ms, 50 ms down", 15, color="#6C8EBF")
    # the bench: the first note's attack, and a clipped chord
    notes = rows_of("notes.csv")
    smp = [r[1] for r in rows_of("samples.csv")]
    n0 = notes[0][0]
    y1, h1, w1 = 510, 250, 740
    frame(d, 60, y1, w1, h1)
    plot(d, 65, y1 + 30, w1 - 10, h1 - 40, smp[n0:n0 + 240], -24000, 24000, "#B85450", 2)
    d.text(70, y1 + 4, 700, 26, "tb_lab_15, the first note's first 240 samples (10 ms): the "
           "attack, 72 samples", 14)
    clip = next(i for i in range(len(smp)) if abs(smp[i]) == 32767)
    c0 = max(0, clip - 60)
    seg = smp[c0:c0 + 240]
    frame(d, 840, y1, w1, h1)
    plot(d, 845, y1 + 30, w1 - 10, h1 - 40, seg, -36000, 36000, "#6C8EBF", 2)
    for lim in (32767, -32767):
        yy = y1 + 30 + (h1 - 40) * (36000 - lim) / 72000
        d.line([(840, yy), (840 + w1, yy)], wire_style("#B85450", 2, dashed=True))
    d.text(850, y1 + 4, 700, 26, "tb_lab_15, a chord: 4 voices added, flat where the sum "
           "passes ±32767", 14)
    d.box(60, 790, 1520, 90,
          "<b>A</b>ttack: up by attack_step a sample to full; <b>D</b>ecay: down by decay_step "
          "to the sustain level; <b>S</b>ustain: held while the key is down (length samples); "
          "<b>R</b>elease: down by release_step to 0. The level is 22 bits; its top 16 multiply "
          "the waveform. A sum past ±32767 is clipped: wrapped, it would jump to the other "
          "side, a loud crack.", box_style(YEL, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 5. Aliasing: lab 08's square wave, in its spectrum
#--------------------------------------------------------------------------
def draw_alias():
    d = Drawing("lab15-alias", 1640, 820)
    d.banner("Aliasing: tones that are not in the music",
             "a square wave's harmonics above 12 kHz fold back below it")
    with wavefile.open(LAB8_WAV, "rb") as f:
        rate = f.getframerate()
        raw = f.readframes(f.getnframes())
    x = np.frombuffer(raw, dtype="<i2").astype(float)
    # the first note, E4 (329.63 Hz), from its first sound: 0.4 s
    start = int(np.argmax(x != 0))
    seg = x[start + 200:start + 200 + 8192]
    spec = np.abs(np.fft.rfft(seg * np.hanning(len(seg))))
    db = 20 * np.log10(spec / spec.max() + 1e-9)
    freqs = np.fft.rfftfreq(len(seg), 1 / rate)
    x0, y0, w, h = 80, 130, 1500, 420
    frame(d, x0, y0, w, h, zero=False)
    lo = -80.0
    pts = []
    for fq, v in zip(freqs, db):
        pts.append((x0 + w * fq / (rate / 2), y0 + h * min(-v, -lo) / -lo))
    # one point a pixel or so: the largest in each
    keep, last = [], -1
    for p in pts:
        px = int(p[0])
        if px != last:
            keep.append(p)
            last = px
        elif p[1] < keep[-1][1]:
            keep[-1] = p
    d.line(keep, wire_style("#6C8EBF", 1))
    f0 = 329.63
    for k in range(1, 160, 2):
        fk = k * f0
        fold = fk % rate
        fold = rate - fold if fold > rate / 2 else fold
        if fk < rate / 2 and k < 36:
            d.line([(x0 + w * fk / (rate / 2), y0 + h + 4), (x0 + w * fk / (rate / 2), y0 + h + 16)],
                   wire_style("#82B366", 3))
        elif fk >= rate / 2:
            d.line([(x0 + w * fold / (rate / 2), y0 + h + 18),
                    (x0 + w * fold / (rate / 2), y0 + h + 30)], wire_style("#B85450", 3))
    for kh in range(0, 13, 2):
        d.text(x0 + w * kh * 1000 / (rate / 2) - 30, y0 + h + 34, 60, 24, f"{kh} kHz", 13,
               "center", "#555555")
    for dbv in (0, -20, -40, -60):
        d.text(x0 - 70, y0 + h * dbv / lo - 12, 65, 24, f"{dbv} dB", 13, "right", "#555555")
    d.text(x0 + 15, y0 + 5, 1300, 28, f"lab 08, song 1, its first note: E4 (329.63 Hz) as a "
           f"square wave, {rate} samples a second (the .wav that make songs renders)", 15)
    d.box(80, 610, 730, 170,
          "<b>Green</b>: the harmonics below 12 053 Hz, where they belong (3, 5, 7 ... × 329.63 "
          "Hz). <b>Red</b>: where those above it land, folded back (37th to 159th): "
          "12 196 Hz sounds as 24 107 − 12 196 = 11 911 Hz, between the true ones. Every peak "
          "on a red mark is an alias: a tone that is not in the music.", box_style(RED, 15))
    d.box(850, 610, 730, 170,
          "<b>Taming it:</b> a sine has no harmonics, so nothing folds (S1: the sines). A "
          "low-pass before the harmonics fold (lab 16), waves with soft corners "
          "(band-limited), or a higher sample rate. Lab 15's square and saw alias just like "
          "lab 08's: listen for the faint whistle under a high note.", box_style(GRN, 15))
    d.save(OUT)


if __name__ == "__main__":
    draw_blocks()
    draw_waves()
    draw_cordic()
    draw_adsr()
    draw_alias()
