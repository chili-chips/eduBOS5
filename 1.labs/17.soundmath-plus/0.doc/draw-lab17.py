#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 17, as draw.io files (lab17-*.drawio), from the
# benches' output (SIMS=verilator bash 2.sim/run-sim.sh): the engine's
# samples (additive.txt: the square, then the bell) and the chip's sound
# (lab17.wav, notes.csv: where each note starts, its step and preset).
#
#   python3 0.doc/draw-lab17.py [sim_out] [out_dir]
#
# sim_out: default 2.sim/output; out_dir: default 0.doc. Then export each
# to PNG with draw.io (draw.io -x -f png -s 1.25 -b 0 -o x.png x.drawio).

import csv
import html
import math
import os
import sys
import wave

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SIM = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "2.sim", "output")
OUT = sys.argv[2] if len(sys.argv) > 2 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # logic, our blocks
BLU = ("#DAE8FC", "#6C8EBF")  # memories
GRN = ("#D5E8D4", "#82B366")  # outputs, good
LAV = ("#E1D5E7", "#9673A6")  # blocks of earlier labs
GRY = ("#F5F5F5", "#666666")  # spare
ORA = ("#FAD7AC", "#D79B00")  # clocks
RED = ("#F8CECC", "#B85450")  # too far off
DARK = ("#2B2B2B", "#000000")  # chips that are not ours
PURPLE = "#9033D6"
C_ADD = "#6C8EBF"   # the additive sound
C_PHASE = "#B85450"  # lab 15's, from the phase
C_PART = ["#B85450", "#D79B00", "#82B366", "#6C8EBF", "#9673A6", "#D6B656", "#56A0A0",
          "#A0522D", "#9033D6", "#2B7A2B", "#555555"]

RATE = 108e6 / (64 * 70)  # 24 107.14 Hz
AMP1 = 32767 * 65535 / 65536 / 256  # a gain step's amplitude
PRESETS = ["JAZZ", "FULL", "HOLLOW", "SQUARE", "SQUARE15", "SAW", "SAW15", "PLUCK", "BELL"]
BAR_FEET = ["16'", "5⅓'", "8'", "4'", "2⅔'", "2'", "1⅗'", "1⅓'", "1'"]
BAR_RATIO = [0.5, 1.5, 1, 2, 3, 4, 5, 6, 8]
BELL = [(0.56, 0, 17), (0.56, 1, 11), (0.92, 0, 17), (0.92, 1.7, 30), (1.19, 0, 44),
        (1.7, 0, 28), (2, 0, 24), (2.74, 0, 22), (3, 0, 22), (3.76, 0, 17), (4.07, 0, 22)]
BELL_RATIO = [573, 573, 942, 942, 1219, 1741, 2048, 2806, 3072, 3850, 4168]
BELL_DETUNE = [0, 696, 0, 1183, 0, 0, 0, 0, 0, 0, 0]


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


def frame(d, x0, y0, w, h, zero=True):
    d.box(x0, y0, w, h, "", "rounded=0;whiteSpace=wrap;html=1;fillColor=#FFFFFF;"
          "strokeColor=#BBBBBB;strokeWidth=1;")
    if zero:
        d.line([(x0, y0 + h / 2), (x0 + w, y0 + h / 2)], wire_style("#BBBBBB", 1, dashed=True))


def plot(d, x0, y0, w, h, ys, lo, hi, color, width=2, dashed=False):
    """ys as a line in the box x0, y0, w, h; lo..hi the value range"""
    n = len(ys)
    pts = [(x0 + w * i / (n - 1), y0 + h * (hi - v) / (hi - lo)) for i, v in enumerate(ys)]
    keep, last = [], None
    for p in pts:  # one point a pixel or so
        px = round(p[0] * 2)
        if px != last:
            keep.append(p)
            last = px
    d.line(keep, wire_style(color, width, dashed=dashed))


#--------------------------------------------------------------------------
# the data
#--------------------------------------------------------------------------
def engine_samples():
    with open(os.path.join(SIM, "additive.txt")) as f:
        return np.array([int(v) for v in f.read().split()], dtype=float)


def chip_sound():
    with wave.open(os.path.join(SIM, "lab17.wav")) as w:
        raw = w.readframes(w.getnframes())
        s = np.frombuffer(raw, dtype="<i2").astype(float)
        return s[::w.getnchannels()]


def chip_notes():
    with open(os.path.join(SIM, "notes.csv")) as f:
        return [{k: int(v) for k, v in r.items()} for r in csv.DictReader(f)]


def level(seg, hz):
    """the amplitude of the sine at hz: one bin of a Hann-windowed transform"""
    n = len(seg)
    win = np.hanning(n)
    t = np.arange(n)
    return 2 * abs(np.sum(seg * win * np.exp(-2j * np.pi * hz * t / RATE))) / np.sum(win)


def note_of(notes, preset):
    """the longest note of a preset, without the percussion: its first sample,
    its length, its pitch in Hz"""
    ns = [n for n in notes if n["preset"] == preset and n["perc"] == 0]
    n = max(ns, key=lambda n: n["length"])
    return n["sample"], n["length"], n["step"] * RATE / 2**32


def db(a, ref):
    return 20 * math.log10(max(a, 1e-3) / ref)


#--------------------------------------------------------------------------
# 1. The chip, block by block
#--------------------------------------------------------------------------
def draw_blocks():
    d = Drawing("lab17-blocks", 1700, 860)
    d.banner("lab_17: additive synthesis",
             "32 sines, each its own pitch, loudness and envelope, added: one datapath, "
             "partial after partial, 7 clocks each")
    fx0, fx1, fy0, fy1 = 190, 1330, 110, 710
    d.box(fx0, fy0, fx1 - fx0, fy1 - fy0, "",
          "rounded=0;whiteSpace=wrap;html=1;fillColor=#FEFCEF;strokeColor=#000000;strokeWidth=2;")
    d.text(fx0 + 20, fy1 - 36, 700, 30, "<b>GW2AR-18 FPGA</b>: one clock, 108 MHz, to every "
           "block", 15, color="#555555")
    d.box(20, 130, 120, 60, "<b>27 MHz</b><br>oscillator", box_style(GRN, 15))
    d.pin(150, 140, 4)
    d.box(220, 125, 250, 70, "<b>fpga_pll</b><br>27 MHz × 4 = 108 MHz", box_style(ORA, 15))
    d.line([(140, 160), (150, 160)], wire_style(arrow=True))
    d.line([(190, 160), (220, 160)], wire_style(arrow=True))
    for i, (s, p, what) in enumerate((("S1", 88, "the next preset"),
                                      ("S2", 87, "the percussion"))):
        y = 250 + i * 100
        d.text(20, y - 5, 125, 50, f"<b>{s}</b>: {what}", 15)
        d.pin(150, y, p)
        d.box(220, y - 10, 180, 60, "<b>button_press</b>", box_style(GRN, 14))
        d.line([(190, y + 20), (220, y + 20)], wire_style(arrow=True))
    d.box(220, 450, 250, 200,
          "<b>drawbar_player</b><br>in the CPU's place<br><br>a ROM of the 9 presets, "
          "32 partials each: <b>set</b> them; then the tune: <b>play</b> a note",
          box_style(YEL, 14))
    d.line([(400, 270), (440, 270), (440, 450)], wire_style("#D79B00", 2, arrow=True))
    d.line([(400, 370), (430, 370), (430, 450)], wire_style("#D79B00", 2, arrow=True))
    d.line([(470, 520), (520, 520)], wire_style(arrow=True), "set")
    d.line([(470, 600), (520, 600)], wire_style(arrow=True), "play")
    # the engine
    d.box(520, 130, 560, 550, "", box_style(LAV, 14, "verticalAlign=top;"))
    d.text(535, 135, 540, 30, "<b>synth_additive</b>: partial p = 0 to 31, one after "
           "the other", 15)
    d.box(540, 175, 250, 80, "<b>cfg_ram</b>, 32 × 101 bits<br>voice, ratio, detune, "
          "gain, envelope", box_style(BLU, 13))
    d.box(810, 175, 250, 80, "<b>state_ram</b>, 32 × 57 bits<br>phase, level, stage",
          box_style(BLU, 13))
    steps = [("<b>step</b> = note step × ratio / 1024 + detune; at half the rate or "
              "above: muted", YEL),
             ("<b>phase += step</b>; the sine from lab 15's table (sine_rom)", YEL),
             ("<b>× envelope</b>: ADSR, lab 15's, one a partial", YEL),
             ("<b>× gain</b>: 0 to 255 (a DSP multiply)", YEL),
             ("<b>+ sum</b>; after partial 31: clipped to ±32767", YEL)]
    for k, (t, c) in enumerate(steps):
        y = 280 + k * 75
        d.box(540, y, 520, 55, t, box_style(c, 13))
        if k:
            d.line([(800, y - 20), (800, y)], wire_style(arrow=True))
    d.line([(665, 255), (665, 280)], wire_style(arrow=True))
    d.line([(935, 255), (935, 280)], wire_style(arrow=True))
    d.text(560, 645, 500, 28, "7 clocks a partial: 32 take 228 of a sample's 4480", 13,
           color="#555555")
    # the I2S master
    d.box(1110, 560, 200, 100, "<b>i2s_master</b> (lab 14)<br>FIFO 32 samples<br>24 107 Hz",
          box_style(LAV, 14))
    d.line([(1060, 607), (1110, 607)], wire_style(arrow=True), "sample")
    for k, (name, p) in enumerate((("BCLK", 56), ("LRCK", 55), ("DIN", 54), ("PA_EN", 51))):
        y = 140 + k * 45
        d.pin(1350, y, p)
        d.text(1395, y + 8, 70, 24, name, 13)
    d.line([(1310, 610), (1320, 610), (1320, 160), (1350, 160)], wire_style(arrow=True))
    d.box(1470, 130, 120, 180, "<b>MAX98357A</b><br>3 W class D", box_style(DARK, 15,
                                                                           "fontColor=#FFFFFF;"))
    d.box(1610, 180, 70, 80, "speaker", box_style(GRY, 13))
    d.text(1350, 330, 330, 140, "<b>LED0-3</b>: the preset's number<br><b>LED4</b>: the "
           "percussion<br><b>LED5</b>: a click (the FIFO ran empty)", 13)
    d.box(20, 740, 1660, 100,
          "<b>In eduSOC</b> the CPU is the player: <b>csr.synth</b> gains <b>ratio</b>, "
          "<b>tone</b> and <b>partial</b>; a partial takes its envelope from rise and fall; "
          "<b>play</b> with <b>add</b> starts a note for the partials. <b>synth_audio</b> adds "
          "the partials to lab 15's voices. <b>organ.c</b> plays drawbars, a bell and a chord; "
          "<b>synth_clocks.c</b> measures nine sines in software.", box_style(GRN, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 2. A square from its odd harmonics, and Gibbs's ripple
#--------------------------------------------------------------------------
def draw_square():
    s = engine_samples()
    d = Drawing("lab17-square", 1640, 900)
    d.banner("A square, built from sines",
             "odd harmonics 1, 3, 5 ... 15 at 1/k each (PRESET SQUARE, A4): the more you add, "
             "the squarer it gets; the overshoot at the edges stays")
    f0, per = 440.0, RATE / 440.0
    t = np.arange(0, 2 * per, 0.25)
    x0, y0, w, h = 60, 130, 1000, 520
    frame(d, x0, y0, w, h)
    top = 160 * AMP1 * 1.25
    for n, color in ((1, "#BBBBBB"), (3, "#D79B00"), (7, "#82B366")):
        ys = sum(round(160 / k) * AMP1 * np.sin(2 * np.pi * k * f0 * t / RATE)
                 for k in range(1, n + 1, 2))
        plot(d, x0, y0, w, h, list(ys), -top, top, color, 2)
    # the chip's own samples, 2 periods
    start = 1000
    seg = s[start:start + int(2 * per) + 1]
    plot(d, x0, y0, w, h, list(seg), -top, top, C_ADD, 3)
    sq = 160 * AMP1 * math.pi / 4
    for v in (sq, -sq):
        yv = y0 + h * (top - v) / (2 * top)
        d.line([(x0, yv), (x0 + w, yv)], wire_style("#555555", 1, dashed=True))
    pk = max(abs(seg))
    ypk = y0 + h * (top - pk) / (2 * top)
    d.text(x0 + w - 330, ypk - 30, 320, 26, f"<b>Gibbs</b>: {pk:.0f}, "
           f"{50 * (pk / sq - 1):.1f}% of the jump over", 14, "right", C_ADD)
    d.text(x0 + 10, y0 + 6, 520, 24, "dashed: the square the sines aim at, ±"
           f"{sq:.0f}", 13, color="#555555")
    keys = [("#BBBBBB", "harmonic 1 alone"), ("#D79B00", "1 + 3"), ("#82B366", "1 + 3 + 5 + 7"),
            (C_ADD, "1 to 15: the chip's samples (tb_additive)")]
    for k, (c, label) in enumerate(keys):
        d.line([(x0 + 10 + k * 245, y0 + h + 25), (x0 + 50 + k * 245, y0 + h + 25)],
               wire_style(c, 3))
        d.text(x0 + 55 + k * 245, y0 + h + 12, 190, 26, label, 13)
    # the levels, measured
    bx, by, bw, bh = 1120, 130, 470, 520
    frame(d, bx, by, bw, bh, zero=False)
    ref = level(s[1000:9192], f0)
    for k in range(1, 16):
        a = level(s[1000:9192], k * f0)
        hgt = bh * 0.9 * a / ref
        x = bx + 10 + (k - 1) * 30
        d.box(x, by + bh - hgt, 22, max(hgt, 1), "", cell_style(GRN if k % 2 else RED, 10))
        d.text(x - 4, by + bh + 2, 30, 20, str(k), 12, "center")
        if k % 2:
            yw = by + bh - bh * 0.9 / k
            d.line([(x - 3, yw), (x + 25, yw)], wire_style("#000000", 2))
    d.text(bx, by + bh + 22, bw, 26, "harmonic k: measured level (bars), 1/k (black)", 13,
           "center", "#555555")
    d.text(60, 720, 1530, 160,
           "Fourier: a square is its odd harmonics, harmonic k at 1/k of the first. The "
           "engine adds 8 of them, one partial each. The even ones are absent: the bench "
           "finds them below 0.1% of the first. Each odd one is within 0.001 dB of its gain. "
           "Near each edge the sum overshoots: <b>Gibbs's ripple</b>, about 9% of the jump. "
           "More harmonics make it narrower, never smaller. A square from the phase (lab 15) "
           "has no such ripple, but its harmonics go on past half the sample rate and fold "
           "back as noise: the next drawing.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 3. Lab 15's square and saw, against the additive ones
#--------------------------------------------------------------------------
def spectrum(seg, f0, x0, y0, w, h, d, color):
    n = len(seg)
    win = np.blackman(n)
    mag = np.abs(np.fft.rfft(seg * win))
    mag /= mag.max()
    freqs = np.fft.rfftfreq(n, 1 / RATE)
    frame(d, x0, y0, w, h, zero=False)
    lo = -80
    pts = []
    for f, m in zip(freqs, mag):
        v = max(20 * math.log10(max(m, 1e-9)), lo)
        pts.append((x0 + w * f / (RATE / 2), y0 + h * v / lo))
    keep, last = [], None
    for p in pts:
        px = round(p[0])
        if px != last:
            keep.append(p)
            last = px
    d.line(keep, wire_style(color, 1))
    for v in (-20, -40, -60):
        yv = y0 + h * v / lo
        d.line([(x0, yv), (x0 + w, yv)], wire_style("#DDDDDD", 1, dashed=True))
        d.text(x0 - 44, yv - 10, 40, 20, f"{v}", 11, "right", "#777777")
    d.text(x0 + w - 120, y0 + h + 2, 120, 20, "12 kHz", 11, "right", "#777777")
    d.text(x0, y0 + h + 2, 120, 20, "0 Hz", 11, "left", "#777777")


def draw_compare():
    snd, notes = chip_sound(), chip_notes()
    d = Drawing("lab17-compare", 1640, 1130)
    d.banner("From the phase, or from sines",
             "the chip's sound (tb_lab_17): lab 15's square and saw, and the same built from "
             "sines; the spectra in dB, 0 to 12 kHz")
    rows = [(4, "SQUARE15: lab 15's square, from the phase", C_PHASE),
            (3, "SQUARE: 8 odd harmonics", C_ADD),
            (6, "SAW15: lab 15's saw, from the phase", C_PHASE),
            (5, "SAW: 16 harmonics", C_ADD)]
    y = 120
    for pre, label, color in rows:
        start, length, f0 = note_of(notes, pre)
        per = RATE / f0
        a = start + length // 2
        seg = snd[a:a + int(3 * per)]
        frame(d, 60, y + 28, 700, 170)
        plot(d, 60, y + 28, 700, 170, list(seg), -21000, 21000, color, 2)
        d.text(60, y, 700, 26, f"<b>{label}</b>, {f0:.1f} Hz", 15, color=color)
        spec = snd[start + 300:start + length - 300]
        spec = spec[:1 << int(math.log2(len(spec)))]
        spectrum(spec, f0, 860, y + 28, 720, 170, d, color)
        y += 225
    d.text(60, 1030, 1530, 90,
           "From the phase (red), a square and a saw have every harmonic, up past half the "
           "sample rate, where they fold back as tones that are not in the note (aliases: "
           "the grass between the harmonics). Built from sines (blue), the sound stops where "
           "its last partial does: no aliases, at the cost of a duller top. The ear does not "
           "hear phase: the additive saw falls where lab 15's rises, and they sound alike.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 4. Drawbars: three registrations, their spectra
#--------------------------------------------------------------------------
def draw_drawbars():
    snd, notes = chip_sound(), chip_notes()
    d = Drawing("lab17-drawbars", 1640, 860)
    d.banner("Drawbars: a Hammond organ's registrations",
             "nine sines at fixed ratios to the note; each bar pulls one in, 0 to 8; their "
             "levels in the chip's sound (tb_lab_17)")
    regs = [(0, "88 8000 000", "JAZZ: Jimmy Smith's"),
            (1, "88 8888 888", "FULL: all nine"),
            (2, "00 8080 800", "HOLLOW: odd harmonics, a clarinet")]
    colors = ["#8B4513", "#8B4513", "#FFFFFF", "#FFFFFF", "#2B2B2B", "#FFFFFF", "#2B2B2B",
              "#2B2B2B", "#FFFFFF"]  # Hammond: brown subharmonics, white octaves, black
    for r, (pre, bars, name) in enumerate(regs):
        x0 = 60 + r * 530
        lv = [int(c) for c in bars.replace(" ", "")]
        d.text(x0, 110, 500, 30, f"<b>{name}</b>: {bars}", 16)
        for b in range(9):
            x = x0 + b * 52
            d.box(x, 150, 40, 30 + lv[b] * 22, f"{lv[b]}",
                  f"rounded=0;whiteSpace=wrap;html=1;fillColor={colors[b]};strokeColor=#000000;"
                  f"fontColor={'#000000' if colors[b] == '#FFFFFF' else '#FFFFFF'};"
                  f"verticalAlign=bottom;fontSize=13;{FONT}")
            d.text(x - 6, 360, 52, 22, BAR_FEET[b], 13, "center")
        # the levels, measured
        start, length, f0 = note_of(notes, pre)
        seg = snd[start + 300:start + length - 300]
        frame(d, x0, 400, 480, 290, zero=False)
        top = 24 * AMP1 * 1.15
        for b in range(9):
            a = level(seg, BAR_RATIO[b] * f0)
            hgt = 290 * a / top
            x = x0 + 12 + b * 52
            d.box(x, 690 - hgt, 34, max(hgt, 1), "", cell_style(GRN, 10))
            yw = 690 - 290 * 3 * lv[b] * AMP1 / top
            d.line([(x - 4, yw), (x + 38, yw)], wire_style("#000000", 2))
            d.text(x - 10, 692, 54, 20, f"{BAR_RATIO[b] * f0:.0f}", 11, "center", "#555555")
        d.text(x0, 712, 480, 22, f"Hz, the note {f0:.1f} Hz; bars measured, black: the "
               "drawbar's", 12, "center", "#555555")
    d.text(60, 750, 1530, 100,
           "A tone wheel organ (Hammond, 1935) is an additive synthesizer: 91 spinning wheels "
           "make sines, and nine drawbars mix them. The names are pipe lengths: 8' is the "
           "note, 16' an octave below, 4' an octave above, 2⅔' the third harmonic. Here a "
           "drawbar's level is a partial's gain: 3 a step. The bench measures each of the "
           "nine within 0.01 dB; a bar at 0 is absent.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 5. Risset's bell: each partial dies at its own pace
#--------------------------------------------------------------------------
def draw_bell():
    s = engine_samples()
    b0, n = 10900, 30000
    seg = s[b0:b0 + n]
    f0 = 440.0
    d = Drawing("lab17-bell", 1640, 940)
    d.banner("Risset's bell: inharmonic partials, each its own decay",
             "11 partials at ratios that are not whole numbers; the high ones die first "
             "(tb_additive, A4: 1.24 s from the strike)")
    x0, y0, w, h = 60, 130, 1000, 160
    frame(d, x0, y0, w, h)
    peak = 1.05 * float(np.max(np.abs(seg)))
    plot(d, x0, y0, w, h, list(seg[::8]), -peak, peak, C_ADD, 1)
    d.text(x0, y0 + h + 2, 600, 22, "the bell's samples: 1.24 s", 13, color="#555555")
    # each partial's level over time, in frames of 1024
    gx, gy, gw, gh = 60, 340, 1000, 440
    frame(d, gx, gy, gw, gh, zero=False)
    frames = range(0, n - 1024, 256)
    top = 46 * AMP1
    for k in range(4, 11):
        hz = f0 * BELL_RATIO[k] / 1024 + BELL_DETUNE[k] / 696
        ys = [level(seg[i:i + 1024], hz) for i in frames]
        plot(d, gx, gy, gw, gh, ys, 0, top, C_PART[k], 2)
        t_end = 65 + (1 << 22) / [87, 97, 134, 158, 268, 249, 348, 435, 580, 870, 1160][k]
        xe = gx + gw * (t_end - 512) / (n - 1024)
        d.line([(xe, gy + gh - 8), (xe, gy + gh)], wire_style(C_PART[k], 3))
    d.text(gx, gy + gh + 4, gw, 22, "each partial's level (partials 4 to 10); ticks: where "
           "its envelope reaches 0, by its decay", 13, color="#555555")
    # the table
    tx = 1100
    d.text(tx, 130, 500, 26, "<b>The partials</b> (Risset 1969; Dodge and Jerse)", 15)
    d.text(tx, 160, 500, 22, "&nbsp;&nbsp;" + (f" {'k':<3} {'ratio':<13} {'Hz':>7}  "
           f"{'gain':>4}   {'gone':>7}").replace(" ", "&nbsp;"), 13,
           extra="fontFamily=Courier New;")
    for k, (r, det, g) in enumerate(BELL):
        hz = f0 * BELL_RATIO[k] / 1024 + BELL_DETUNE[k] / 696
        dec = [87, 97, 134, 158, 268, 249, 348, 435, 580, 870, 1160][k]
        gone = ((1 << 22) / dec + 65) / RATE
        extra = f" +{det} Hz" if det else ""
        d.text(tx, 185 + k * 26, 500, 24,
               f"<span style=\"color:{C_PART[k]}\">■</span>" + (f" {k:<3} {r:<5}{extra:<8} "
               f"{hz:7.1f}   {g:>3}    {gone:5.2f} s").replace(" ", "&nbsp;"), 13,
               extra="fontFamily=Courier New;")
    d.text(1100, 490, 490, 290,
           "Two pairs, 0 and 1, 2 and 3, sit 1 and 1.7 Hz apart: they <b>beat</b>, the "
           "bell's slow shimmer. None is a whole multiple of the lowest, so no pitch quite "
           "settles: a bell, not a note. Each partial has its own envelope, struck at once, "
           "then down to 0 in a straight line; the high ones go first.", 15)
    d.text(60, 820, 1530, 100,
           "The bench checks each partial on the chip: its envelope reaches 0 when its decay "
           "says, within 2 samples. In the sound: each peak at its inharmonic frequency, and "
           "where each of partials 4 to 10 fades out, within 1% (wav_partials.py).", 15)
    d.save(OUT)


if __name__ == "__main__":
    draw_blocks()
    draw_square()
    draw_compare()
    draw_drawbars()
    draw_bell()
