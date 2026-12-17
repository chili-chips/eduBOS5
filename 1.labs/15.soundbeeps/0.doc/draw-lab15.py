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
    d.text(535, 135, 540, 30, "<b>synth_voices</b>: 4 voices, made one after the other, 54 clocks "
           "each", 15)
    d.box(540, 175, 250, 60, "<b>cfg[4], state[4]</b><br>each voice's note and numbers",
          box_style(GRY, 13))
    d.box(540, 260, 200, 60, "<b>phase += step</b><br>32 bits: the pitch", box_style(YEL, 14))
    d.box(540, 345, 160, 50, "square, saw,<br>triangle, pulse", box_style(YEL, 13))
    d.box(710, 345, 150, 50, "<b>sine_rom</b><br>a quarter, 256", box_style(BLU, 13))
    d.box(870, 345, 190, 50, "<b>cordic_rotate</b><br>env × sin; then the pan",
          box_style(BLU, 13))
    d.line([(640, 320), (640, 345)], wire_style(arrow=True))
    d.line([(740, 290), (785, 290), (785, 345)], wire_style(arrow=True))
    d.line([(785, 290), (965, 290), (965, 345)], wire_style(arrow=True))
    d.box(540, 425, 150, 55, "<b>× envelope</b><br>ADSR", box_style(YEL, 14))
    d.box(705, 425, 150, 55, "<b>× level</b><br>0 to 255", box_style(YEL, 14))
    d.box(870, 425, 190, 55, "<b>pan</b>, <b>+ mix</b> left, right<br>clipped to ±32767",
          box_style(YEL, 14))
    d.line([(615, 395), (615, 425)], wire_style(arrow=True))
    d.line([(785, 395), (785, 410), (615, 410)], wire_style())
    d.line([(965, 395), (965, 410), (785, 410)], wire_style())
    d.line([(690, 452), (705, 452)], wire_style(arrow=True))
    d.line([(855, 452), (870, 452)], wire_style(arrow=True))
    d.text(540, 495, 520, 100, "Two multipliers (the FPGA's DSP blocks), one CORDIC (twice "
           "a voice), one envelope, one oscillator adder: shared by the 4 voices. A sample "
           "needs 218 of its 4480 clocks.", 14, color="#333333")
    # the FIFO and the I2S master
    d.box(1110, 130, 200, 200, "<b>i2s_master</b><br>(lab 14)<br><br>FIFO 32 samples<br>"
          "BCLK = 108 MHz / 140<br>24 107 Hz", box_style(LAV, 14))
    d.line([(1060, 452), (1085, 452), (1085, 230), (1110, 230)], wire_style(arrow=True),
           "left, right")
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
# 3. CORDIC, and the sine five ways
#--------------------------------------------------------------------------
def draw_cordic():
    d = Drawing("lab15-cordic", 1640, 780)
    d.banner("The sine, five ways: how close each comes, and what it costs",
             "look it up: a table, a table and a line; compute it: CORDIC, pipelined, rolled, "
             "bit-serial (how each works: step 2)")
    # the errors, from the bench
    rows = rows_of("sine.csv")
    x0, y0, w, h = 40, 120, 1560, 330
    frame(d, x0, y0, w, h, zero=False)
    d.line([(x0, y0 + 40 + (h - 50) / 2), (x0 + w, y0 + 40 + (h - 50) / 2)],
           wire_style("#BBBBBB", 1, dashed=True))
    q = [r for r in rows if r[0] < 16384]  # the first quarter turn
    et = [r[3] - r[1] for r in q]
    ec = [r[2] - r[1] for r in q]
    ei = [r[4] - r[1] for r in q]
    plot(d, x0 + 10, y0 + 40, w - 20, h - 50, et, -130, 130, "#6C8EBF", 2)
    plot(d, x0 + 10, y0 + 40, w - 20, h - 50, ec, -130, 130, "#B85450", 3)
    plot(d, x0 + 10, y0 + 40, w - 20, h - 50, ei, -130, 130, "#82B366", 3)
    d.text(x0 + 15, y0 + 8, 700, 26, "the error against round(32767 sin), the first quarter "
           "turn (tb_sine)", 14, color="#333333")
    d.text(x0 + 15, y0 + h - 60, 950, 26, "<b>table</b>: each entry is the sine at the middle "
           "of its 1024th of a turn; at the start of one it is off by up to 101, where the "
           "sine is steepest", 14, color="#6C8EBF")
    d.text(x0 + 15, y0 + h - 34, 450, 26, "<b>CORDIC</b>, all three: ±2", 14, color="#B85450")
    d.text(x0 + 470, y0 + h - 34, 480, 26, "<b>table and a line</b>: ±1", 14, color="#82B366")
    t = ("<table border=\"1\" cellpadding=\"4\" style=\"border-collapse:collapse\">"
         "<tr><th></th><th>sine_rom</th><th>sine_interp</th><th>cordic_sine</th>"
         "<th>..._rolled</th><th>..._serial</th></tr>"
         "<tr><td>alone (Yosys)</td><td>24 LUT, 16 ALU, 17 FF, 1 BRAM</td>"
         "<td>34 LUT, 53 ALU, 54 FF, 1 BRAM, 1 DSP</td><td>814 LUT, 1727 ALU, 895 FF</td>"
         "<td>341 LUT, 137 ALU, 82 MUX, 102 FF</td><td>175 LUT, 48 ALU, 66 MUX, 99 FF</td></tr>"
         "<tr><td>in lab_15 (Gowin)</td><td>1 block RAM</td><td></td><td>+1137 logic, +889 FF</td>"
         "<td>+461 logic, +90 FF</td><td>+169 logic, +91 FF</td></tr>"
         "<tr><td>a new sine sample every</td><td>clock</td><td>clock</td><td>clock</td><td>17 clocks</td>"
         "<td>379 clocks</td></tr>"
         "<tr><td>clocks to a sample</td><td>2</td><td>3</td><td>18</td><td>18</td><td>380</td></tr>"
         "<tr><td>largest error, RMS</td><td>101, 41.05</td><td>1, 0.47</td><td>2, 0.64</td>"
         "<td>2, 0.64</td><td>2, 0.64</td></tr></table>")
    d.text(40, 470, 1560, 220, t, 14)
    d.box(40, 705, 1560, 50, "<b>look it up</b>: a table, or a table and a line (blue, green); "
          "<b>compute it</b>: CORDIC (red)", box_style(YEL, 15))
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


#--------------------------------------------------------------------------
# 6. Parallel or sequential: CORDIC pipelined, rolled and bit-serial
#--------------------------------------------------------------------------
def draw_fold():
    d = Drawing("lab15-fold", 1640, 1480)
    d.banner("Parallel or sequential: area against throughput",
             "the same 16 CORDIC steps, built 16 times, built once, or built one bit wide")
    # pipelined: 16 stages in a row
    d.text(40, 110, 1560, 30, "<b>Pipelined</b> (cordic_sine): 16 stages side by side, a "
           "register after each. A new phase goes in every clock; 16 sines are on their way "
           "at once.", 16)
    x, y = 120, 160
    d.box(30, y + 10, 80, 50, "phase", box_style(GRY, 14))
    for i in range(16):
        bx = x + i * 88
        d.box(bx, y, 78, 70, f"<b>step {i}</b><br>&gt;&gt;&gt; {i}", box_style(LAV, 13))
        if i:
            d.line([(bx - 10, y + 35), (bx, y + 35)], wire_style(arrow=True))
    d.line([(110, y + 35), (120, y + 35)], wire_style(arrow=True))
    d.line([(x + 15 * 88 + 78, y + 35), (x + 15 * 88 + 100, y + 35)], wire_style(arrow=True))
    d.text(x + 15 * 88 + 102, y + 20, 80, 30, "sine", 14)
    d.text(120, y + 80, 1400, 26, "each shift is fixed: <b>&gt;&gt;&gt; i</b> is only wires; "
           "each angle atan(2<sup>-i</sup>) a constant. The cost: 16 adders of each kind, 16 "
           "sets of x, y, z registers.", 14, color="#333333")
    # rolled: one stage in a loop
    y2 = 300
    d.text(40, y2, 1560, 30, "<b>Rolled</b> (cordic_sine_rolled): one stage, its x, y, z fed "
           "back; a counter i says which step it is. A new phase every 17 clocks.", 16)
    d.box(30, y2 + 70, 80, 50, "phase", box_style(GRY, 14))
    d.box(150, y2 + 55, 150, 80, "<b>start</b>: x = X0, y = 0, z = the angle",
          box_style(GRY, 13))
    d.box(360, y2 + 45, 330, 100, "<b>one step, 20 bits</b><br>x ∓ (y &gt;&gt;&gt; i), y ± "
          "(x &gt;&gt;&gt; i), z ∓ atan(2<sup>-i</sup>)", box_style(LAV, 14))
    d.box(750, y2 + 55, 140, 80, "<b>x, y, z</b><br>registers", box_style(YEL, 14))
    d.line([(110, y2 + 95), (150, y2 + 95)], wire_style(arrow=True))
    d.line([(300, y2 + 95), (360, y2 + 95)], wire_style(arrow=True))
    d.line([(690, y2 + 95), (750, y2 + 95)], wire_style(arrow=True))
    d.line([(820, y2 + 135), (820, y2 + 175), (525, y2 + 175), (525, y2 + 145)],
           wire_style(arrow=True), "16 times")
    d.line([(890, y2 + 95), (950, y2 + 95)], wire_style(arrow=True))
    d.text(955, y2 + 80, 80, 30, "sine", 14)
    d.box(360, y2 + 200, 160, 60, "<b>i</b>: 0 to 15<br>a counter", box_style(ORA, 13))
    d.box(540, y2 + 200, 180, 60, "<b>2 barrel shifters</b><br>20 bits, 16 ways",
          box_style(RED, 13))
    d.box(740, y2 + 200, 180, 60, "<b>atan ROM</b><br>16 angles", box_style(RED, 13))
    d.text(1040, y2 + 45, 560, 220, "Saved: 15 of the 16 stages, their adders and registers."
           "<br><br>Added (red): the fixed wires become <b>muxes</b>. A shift by i, where i "
           "changes, is a barrel shifter, a mux on every bit; 16 constants become a small "
           "ROM.", 14)
    # serial: one stage, a bit at a time
    y3 = 600
    d.text(40, y3, 1560, 30, "<b>Serial</b> (cordic_sine_serial): the same stage, one bit "
           "wide. x, y, z are shift registers; a bit of each a clock, 21 clocks a step. A new "
           "phase every 379 clocks.", 16)
    d.box(30, y3 + 70, 80, 50, "phase", box_style(GRY, 14))
    d.box(150, y3 + 55, 150, 80, "<b>a load pass</b><br>21 clocks", box_style(GRY, 13))
    d.box(360, y3 + 45, 330, 100, "<b>3 adders of 1 bit</b><br>x, y, z: bit 0 ± a tap; the "
          "carry in a flop, for the next bit", box_style(LAV, 14))
    d.box(750, y3 + 45, 220, 100, "<b>x, y, z</b><br>shift registers, 21 bits; the new bit "
          "in at the top", box_style(YEL, 13))
    d.line([(110, y3 + 95), (150, y3 + 95)], wire_style(arrow=True))
    d.line([(300, y3 + 95), (360, y3 + 95)], wire_style(arrow=True))
    d.line([(690, y3 + 95), (750, y3 + 95)], wire_style(arrow=True))
    d.line([(860, y3 + 145), (860, y3 + 175), (525, y3 + 175), (525, y3 + 145)],
           wire_style(arrow=True), "16 × 21 times, + 21 to round")
    d.line([(970, y3 + 95), (1010, y3 + 95)], wire_style(arrow=True))
    d.text(1015, y3 + 80, 60, 30, "sine", 14)
    d.box(360, y3 + 200, 160, 60, "<b>k, p</b>: the bit, the pass", box_style(ORA, 13))
    d.box(540, y3 + 200, 180, 60, "<b>2 taps</b><br>1 bit of 16", box_style(RED, 13))
    d.box(740, y3 + 200, 180, 60, "<b>atan ROM</b><br>a bit at a time", box_style(RED, 13))
    d.text(1100, y3 + 45, 500, 220, "The barrel shifter is gone: while x adds its bit k, bit "
           "k + i of y waits in place i of y's register. One tap of 16 picks it.<br><br>"
           "The 20-bit adders are now 1 bit; the state, x, y, z, is not smaller.", 14)
    # the numbers
    t = ("<table border=\"1\" cellpadding=\"5\" style=\"border-collapse:collapse\">"
         "<tr><th></th><th>sine samples a second</th><th>× what 4 voices need</th>"
         "<th>logic alone (Yosys)</th><th>registers alone</th><th>in lab_15 (Gowin)</th></tr>"
         "<tr><td>needed: 4 voices × 24 107 Hz</td><td>96 428</td><td>1</td><td></td><td></td>"
         "<td></td></tr>"
         "<tr><td><b>serial</b>: 108 MHz / 379</td><td>285 000</td><td>3</td><td>289</td>"
         "<td>99</td><td>+169 logic, +91 reg</td></tr>"
         "<tr><td><b>rolled</b>: 108 MHz / 17</td><td>6 353 000</td><td>66</td><td>560</td>"
         "<td>102</td><td>+461 logic, +90 reg</td></tr>"
         "<tr><td><b>pipelined</b>: 108 MHz / 1</td><td>108 000 000</td><td>1120</td>"
         "<td>2542</td><td>895</td><td>+1137 logic, +889 reg</td></tr></table>")
    d.text(40, 890, 1000, 200, t, 15)
    # throughput bars, a log scale
    bx, by, bw = 1080, 900, 520
    d.text(bx, by - 10, bw, 26, "sine samples a second, a log scale", 14, color="#333333")
    for k, (lab, v, c) in enumerate((("needed", 96428, GRN), ("serial", 2.85e5, YEL),
                                     ("rolled", 6.353e6, BLU), ("pipelined", 108e6, LAV))):
        w = bw * (math.log10(v) - 4) / (math.log10(108e6) - 4)
        d.box(bx, by + 25 + k * 42, w, 32, f"<b>{lab}</b>", cell_style(c, 13))
    # why not 16 times
    rows = [("<b>the operators</b>: 16 adders of each kind, then 1, then 1 bit wide",
             "fold: 1727 ALUs, 137, 48"),
            ("<b>the choosers</b>: barrel shifters, taps, the angle ROM",
             "folding adds them: fixed wires become muxes"),
            ("<b>the state</b>: x, y, z, 61 bits; the sine out, 16",
             "does not fold: the registers stop at about 100"),
            ("<b>the ends</b>: fold the angle in, round and clip the sine, count, start, done",
             "does not fold: once in each")]
    t2 = ("<table border=\"1\" cellpadding=\"5\" style=\"border-collapse:collapse\">"
          "<tr><th>part</th><th>when folded</th></tr>"
          + "".join(f"<tr><td>{a}</td><td>{b}</td></tr>" for a, b in rows) + "</table>")
    d.text(40, 1100, 1000, 200, t2, 15)
    d.box(1080, 1110, 520, 180, "<b>Why not 16 times smaller?</b> Folding divides only what "
          "repeats. Pipelined to rolled: logic 4.5 times less (Yosys), 2.5 in the chip. "
          "Rolled to serial: 1.9 and 2.7, the registers the same. Each fold pays less: what "
          "is left is what does not fold.", box_style(RED, 14))
    d.box(40, 1320, 1560, 130,
          "<b>The rule</b>: build only the throughput you need. Each sine here is wanted once "
          "a voice, 96 428 a second. The pipelined CORDIC makes 1120 times that; rolled, 66 "
          "times; serial, 3 times: the smallest that does the job. One fold more, one adder "
          "for x, y and z in turn, would be too slow for 4 voices. The voices are folded the "
          "same way: one data path, used 4 times a sample (synth_voices).", box_style(YEL, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 6b. How a table answers: one read, whatever its size; and what size costs
#--------------------------------------------------------------------------
def draw_lookup():
    sys.path.insert(0, os.path.join(HERE, "..", "2.sim"))
    import sine_spectrum as sp
    d = Drawing("lab15-lookup", 1640, 700)
    d.banner("What accuracy costs a table: memory, or a line",
             "each 4 times the entries buy 2 bits; a straight line between the points buys "
             "more, from the same 256")
    # what size costs: entries, block RAMs, SINAD
    by = 120
    d.text(40, by, 1000, 30, "<b>SINAD</b>: each 4 times the entries, 2 bits, 12 dB more", 16)
    rows = [("256 a quarter (sine_rom)", 10, "1 block RAM", BLU),
            ("1024", 12, "1 block RAM", BLU),
            ("4096", 14, "4 block RAMs", BLU),
            ("16 384: CORDIC's accuracy", 16, "14 of the chip's 46", ORA),
            ("65 536", 18, "960 Kbit: the chip has 828", RED)]
    for k, (lab, b, cost, c) in enumerate(rows):
        sinad, _, emax = sp.coherent((lambda b: lambda p: sp.table(p, b))(b))
        yy = by + 45 + k * 56
        d.box(40, yy, 5.5 * sinad, 44, f"<b>{sinad:.1f} dB</b>", cell_style(c, 13,
              "align=right;spacingRight=6;"))
        d.text(50 + 5.5 * sinad, yy + 9, 480, 26, f"<b>{lab}</b>: {cost}; largest error "
               f"{emax:.1f}", 14)
    sinad, _, emax = sp.coherent(sp.interp)
    yy = by + 45 + 5 * 56
    d.box(40, yy, 5.5 * sinad, 44, f"<b>{sinad:.1f} dB</b>", cell_style(GRN, 13,
          "align=right;spacingRight=6;"))
    d.text(50 + 5.5 * sinad, yy + 9, 480, 26, f"<b>256 and a line</b> (sine_interp): 1 block "
           f"RAM, 1 multiplier; largest error {emax:.1f}", 14)
    # the line between two points
    lx, ly, lw, lh = 1080, 120, 520, 320
    frame(d, lx, ly, lw, lh, zero=False)
    d.text(lx + 10, ly + 5, 500, 26, "<b>a line between two points</b>, much enlarged", 14)
    j0, n = 100, 3
    pts = [round(32767 * math.sin(2 * math.pi * j / 1024)) for j in range(j0, j0 + n + 1)]
    lo, hi = pts[0] - 300, pts[-1] + 300

    def px(t):
        return lx + 30 + (lw - 60) * t / n

    def py(v):
        return ly + 40 + (lh - 70) * (hi - v) / (hi - lo)
    curve = [(px(t / 20), py(32767 * math.sin(2 * math.pi * (j0 + t / 20) / 1024)))
             for t in range(n * 20 + 1)]
    d.line(curve, wire_style("#999999", 2, dashed=True))
    for k in range(n):
        d.line([(px(k), py(pts[k])), (px(k + 1), py(pts[k + 1]))], wire_style("#82B366", 3))
    for k in range(n + 1):
        d.box(px(k) - 6, py(pts[k]) - 6, 12, 12, "", "ellipse;fillColor=#6C8EBF;"
              "strokeColor=#6C8EBF;")
    d.text(px(0) + 10, py(pts[0]) + 4, 120, 22, "t(j)", 13, color="#6C8EBF")
    d.text(px(1) + 10, py(pts[1]) + 4, 120, 22, "t(j + 1)", 13, color="#6C8EBF")
    d.text(lx + 20, ly + lh - 32, 500, 26, "sine = t(j) + d(j) × f / 1024; d(j) = t(j + 1) − "
           "t(j), in the same entry", 13, color="#333333")
    d.box(40, 560, 1560, 110,
          "<b>Memory or math.</b> A table buys accuracy with memory: to match CORDIC it needs "
          "64 times sine_rom, 14 block RAMs. A straight line between its points, one "
          "multiplier, does better from the same 256 entries. The error left is the curve "
          "between two points: at most 32767 × (2π / 1024)² / 8 = 0.15.",
          box_style(GRN, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 7. The envelope in hardware: its stages, and its two clocks
#--------------------------------------------------------------------------
def draw_envelope():
    d = Drawing("lab15-envelope", 1640, 960)
    d.banner("The envelope in hardware",
             "a level, a stage and a counter for each voice; two clocks a sample bring them on")
    # the stages
    st = {"IDLE": (60, 200), "ATTACK": (330, 200), "DECAY": (600, 200),
          "SUSTAIN": (600, 420), "RELEASE": (330, 420)}
    for name, (x, y) in st.items():
        d.box(x, y, 170, 70, f"<b>{name}</b>",
              f"ellipse;whiteSpace=wrap;html=1;fillColor={YEL[0]};strokeColor={YEL[1]};"
              f"strokeWidth=2;fontSize=15;{FONT}")
    d.line([(230, 235), (330, 235)], wire_style(arrow=True), "play")
    d.line([(500, 235), (600, 235)], wire_style(arrow=True), "full")
    d.line([(685, 270), (685, 420)], wire_style(arrow=True), "at sustain")
    d.line([(600, 455), (500, 455)], wire_style(arrow=True), "key up")
    d.line([(415, 270), (415, 420)], wire_style(arrow=True), "key up")
    d.line([(650, 270), (500, 430)], wire_style(arrow=True), "key up")
    d.line([(330, 455), (145, 455), (145, 270)], wire_style(arrow=True), "at 0")
    d.line([(380, 420), (380, 270)], wire_style("#B85450", 2, arrow=True, dashed=True))
    d.text(200, 320, 170, 60, "play again: up from the level now", 13, color="#B85450")
    d.text(40, 120, 760, 60, "The stages, as <b>stage</b> holds them. <b>key up</b>: the "
           "player's stop, or <b>left</b>, the samples the key is down, reaching 0.", 15)
    d.box(40, 530, 760, 130,
          "<b>Each voice keeps</b> (voice_state_t): <b>level</b>, 22 bits, 0 to 4 194 303; "
          "<b>stage</b>; <b>key</b>, down or up; <b>left</b>, 24 bits, counted down a sample. "
          "Its note's <b>env_cfg_t</b> gives the steps: attack_step, decay_step, "
          "release_step, and sustain_level.", box_style(GRY, 15))
    # the two clocks
    x0 = 860
    d.text(x0, 120, 740, 30, "<b>Two clocks a sample</b>, in synth_voices", 16)
    d.box(x0, 160, 220, 60, "<b>vs[v]</b>: level, stage, key, left", box_style(GRY, 13))
    d.box(x0, 260, 740, 150, "", box_style(BLU, 13, "verticalAlign=top;"))
    d.text(x0 + 10, 262, 720, 26, "<b>S_PREP: env_prep</b>, every next level at once", 14)
    for k, s in enumerate(("level + attack_step", "level − decay_step",
                           "level − release_step", "the sustain level")):
        d.box(x0 + 15 + k * 180, 300, 165, 50, s, box_style(YEL, 13))
    d.text(x0 + 15, 355, 710, 50, "and the key: play (stage ATTACK, left = length), stop or "
           "left at 1 (stage RELEASE), else left − 1. Bit 22 of each sum: past full, below 0",
           13, color="#333333")
    d.box(x0, 450, 740, 110, "<b>S_PICK: env_pick</b>, the stage chooses one<br>ATTACK: up "
          "(full: DECAY); DECAY: down (at sustain: SUSTAIN); SUSTAIN: the sustain level; "
          "RELEASE: down (at 0: IDLE)", box_style(BLU, 14))
    d.box(x0, 600, 320, 60, "<b>vs[v]</b> written back", box_style(GRY, 13))
    d.box(x0 + 420, 600, 320, 60, "<b>level's top 16 bits</b> × the wave (S_VCA)",
          box_style(GRN, 13))
    d.line([(x0 + 110, 220), (x0 + 110, 260)], wire_style(arrow=True))
    d.line([(x0 + 370, 410), (x0 + 370, 450)], wire_style(arrow=True), "registered")
    d.line([(x0 + 160, 560), (x0 + 160, 600)], wire_style(arrow=True))
    d.line([(x0 + 580, 560), (x0 + 580, 600)], wire_style(arrow=True))
    d.text(x0, 670, 740, 50, "One long path, add then compare then choose, missed 108 MHz; a "
           "register between them splits it in two.", 14, color="#333333")
    # from times to steps
    rate = 24107.14
    rows = "".join(
        f"<tr><td>{n}</td><td>{ms} ms</td><td>{s}</td></tr>" for n, ms, s in
        (("pluck: attack", 3, 58254), ("pluck: decay to 0", 400, 435),
         ("organ: attack", 10, 17399), ("organ: release", 50, 3480)))
    d.box(40, 740, 1560, 200, "", box_style(YEL, 15))
    d.text(60, 750, 760, 180, "<b>From a time to a step</b>: the level moves by its step "
           "each sample, a straight line. A full swing, 2<sup>22</sup>, in t seconds:<br><br>"
           f"step = 2<sup>22</sup> / (t × {rate:.0f})<br><br>Analog synths ramp along an RC "
           "curve, fast first, then slower; a straight line in this level sounds close, and "
           "costs an adder.", 15)
    d.text(860, 760, 700, 170, "<table border=\"1\" cellpadding=\"4\" "
           "style=\"border-collapse:collapse\"><tr><th>lab_15_pkg</th><th>time</th>"
           f"<th>step</th></tr>{rows}</table>", 14)
    d.save(OUT)


#--------------------------------------------------------------------------
# 8. Four voices in one sample, and a chord
#--------------------------------------------------------------------------
def draw_voices():
    d = Drawing("lab15-voices", 1640, 900)
    d.banner("Four voices at once: a chord",
             "one data path makes the 4 voices one after the other, then they sound together")
    # one sample's clocks
    x0, y0, w = 40, 140, 1560
    d.text(x0, y0 - 30, 1200, 26, "<b>One sample: 4480 clocks</b> (108 MHz / 24 107 Hz)", 16)
    used = 218
    d.box(x0, y0, w, 50, "", cell_style(GRY))
    d.box(x0, y0, w * used / 4480 * 3, 50, "", cell_style(LAV))  # drawn 3 times wider
    d.text(x0 + w * used / 4480 * 3 + 10, y0 + 10, 1100, 30, "idle: 4262 clocks, room for "
           "82 voices at 54 clocks each (186 at 24 without the pan)", 14, color="#555555")
    d.text(x0, y0 + 55, 600, 22, "(the busy part drawn 3 times wider)", 12, color="#777777")
    # the zoom: 4 voices of 54 clocks, then the output
    zy = y0 + 110
    cw = 6.95
    colors = [BLU, GRN, YEL, ORA]
    steps = [("", 4), ("WAIT: sine", 23), ("", 3), ("PANW", 23), ("", 1)]
    for v in range(4):
        vx = x0 + v * 54 * cw
        d.box(vx, zy, 54 * cw, 34, f"<b>voice {v}</b>", cell_style(colors[v], 14))
        sx = vx
        for name, n in steps:
            d.box(sx, zy + 34, n * cw, 60, name, cell_style(colors[v], 11))
            sx += n * cw
    ox = x0 + 216 * cw
    d.box(ox, zy, 2 * cw + 40, 94, "<b>OUT</b>", cell_style(RED, 12))
    d.text(x0, zy + 100, 1560, 26, "A voice: LOAD, PREP, PICK, SINE, <b>WAIT</b> for the sine "
           "(23), VCA, LEVEL, PAN, <b>PANW</b> for the pan (23), MIX. <b>OUT</b>: left and "
           "right clipped, 218 clocks after the start", 13)
    # a chord: A minor, A3 C4 E4 under A4, at the lab's levels
    notes = [("voice 1: A3", 220.0, 96, 64), ("voice 2: C4", 261.63, 96, 128),
             ("voice 3: E4", 329.63, 96, 192), ("voice 0: A4", 440.0, 160, 128)]
    n = int(RATE * 0.02)  # 20 ms
    cy = 440
    for k, (lab, f, lv, _) in enumerate(notes):
        ys = [32767 * lv / 256 * math.sin(2 * math.pi * f * i / RATE) for i in range(0, n, 3)]
        bx = x0 + k * 395
        frame(d, bx, cy, 375, 150)
        plot(d, bx + 5, cy + 30, 365, 115, ys, -22000, 22000, "#6C8EBF", 2)
        d.text(bx + 10, cy + 3, 360, 26, f"<b>{lab}</b>, {f:g} Hz, level {lv}", 13)
    mixes = ([], [])
    for i in range(n):
        for ch, g in enumerate((math.cos, math.sin)):
            s = sum(32767 * lv / 256 * math.sin(2 * math.pi * f * i / RATE)
                    * g(math.pi / 2 * pan / 256) for _, f, lv, pan in notes)
            mixes[ch].append(max(-32767, min(32767, s)))
    frame(d, x0, cy + 180, 1160, 180)
    plot(d, x0 + 5, cy + 210, 1150, 145, mixes[1], -36000, 36000, "#6C8EBF", 2)
    plot(d, x0 + 5, cy + 210, 1150, 145, mixes[0], -36000, 36000, "#B85450", 2)
    for lim in (32767, -32767):
        yy = cy + 210 + 145 * (36000 - lim) / 72000
        d.line([(x0, yy), (x0 + 1160, yy)], wire_style("#B85450", 1, dashed=True))
    d.text(x0 + 10, cy + 183, 1140, 26, "<b>the sample</b>, 20 ms: <font color=\"#B85450\">"
           "left</font> and <font color=\"#6C8EBF\">right</font>, the 4 voices panned and "
           "added; flat where a side passes ±32767", 13)
    d.box(x0 + 1190, cy + 180, 370, 180,
          "<b>A chord</b>: the player gives voices 1, 2, 3 and 0 a note each, in four clocks "
          "(after = 0). All four start at the next sample's edge.", box_style(GRN, 14))
    d.save(OUT)


#--------------------------------------------------------------------------
# 9. How clean a sine: the spectra, from 2.sim/sine_spectrum.py's model
#--------------------------------------------------------------------------
def draw_accuracy():
    sys.path.insert(0, os.path.join(HERE, "..", "2.sim"))
    import sine_spectrum as sp
    d = Drawing("lab15-accuracy", 1640, 1060)
    d.banner("How clean a sine: the spectrum",
             "a 1502 Hz tone; every spur below it is an error of the sine, heard as a faint "
             "tone that is not in the music")
    ph = [(k * sp.STEP) & 0xFFFFFFFF for k in range(sp.NS)]
    cordic16 = lambda p: sp.cordic(p >> 12, 16)  # noqa: E731
    for row, (name, fun, color) in enumerate((
            ("<b>the table</b>, 256 a quarter (sine_rom)", lambda p: sp.table(p, 10), "#6C8EBF"),
            ("<b>the table and a line</b> (sine_interp)", sp.interp, "#82B366"),
            ("<b>CORDIC</b>, 16 steps (all three)", cordic16, "#B85450"))):
        sinad, sfdr, _ = sp.coherent(fun)
        s = np.array([fun(p) for p in ph], float)
        spec = np.abs(np.fft.rfft(s)) ** 2
        db = 10 * np.log10(spec / spec.max() + 1e-20)
        x0, y0, w, h = 60, 120 + row * 240, 1000, 220
        frame(d, x0, y0, w, h, zero=False)
        lo = -170.0
        pts, last = [], -1
        for k, v in enumerate(db):
            px = x0 + w * k / (len(db) - 1)
            py = y0 + 30 + (h - 40) * min(-v, -lo) / -lo
            if int(px) != last:
                pts.append((px, py))
                last = int(px)
            elif py < pts[-1][1]:
                pts[-1] = (px, py)
        d.line(pts, wire_style(color, 1))
        for dbv in (0, -40, -80, -120, -160):
            yy = y0 + 30 + (h - 40) * dbv / lo
            d.text(x0 - 58, yy - 11, 54, 22, f"{dbv} dB", 12, "right", "#555555")
        d.text(x0 + 15, y0 + 4, 960, 26, f"{name}: SINAD {sinad:.1f} dB, the largest spur "
               f"{sfdr:.1f} dB below", 14)
    d.text(60, 840, 1000, 22, "0 to 12 053 Hz (half the rate); " + f"{sp.NS:,}".replace(",", " ")
           + " samples, the tone on a bin, its phases between every table's entries", 12,
           color="#555555")
    # SINAD by the number of steps, and the other ways
    bars = [("CORDIC, 8 steps", lambda p: sp.cordic(p >> 12, 8), RED),
            ("CORDIC, 12 steps", lambda p: sp.cordic(p >> 12, 12), RED),
            ("CORDIC, 16 steps", cordic16, RED),
            ("table, 256 a quarter", lambda p: sp.table(p, 10), BLU),
            ("table, 1024: the same block RAM", lambda p: sp.table(p, 12), BLU),
            ("table, 16 384: 14 block RAMs", lambda p: sp.table(p, 16), BLU),
            ("table 256 and a line", sp.interp, GRN),
            ("ideal 16 bits", sp.ideal, GRY)]
    bx, by = 1110, 130
    d.text(bx, by - 10, 500, 26, "<b>SINAD</b>, dB: the tone against all its errors", 14)
    for k, (lab, fun, c) in enumerate(bars):
        v = sp.coherent(fun)[0]
        d.box(bx, by + 25 + k * 52, 470 * v / 100, 40, f"<b>{v:.1f}</b>", cell_style(c, 13,
              "align=right;spacingRight=6;"))
        d.text(bx + 470 * v / 100 + 8, by + 25 + k * 52 + 7, 300, 26, lab, 13)
    d.box(1110, 580, 500, 250, "<b>Each CORDIC step: about 6 dB</b>, one bit. Pipelined, a "
          "step is a 16th of the area; rolled or serial, it is a few clocks and a ROM entry: "
          "accuracy almost free.<br><br><b>Each 4 times the table: 12 dB</b>, and past 1024 "
          "entries, 4 times the block RAM.", box_style(YEL, 14))
    d.box(60, 880, 1550, 150,
          "<b>Three ways to a cleaner sine.</b> (1) More CORDIC steps, x and y wider: up to "
          "the 98 dB of a 16-bit sample. (2) A bigger table: 1024 entries still fit in the one "
          "block RAM, +12 dB for nothing; CORDIC's 92 dB take 14 block RAMs. (3) A line "
          "between two entries: one multiplier, 95.7 dB from the same 256. Across the tune's "
          "notes (220 Hz to 2 kHz) the largest spur stays where it is: 60 dB below the tone "
          "for the table, 105 dB for CORDIC.", box_style(GRN, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 10. Modulation: the phase, the step, the amplitude, for both sines
#--------------------------------------------------------------------------
def draw_modulation():
    d = Drawing("lab15-modulation", 1640, 900)
    d.banner("Modulation: change the pitch, the phase or the loudness while it plays",
             "the table and CORDIC take the same phase; CORDIC also gives the cosine, and "
             "scales without a multiplier")
    # the chain
    y = 160
    d.box(40, y, 170, 70, "<b>step</b><br>the pitch", box_style(GRY, 14))
    d.box(260, y, 90, 70, "<b>+ FM</b>", box_style(ORA, 15))
    d.box(400, y, 190, 70, "<b>phase += </b>", box_style(YEL, 15))
    d.box(640, y, 90, 70, "<b>+ PM</b>", box_style(ORA, 15))
    d.box(780, y, 260, 70, "<b>sine</b>: the table, or CORDIC", box_style(BLU, 15))
    d.box(1090, y, 90, 70, "<b>× AM</b>", box_style(ORA, 15))
    d.box(1230, y, 160, 70, "the voice", box_style(GRN, 15))
    for a, b in ((210, 260), (350, 400), (590, 640), (730, 780), (1040, 1090), (1180, 1230)):
        d.line([(a, y + 35), (b, y + 35)], wire_style(arrow=True))
    rows = [
        ("<b>FM</b>: add to the step", "vibrato (a 5 Hz wobble of the pitch), a slide from "
         "note to note", "the same: both only see the phase", "the same"),
        ("<b>PM</b>: add to the phase", "FM synthesis as the Yamaha DX7 did it: one sine's "
         "output added to another's phase", "the same; it reads 10 bits of the phase: a PM "
         "under a 1024th of a turn is lost", "the same; CORDIC takes 20 bits of "
         "the phase, so a small PM is not lost"),
        ("<b>AM</b>: multiply the output", "tremolo, the envelope (the VCA), ring modulation",
         "a multiplier (a DSP block): synth_voices's S_VCA", "none: start x at A × X0, not "
         "X0, and y ends at A sin"),
        ("<b>I and Q</b>: cos and sin of one phase", "a radio's mixer: shift a signal's "
         "frequency, single sideband", "a second read, a quarter turn on (the block RAM's "
         "second port)", "free: x ends as the cosine, y as the sine"),
        ("<b>rotate a vector</b> (I, Q) by the phase", "a modem's mixer: I cos − Q sin",
         "4 multipliers", "start at (I, Q) not (X0, 0): one CORDIC, no multiplier")]
    t = ("<table border=\"1\" cellpadding=\"6\" style=\"border-collapse:collapse\">"
         "<tr><th>modulation</th><th>what it is for</th><th>the table</th><th>CORDIC</th></tr>"
         + "".join(f"<tr><td>{a}</td><td>{b}</td><td>{c}</td><td>{e}</td></tr>"
                   for a, b, c, e in rows) + "</table>")
    d.text(40, 280, 1560, 420, t, 15)
    d.box(40, 730, 1560, 140,
          "<b>The phase is the common ground</b>: change the pitch (FM) or the phase (PM) "
          "and both sines follow, sample for sample. CORDIC is the vector rotator: it gives "
          "the cosine with the sine, and scales or turns any vector without a multiplier. "
          "The price: its 17 clocks a turn against the table's 2.", box_style(YEL, 16))
    d.save(OUT)




#--------------------------------------------------------------------------
# 11. CORDIC does more: the cosine, the gain, AM, the pan (cordic_rotate)
#--------------------------------------------------------------------------
def draw_rotate():
    d = Drawing("lab15-rotate", 1640, 1340)
    d.banner("CORDIC does more than sines: cordic_rotate",
             "any vector, any angle: the cosine for free, the gain undone by the same adder, "
             "AM with no multiplier, a voice turned between two speakers")
    # the vector: (a, 0) turned by the angle to (a cos, a sin)
    cx, cy, r = 200, 470, 260
    d.line([(cx - 30, cy), (cx + r + 60, cy)], wire_style("#999999", 1))
    d.line([(cx, cy + 30), (cx, cy - r - 60)], wire_style("#999999", 1))
    arc = [(cx + r * math.cos(math.radians(t)), cy - r * math.sin(math.radians(t)))
           for t in range(0, 91, 3)]
    d.line(arc, wire_style("#BBBBBB", 1, dashed=True))
    th = math.radians(35)
    ex, ey = cx + r * math.cos(th), cy - r * math.sin(th)
    d.line([(cx, cy), (cx + r, cy)], wire_style("#999999", 3, arrow=True))
    d.text(cx + r - 40, cy + 8, 160, 26, "start: (a, 0)", 14, color="#666666")
    d.line([(cx, cy), (ex, ey)], wire_style("#9033D6", 4, arrow=True))
    d.line([(ex, ey), (ex, cy)], wire_style("#6C8EBF", 2, dashed=True))
    d.line([(cx, ey), (ex, ey)], wire_style("#B85450", 2, dashed=True))
    d.text(ex + 8, ey - 34, 260, 30, "<b>(a cos θ, a sin θ)</b>", 15, color="#9033D6")
    d.text(ex - 70, cy + 34, 170, 26, "x = a cos θ", 15, color="#6C8EBF")
    d.text(cx - 190, ey - 13, 180, 26, "y = a sin θ", 15, color="#B85450", align="right")
    d.text(cx + 95, cy - 38, 60, 26, "θ", 18)
    d.text(30, 640, 520, 90, "16 turns by ±atan(2<sup>−i</sup>), each a shift and an add, as "
           "in cordic_sine: the vector ends at angle θ. Its length grew 1.6468 times on the "
           "way; five passes undo that first.", 14)
    # the four steps
    steps = [
        ("1. The cosine, for free", "x was there all along; cordic_sine threw it away. Past "
         "±90° the angle is folded to 180° − θ: the sine stays, the cosine flips, so x is "
         "negated.", BLU),
        ("2. The gain, by the same adder", "x = x ± (x >>> k), five times: × 0.60725 = "
         "1 / 1.6468 to 16 bits. Five fixed shifts of x feed the adder in place of y.", YEL),
        ("3. AM, no multiplier", "start at (envelope, 0): y = envelope × sin. The CORDIC "
         "voice comes out at its loudness; S_VCA passes it through.", GRN),
        ("4. Pan: a turn between two speakers", "turn the voice's sample s by its pan θ "
         "(0° left, 90° right): left = s cos θ, right = s sin θ.", ORA)]
    for k, (t, s, c) in enumerate(steps):
        d.box(620, 130 + k * 125, 980, 100, f"<b>{t}</b><br>{s}", box_style(c, 15))
    # the gain's passes, as bars
    gy, gx, gw = 800, 40, 520
    d.text(gx, gy - 40, 560, 30, "<b>The gain's five passes</b>: x × (1 ± 2<sup>−k</sup>)", 15)
    vals, v = [("start", 1.0)], 1.0
    for k, s in ((1, -1), (2, 1), (5, -1), (9, 1), (10, 1)):
        v *= 1 + s * 2.0 ** -k
        vals.append((f"{'−' if s < 0 else '+'} 2<sup>−{k}</sup>", v))
    for k, (lab, v) in enumerate(vals):
        yy = gy + k * 44
        d.box(gx + 110, yy, gw * v * 0.62, 34, "", cell_style(YEL if k else GRY))
        d.text(gx, yy + 4, 105, 26, lab, 14, align="right")
        d.text(gx + 120 + gw * v * 0.62, yy + 4, 120, 26, f"{v:.5f}", 14)
    tx = gx + 110 + gw * 0.62 / 1.6468
    d.line([(tx, gy - 6), (tx, gy + 6 * 44)], wire_style("#B85450", 2, dashed=True))
    d.text(tx - 90, gy + 6 * 44, 300, 26, "1 / 1.6468 = 0.60725", 13, color="#B85450")
    # the pan law
    px0, py0, pw, ph = 700, 720, 520, 300
    frame(d, px0, py0, pw, ph, zero=False)
    d.text(px0, py0 - 32, 520, 26, "<b>The pan law</b>: gain against pan, 0 left, 255 right",
           14)
    n = 64

    def pp(i):
        return px0 + 20 + (pw - 40) * i / n

    def py(v):
        return py0 + 40 + (ph - 70) * (1.0 - v)

    for f, col, w in ((lambda t: math.cos(t), "#6C8EBF", 3), (lambda t: math.sin(t), "#B85450", 3),
                      (lambda t: 1.0, "#9033D6", 2)):
        d.line([(pp(i), py(f(math.pi / 2 * i / n))) for i in range(n + 1)], wire_style(col, w))
    d.line([(pp(i), py(1 - i / n)) for i in (0, n)], wire_style("#999999", 1, dashed=True))
    d.line([(pp(i), py(i / n)) for i in (0, n)], wire_style("#999999", 1, dashed=True))
    d.text(pp(n * 0.3), py(1.0) + 4, 300, 24, "left² + right² = 1: as loud anywhere", 13,
           color="#9033D6")
    d.text(pp(1), py(0.86), 120, 24, "left: cos", 13, color="#6C8EBF")
    d.text(pp(n * 0.72), py(0.95), 120, 24, "right: sin", 13, color="#B85450")
    d.text(pp(n * 0.6), py(0.22), 200, 40, "a straight pan (grey): 0.5 each in the middle, "
           "−6 dB", 12, color="#777777")
    for v, lab in ((64, "voice 1"), (128, "voices 0, 2"), (192, "voice 3")):
        x = pp(n * v / 256)
        d.line([(x, py0 + 40), (x, py0 + ph - 30)], wire_style("#D79B00", 1, dashed=True))
        d.text(x - 50, py0 + ph - 28, 100, 24, lab, 12, align="center", color="#D79B00")
    d.text(px0 + pw + 20, py0 + 20, 360, 280,
           "In the middle each side gets <b>0.71</b> (−3 dB), not 0.5: two speakers at 0.71 "
           "carry the same power as one at 1.<br><br>The chord spreads: voice 1 at 22.5° "
           "(0.92 left, 0.38 right), voice 3 at 67.5°. The tune stays in the middle.", 14)
    # one voice now: the CORDIC twice
    vy = 1130
    d.text(40, vy - 34, 1200, 28, "<b>One voice, 54 clocks</b>: the CORDIC used twice", 15)
    parts = [("L", 1, GRY), ("P", 1, GRY), ("P", 1, GRY), ("S", 1, BLU),
             ("WAIT: envelope × sine, 23", 23, BLU), ("V", 1, GRY), ("L", 1, GRY),
             ("P", 1, ORA), ("PANW: left, right, 23", 23, ORA), ("M", 1, GRY)]
    cw, sx = 28.0, 40
    for name, k, c in parts:
        d.box(sx, vy, k * cw, 50, name, cell_style(c, 13))
        sx += k * cw
    d.text(40, vy + 56, 1560, 26, "LOAD, PREP, PICK, <b>SINE</b> (start), WAIT, VCA, LEVEL, "
           "<b>PAN</b> (start), PANW, MIX. Four voices: 218 of 4480 clocks; room for 82.", 13,
           color="#555555")
    d.box(40, vy + 100, 1560, 90,
          "<b>One block, four jobs</b>: the sine, the cosine, AM and the pan, by shifts and "
          "adds. Alone it is 1.5 times the rolled sine (Yosys: 522 LUT, 186 ALU against 341, "
          "137): the second output, x, and the gain's shifts.", box_style(YEL, 15))
    d.save(OUT)


#--------------------------------------------------------------------------
# 13. Look it up: a quarter of a sine, the whole turn (lab 15, step 2)
#--------------------------------------------------------------------------
def draw_quarter():
    d = Drawing("lab15-quarter", 1640, 1180)
    d.banner("Look it up: 256 entries, a whole sine",
             "the table holds a quarter of a turn; the phase's top two bits mirror it and "
             "negate it into the other three")
    # the phase's top 10 bits
    y = 120
    d.text(40, y, 700, 28, "<b>the phase</b>: its top 10 bits, 1024 points a turn", 15)
    bits = [("9", RED), ("8", ORA)] + [(str(b), BLU) for b in range(7, -1, -1)]
    for k, (b, c) in enumerate(bits):
        d.box(40 + k * 50, y + 34, 50, 44, f"<b>{b}</b>", cell_style(c, 14))
    d.text(40, y + 80, 50, 22, "<b>sign</b>", 12, "center", "#B85450")
    d.text(90, y + 80, 50, 22, "<b>mirror</b>", 12, "center", "#D79B00")
    d.text(140, y + 80, 400, 22, "<b>a</b>: the address, 0 to 255", 12, "center", "#6C8EBF")
    # the hardware: two clocks
    d.box(600, 200, 170, 70, "<b>bit 8 ? ~a : a</b><br>8 inverters", box_style(ORA, 14))
    d.line([(540, y + 56), (570, y + 56), (570, 235), (600, 235)], wire_style(arrow=True))
    dx, dy = 820, 120
    d.box(dx, dy, 160, 290, "<b>decoder</b><br><br>8 bits in, 256 row selects out: each an "
          "AND of the 8 bits or their inverses. Exactly one is 1.", box_style(ORA, 14))
    d.line([(770, 235), (dx, 235)], wire_style(arrow=True), "8")
    rx, ry, rw = 1040, 120, 260
    shown = [0, 1, 2, None, 163, None, 254, 255]
    vals = [round(32767 * math.sin(2 * math.pi * (i + 0.5) / 1024)) for i in range(256)]
    for k, i in enumerate(shown):
        yy = ry + k * 36
        if i is None:
            d.text(rx, yy, rw, 32, "⋮", 18, "center", "#777777")
            continue
        lit = (i == 163)
        d.box(rx, yy, rw, 32, f"row {i}: {vals[i]}", cell_style(YEL if lit else GRY, 13,
              "fontStyle=1;" if lit else ""))
        d.line([(dx + 160, yy + 16), (rx, yy + 16)], wire_style("#D79B00" if lit else "#BBBBBB",
                                                               3 if lit else 1))
    d.text(rx - 20, ry + 8 * 36, rw + 40, 24, "256 rows of 15 bits: 1 block RAM", 13, "center",
           "#555555")
    ly = ry + 4 * 36 + 16
    d.box(1360, ly - 35, 150, 70, "<b>bit 9 ? −q : q</b><br>the sign", box_style(RED, 14))
    d.line([(rx + rw, ly), (1360, ly)], wire_style("#D79B00", 3, arrow=True), "q")
    d.line([(1510, ly), (1550, ly)], wire_style(arrow=True))
    d.text(1552, ly - 15, 60, 30, "<b>sine</b>", 15)
    d.box(dx, 440, rx + rw - dx, 30, "clock 1: the read", cell_style(BLU, 13))
    d.box(1360, 440, 150, 30, "clock 2", cell_style(BLU, 13))
    d.text(40, 260, 520, 200, "<b>Not searched</b>: the phase's bits are the address, and "
           "the decoder lights one row at once. 256 rows or 16 384, one read: in software, "
           "<b>sine[i]</b> is one load, not a loop.", 15)
    # the turn, quarter by quarter
    x0, y0, w, h = 40, 500, 1560, 440
    frame(d, x0, y0, w, h)
    quarters = [("00", "t[a]", "the table as it is", BLU),
                ("01", "t[~a]", "read backwards: mirrored", ORA),
                ("10", "−t[a]", "negated", RED),
                ("11", "−t[~a]", "mirrored and negated", LAV)]
    t = [round(32767 * math.sin(2 * math.pi * (i + 0.5) / 1024)) for i in range(256)]
    qw = w / 4
    for k, (b98, f, what, c) in enumerate(quarters):
        qx = x0 + k * qw
        if k:
            d.line([(qx, y0), (qx, y0 + h)], wire_style("#BBBBBB", 1, dashed=True))
        d.box(qx + 10, y0 + (h - 66 if k < 2 else 8), qw - 20, 58,
              f"<b>bits 9, 8 = {b98}: {f}</b><br>{what}", box_style(c, 14))
        pts = []
        for j in range(0, 257, 4):
            i = k * 256 + min(j, 255)
            v = 32767 * math.sin(2 * math.pi * (i + 0.5) / 1024)
            pts.append((qx + qw * min(j, 256) / 256, y0 + h / 2 - (h / 2 - 20) * v / 32767))
        d.line(pts, wire_style(c[1], 4))
        for j in range(8, 256, 16):  # every 16th entry, a dot
            a = j if k in (0, 2) else 255 - j
            v = t[a] * (1 if k < 2 else -1)
            px = qx + qw * (j + 0.5) / 256
            py = y0 + h / 2 - (h / 2 - 20) * v / 32767
            d.box(px - 5, py - 5, 10, 10, "", f"ellipse;fillColor={c[1]};strokeColor={c[1]};")
    d.text(x0 + 10, y0 + h + 6, 400, 24, "0°", 13, color="#555555")
    for k, deg in enumerate(("90°", "180°", "270°", "360°")):
        d.text(x0 + (k + 1) * qw - 60, y0 + h + 6, 60, 24, deg, 13, "right", "#555555")
    d.text(x0 + 10, y0 + h + 32, 1500, 24, "the dots: every 16th entry. Each entry is the sine "
           "at the middle of its 1024th of a turn, so the mirror is exact: entry 255 − a is ~a",
           13, color="#555555")
    d.box(40, 1020, 1560, 140,
          "<b>A quarter is enough.</b> The sine rises 0 to 90°, falls back the same way to "
          "180° (the same entries read backwards: 255 − a, which in 8 bits is ~a, 8 inverters), "
          "and the second half is the first, negated. 256 entries of 15 bits, 3.75 Kbit, give "
          "1024 points a turn: a quarter of the memory, for 8 inverters and a negation. The "
          "16th bit, the sign, is not stored either.", box_style(GRN, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 14. Compute it: CORDIC, pipelined (lab 15, step 2)
#--------------------------------------------------------------------------
def draw_pipeline():
    d = Drawing("lab15-pipeline", 1640, 1180)
    d.banner("Compute it: CORDIC turns a vector, 16 times, one stage each",
             "each turn is two shifts and three adds; 16 stages in a row make a new sine "
             "sample every clock")
    # the turns, for 60 degrees
    cx, cy, r = 70, 600, 430
    d.line([(cx - 20, cy), (cx + r + 30, cy)], wire_style("#999999", 1))
    d.line([(cx, cy + 20), (cx, cy - r - 30)], wire_style("#999999", 1))
    arc = [(cx + r * math.cos(math.radians(a)), cy - r * math.sin(math.radians(a)))
           for a in range(0, 91, 3)]
    d.line(arc, wire_style("#CCCCCC", 1, dashed=True))
    target = math.radians(60)
    K = 1.0
    for i in range(16):
        K /= math.sqrt(1 + 2 ** (-2 * i))
    x, y, z = K, 0.0, target
    pts, dirs = [(x, y)], []
    for i in range(16):
        s = 1 if z >= 0 else -1
        x, y = x - s * y * 2 ** -i, y + s * x * 2 ** -i
        z -= s * math.atan(2 ** -i)
        pts.append((x, y))
        dirs.append(s)
    colors = ["#999999", "#D79B00", "#82B366", "#6C8EBF", "#9673A6", "#B85450"]
    for i in range(5):
        px, py = pts[i]
        d.line([(cx, cy), (cx + r * px, cy - r * py)], wire_style(colors[i], 3, arrow=True))
        d.text(cx + r * px + 6, cy - r * py - 10, 40, 22, f"<b>{i}</b>", 14, color=colors[i])
    px, py = pts[16]
    d.line([(cx, cy), (cx + r * px, cy - r * py)], wire_style("#000000", 3, arrow=True))
    d.text(cx + r * px - 4, cy - r * py - 34, 60, 22, "<b>16</b>", 14)
    d.line([(cx + r * px, cy - r * py), (cx + r * px, cy)], wire_style("#9033D6", 3, dashed=True))
    d.text(cx + r * px + 8, cy - r * py / 2 - 12, 200, 48,
           "<b>y = the sine</b><br>sin 60° = 0.866", 14, color="#9033D6")
    d.text(cx + 150, cy - 50, 60, 24, "60°", 15)
    d.text(30, cy + 30, 560, 80, "<b>0</b>: start at (X0, 0). <b>1 to 16</b>: turn by "
           "±atan(2<sup>−i</sup>), whichever way brings the angle left, z, nearer to 0. "
           "Shown: 0 to 4, and 16", 14)
    # one stage, the hardware
    sx, sy = 640, 130
    d.text(sx, sy, 960, 28, "<b>Stage i</b>: two shifts cross over; z's sign picks the way, up "
           "(z ≥ 0) or down", 16)
    cs = [sx + 130 + k * 320 for k in range(3)]
    for name, c in zip("xyz", cs):
        d.box(c - 100, sy + 50, 200, 44, f"<b>{name}</b>", cell_style(YEL, 15))
        d.line([(c - 60, sy + 94), (c - 60, sy + 290)], wire_style(arrow=True))
    for t, c in (("x &gt;&gt;&gt; i", cs[0]), ("y &gt;&gt;&gt; i", cs[1])):
        d.box(c - 20, sy + 130, 160, 50, f"<b>{t}</b><br>wires, no logic", box_style(GRY, 13))
        d.line([(c + 60, sy + 94), (c + 60, sy + 130)], wire_style(arrow=True))
    d.box(cs[2] - 20, sy + 130, 160, 50, "<b>atan(2<sup>−i</sup>)</b><br>a constant",
          box_style(GRY, 13))
    d.line([(cs[2] + 60, sy + 180), (cs[2] + 60, sy + 290)], wire_style(arrow=True))
    # the cross-over: x's shift into y's adder, y's into x's
    d.line([(cs[0] + 60, sy + 180), (cs[1] + 60, sy + 290)], wire_style("#6C8EBF", 3, arrow=True))
    d.line([(cs[1] + 60, sy + 180), (cs[0] + 60, sy + 290)], wire_style("#D79B00", 3, arrow=True))
    adds = ("x ∓ (y &gt;&gt;&gt; i)", "y ± (x &gt;&gt;&gt; i)", "z ∓ atan(2<sup>−i</sup>)")
    for t, c in zip(adds, cs):
        d.box(c - 110, sy + 290, 220, 56, f"<b>{t}</b><br>add or subtract", box_style(BLU, 13))
        d.line([(c, sy + 346), (c, sy + 430)], wire_style(arrow=True))
        d.box(c - 100, sy + 430, 200, 44, f"<b>{"xyz"[cs.index(c)]}'</b>", cell_style(YEL, 15))
    # the way, from z's sign, to all three adders
    wy = sy + 390
    d.line([(cs[2] + 100, sy + 72), (cs[2] + 150, sy + 72), (cs[2] + 150, wy), (cs[0] - 140, wy),
            (cs[0] - 140, sy + 318), (cs[0] - 110, sy + 318)],
           wire_style("#B85450", 2, arrow=True, dashed=True))
    for c in cs[1:]:
        d.line([(c - 140, wy), (c - 140, sy + 318), (c - 110, sy + 318)],
               wire_style("#B85450", 2, arrow=True, dashed=True))
    d.text(cs[1] + 10, wy + 2, 200, 24, "z's sign: the way", 13, color="#B85450")
    d.text(sx, sy + 490, 960, 50, "A shift by a fixed i is only wiring. The stage's logic is "
           "its three adders: no table, no multiplier.", 14, color="#333333")
    # the pipeline
    py0 = 780
    d.text(40, py0 - 40, 1560, 28, "<b>16 stages in a row</b>, each turning by its own "
           "angle; a register after each", 16)
    d.box(40, py0, 90, 60, "<b>fold</b><br>X0", cell_style(ORA, 13))
    cw = 1290 / 16
    for i in range(16):
        deg = math.degrees(math.atan(2 ** -i))
        ang = f"{deg:.1f}" if deg >= 1 else f"{deg:.2g}"
        d.box(140 + i * cw, py0, cw - 6, 60, f"<b>{i + 1}</b><br>{ang}°",
              cell_style(BLU, 12))
    d.box(1440, py0, 160, 60, "<b>round</b><br>y → sine", cell_style(GRN, 13))
    d.text(40, py0 + 66, 1560, 24, "clock: 1, then one a stage, then 1: <b>18 clocks</b> from "
           "a phase to its sine", 13, color="#555555")
    # in flight
    fy = py0 + 110
    d.text(40, fy, 1560, 26, "<b>In flight</b>: on each clock every stage holds a different "
           "phase, one step further along. A new phase goes in, a finished sine comes out.", 14)
    for i in range(16):
        d.box(140 + i * cw, fy + 34, cw - 6, 30, f"p<sub>{20 - i}</sub>",
              cell_style(LAV, 12))
    d.box(40, fy + 34, 90, 30, "p<sub>21</sub>", cell_style(LAV, 12))
    d.box(1440, fy + 34, 160, 30, "sin p<sub>4</sub>", cell_style(GRN, 12))
    d.box(40, fy + 90, 1560, 110,
          "<b>Every clock, one sine sample.</b> The angles get smaller, each about half the "
          "last: each stage adds a bit of accuracy, and 16 stages give 16 bits. Each turn "
          "also stretches the vector by √(1 + 2<sup>−2i</sup>), 1.6468 over all 16, so it "
          "starts shorter, X0 = 32767 / 1.6468 = 19 898. The angle is first folded into −90° "
          "to +90°, where the turns reach (sin(180° − a) = sin a).", box_style(GRN, 15))
    d.save(OUT)


if __name__ == "__main__":
    draw_blocks()
    draw_waves()
    draw_cordic()
    draw_adsr()
    draw_alias()
    draw_fold()
    draw_lookup()
    draw_envelope()
    draw_voices()
    draw_accuracy()
    draw_modulation()
    draw_rotate()
    draw_quarter()
    draw_pipeline()
