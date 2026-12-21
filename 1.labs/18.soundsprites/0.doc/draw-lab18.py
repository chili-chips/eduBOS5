#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 18, as draw.io files (lab18-*.drawio): the chip, a
# voice (part 1), the fetch ahead (part 2) and the MOD player (part 3, from
# its own make_tune.py and mod_ref.py). The waves and numbers come
# from the benches' output (bash 2.sim/run-sim.sh): the
# wave table's samples and checks (tb_wavetable_*.txt, *-partials.txt),
# its budget lines (tb_wavetable_*.log); the recordings from sounds_pkg.sv.
#
#   python3 0.doc/draw-lab18.py [sim_out] [out_dir]
#
# sim_out: default 2.sim/output; out_dir: default 0.doc. Then export each
# to PNG with draw.io (draw.io -x -f png -s 1.25 -b 0 -o x.png x.drawio).
# More words: only these drawings. mod needs no bench. The last two read
# their own lab's output:
#
#   python3 0.doc/draw-lab18.py LAB_4---Effects/2.sim/output 0.doc effects
#   python3 0.doc/draw-lab18.py LAB_5---TableTricks/2.sim/output 0.doc tricks

import html
import math
import os
import re
import subprocess
import sys
import tempfile

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SIM = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "2.sim", "output")
OUT = sys.argv[2] if len(sys.argv) > 2 else HERE
SOUNDS = os.path.join(HERE, "..", "1.gowin", "src", "sounds_pkg.sv")

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # logic, our blocks
BLU = ("#DAE8FC", "#6C8EBF")  # memories
GRN = ("#D5E8D4", "#82B366")  # outputs, good
LAV = ("#E1D5E7", "#9673A6")  # blocks of earlier labs
GRY = ("#F5F5F5", "#666666")  # spare
ORA = ("#FAD7AC", "#D79B00")  # clocks
RED = ("#F8CECC", "#B85450")  # wrong, aliases
DARK = ("#2B2B2B", "#000000")  # chips that are not ours
C_LINE = "#6C8EBF"
C_STAIR = "#B85450"
C_REC = "#555555"

RATE = 108e6 / (64 * 70)  # 24 107.14 Hz
PERIOD = 55


def box_style(c, fs=16, extra=""):
    return (f"rounded=1;arcSize=10;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=2;shadow=1;fontSize={fs};{FONT}{extra}")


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

    def pin(self, x, y, n, w=40, h=40):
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


def plot(d, x0, y0, w, h, ys, lo, hi, color, width=2, step=False):
    """ys as a line in the box x0, y0, w, h; lo..hi the value range; step: stairs"""
    n = len(ys)
    pts = []
    for i, v in enumerate(ys):
        x, y = x0 + w * i / (n - 1), y0 + h * (hi - v) / (hi - lo)
        if step and pts:
            pts.append((x, pts[-1][1]))
        pts.append((x, y))
    keep, last = [], None
    for p in pts:  # one point a pixel or so, the corners of stairs kept
        px = (round(p[0] * 2), round(p[1]))
        if px != last:
            keep.append(p)
            last = px
    d.line(keep, wire_style(color, width))


#--------------------------------------------------------------------------
# the data
#--------------------------------------------------------------------------
def recordings():
    words = [int(m, 16) for m in re.findall(r"32'h([0-9a-f]{8})", open(SOUNDS).read())]
    s = []
    for w in words:
        for h in (w & 0xFFFF, w >> 16):
            s.append(h - 65536 if h >= 32768 else h)
    return np.array(s, dtype=float)


def bench(name):
    """the samples of a tb_wavetable run, and its checks: name -> (first, n)"""
    s = np.array([int(v) for v in open(os.path.join(SIM, f"{name}.txt")).read().split()],
                 dtype=float)
    checks = {}
    for ln in open(os.path.join(SIM, f"{name}-partials.txt")):
        w = ln.split()
        if len(w) > 3 and w[0] in ("peak", "level"):
            checks[w[1]] = (int(w[2]), int(w[3]))
    return s, checks


def budget(name):
    """the budget lines of a tb_wavetable run"""
    p = os.path.join(SIM, f"{name}.log")
    if not os.path.exists(p):  # a JanusHDL run: the same numbers
        p = os.path.join(SIM, f"{name}.jhdl.log")
    t = open(p).read()
    m = re.search(r"(\d+) clocks a sample at most", t)
    b = re.search(r"memory busy (\d+) clocks, (\d+) words \(([\d.]+) a sample\), ([\d.]+) clocks "
                  r"a word, the longest answer (\d+) clocks", t)
    share = re.search(r"of a sample's 4480 clocks: ([\d.]+)%", t)
    return {"clks": int(m.group(1)), "words": float(b.group(3)), "per_word": float(b.group(4)),
            "longest": int(b.group(5)), "share": float(share.group(1))}


def spectrum_db(seg):
    n = len(seg)
    mag = np.abs(np.fft.rfft(seg * np.blackman(n)))
    mag /= mag.max()
    return np.fft.rfftfreq(n, 1 / RATE), 20 * np.log10(np.maximum(mag, 1e-9))


def draw_spectrum(d, x0, y0, w, h, seg, f0, color, label):
    freqs, db = spectrum_db(seg)
    frame(d, x0, y0, w, h, zero=False)
    lo = -80
    pts, last = [], None
    for f, v in zip(freqs, db):
        p = (x0 + w * f / (RATE / 2), y0 + h * max(v, lo) / lo)
        if round(p[0]) != last:
            pts.append(p)
            last = round(p[0])
    d.line(pts, wire_style(color, 1))
    for v in (-20, -40, -60):
        yv = y0 + h * v / lo
        d.line([(x0, yv), (x0 + w, yv)], wire_style("#DDDDDD", 1, dashed=True))
        d.text(x0 - 44, yv - 10, 40, 20, f"{v}", 11, "right", "#777777")
    d.text(x0, y0 + h + 2, 120, 20, "0 Hz", 11, "left", "#777777")
    d.text(x0 + w - 120, y0 + h + 2, 120, 20, "12 kHz", 11, "right", "#777777")
    d.text(x0, y0 - 28, w, 26, label, 15, color=color)


#--------------------------------------------------------------------------
# 1. The chip
#--------------------------------------------------------------------------
def draw_blocks():
    d = Drawing("lab18-blocks", 1700, 900)
    d.banner("lab_18: wave tables",
             "recordings played at any pitch by 8 voices; from block RAM or the SDRAM, "
             "the same sound bit for bit")
    fx0, fx1, fy0, fy1 = 190, 1330, 110, 780
    d.box(fx0, fy0, fx1 - fx0, fy1 - fy0, "",
          "rounded=0;whiteSpace=wrap;html=1;fillColor=#FEFCEF;strokeColor=#000000;strokeWidth=2;")
    d.text(fx0 + 20, fy1 - 32, 700, 28, "<b>GW2AR-18 FPGA</b>: one clock, 108 MHz, to every "
           "block", 15, color="#555555")
    d.box(20, 130, 120, 60, "<b>27 MHz</b><br>oscillator", box_style(GRN, 15))
    d.pin(150, 140, 4)
    d.box(220, 125, 250, 70, "<b>fpga_pll</b><br>27 MHz × 4 = 108 MHz", box_style(ORA, 15))
    d.line([(140, 160), (150, 160)], wire_style(arrow=True))
    d.line([(190, 160), (220, 160)], wire_style(arrow=True))
    for i, (s, p, what) in enumerate((("S1", 88, "the next scene"),
                                      ("S2", 87, "block RAM or SDRAM"))):
        y = 250 + i * 100
        d.text(20, y - 5, 125, 50, f"<b>{s}</b>: {what}", 15)
        d.pin(150, y, p)
        d.box(220, y - 10, 180, 60, "<b>button_press</b>", box_style(GRN, 14))
        d.line([(190, y + 20), (220, y + 20)], wire_style(arrow=True))
    d.box(220, 450, 250, 190,
          "<b>wave_player</b><br>in the CPU's place<br><br>the tune: a note on the next "
          "voice, <b>play</b>, then <b>stop</b>; a drum on voice 7; 4 scenes",
          box_style(YEL, 14))
    d.line([(400, 270), (440, 270), (440, 450)], wire_style("#D79B00", 2, arrow=True))
    d.line([(470, 545), (520, 545)], wire_style(arrow=True))
    # the wave table
    d.box(520, 130, 560, 520, "", box_style(LAV, 14, "verticalAlign=top;"))
    d.text(535, 135, 540, 30, "<b>synth_wavetable</b>: 8 voices, one after the other", 15)
    d.box(810, 175, 250, 120, "<b>the fetcher</b><br>round robin: a voice with room gets a "
          "word, 2 samples; it follows the loop", box_style(YEL, 13))
    d.box(540, 175, 250, 120, "<b>a FIFO a voice</b><br>16 samples, in the order they play<br>"
          "8 × 16 × 16 bits", box_style(BLU, 13))
    d.line([(810, 235), (790, 235)], wire_style(arrow=True))
    steps = ["<b>s[i], s[i+1]</b>: the FIFO's first two",
             "<b>the line</b>: s[i] + (s[i+1] − s[i]) × frac / 1024",
             "<b>× gain</b>; after the key: the release",
             "<b>+ sum</b>; drop the samples the step went past; clipped"]
    for k, t in enumerate(steps):
        y = 320 + k * 70
        d.box(540, y, 520, 52, t, box_style(YEL, 13))
        if k:
            d.line([(800, y - 18), (800, y)], wire_style(arrow=True))
    d.line([(665, 295), (665, 320)], wire_style(arrow=True))
    d.text(560, 600, 500, 28, "8 clocks a voice: 8 take 64 of a sample's 4480", 13,
           color="#555555")
    # the memories
    d.box(220, 670, 860, 70, "", box_style(GRY, 13))
    d.box(240, 680, 260, 50, "<b>wave_rom</b>: block RAM, 4096 samples", box_style(BLU, 13))
    d.box(520, 680, 260, 50, "<b>wave_mem</b>: the loader, S2's switch", box_style(YEL, 13))
    d.box(800, 680, 260, 50, "<b>sdram_ctrl</b> (lab 12)", box_style(LAV, 13))
    d.line([(1060, 235), (1098, 235), (1098, 655), (700, 655), (700, 680)],
           wire_style("#6C8EBF", 2, arrow=True, extra="startArrow=classic;startFill=1;"))
    d.text(706, 652, 90, 18, "a word", 12, "left", "#6C8EBF")
    d.line([(400, 370), (495, 370), (495, 650), (600, 650), (600, 680)],
           wire_style("#D79B00", 2, arrow=True))
    d.line([(500, 705), (520, 705)], wire_style(arrow=True))
    d.line([(780, 705), (800, 705)], wire_style(arrow=True))
    d.line([(1060, 705), (1350, 705)], wire_style(arrow=True), "")
    d.box(1350, 660, 200, 90, "<b>SDRAM</b> 8 MB<br>in the package", box_style(DARK, 14,
                                                                             "fontColor=#FFFFFF;"))
    # the I2S master
    d.box(1110, 520, 200, 100, "<b>i2s_master</b> (lab 14)<br>FIFO 32 samples<br>24 107 Hz",
          box_style(LAV, 14))
    d.line([(1080, 560), (1110, 560)], wire_style(arrow=True), "sample")
    for k, (name, p) in enumerate((("BCLK", 56), ("LRCK", 55), ("DIN", 54), ("PA_EN", 51))):
        y = 140 + k * 45
        d.pin(1350, y, p)
        d.text(1395, y + 8, 70, 24, name, 13)
    d.line([(1310, 570), (1320, 570), (1320, 160), (1350, 160)], wire_style(arrow=True))
    d.box(1470, 130, 120, 180, "<b>MAX98357A</b><br>3 W class D", box_style(DARK, 15,
                                                                           "fontColor=#FFFFFF;"))
    d.box(1610, 180, 70, 80, "speaker", box_style(GRY, 13))
    d.text(1350, 330, 330, 170, "<b>LED0-1</b>: the scene<br><b>LED2</b>: the SDRAM<br>"
           "<b>LED3</b>: the recordings in the SDRAM<br><b>LED4</b>: a voice sounds<br>"
           "<b>LED5</b>: a click (the FIFO ran empty)", 13)
    d.box(20, 790, 1660, 90,
          "<b>At power-up</b> the loader copies the 4096 samples from block RAM into the "
          "SDRAM, then the tune starts. <b>S2</b> switches the voices' memory between two "
          "requests; the bench checks that every sample stays the same.", box_style(GRN, 16))
    d.save(OUT)


#--------------------------------------------------------------------------
# 2. A voice: the recording, the step, the line, aliasing
#--------------------------------------------------------------------------
def draw_voice():
    rec = recordings()
    s, checks = bench("tb_wavetable_bram8")
    d = Drawing("lab18-voice", 1640, 1260)
    d.banner("A voice: a recording, a step, a line",
             "the string, 3072 samples made by sounds.py; then the chip's own samples "
             "(tb_wavetable)")
    # the recording, with its loop
    x0, y0, w, h = 60, 150, 1520, 180
    frame(d, x0, y0, w, h)
    plot(d, x0, y0, w, h, list(rec[:3072]), -20000, 20000, C_REC, 1)
    xl = x0 + w * 2192 / 3071
    d.box(xl, y0, x0 + w - xl, h, "", "rounded=0;html=1;fillColor=#D5E8D4;opacity=40;"
          "strokeColor=#82B366;")
    d.text(x0, y0 - 30, 900, 26, "<b>the string</b>: the attack, samples 0 to 2191, plays "
           "once; the loop, 2192 to 3071, 16 periods of 55 samples, again and again", 15)
    d.text(xl + 10, y0 + 4, 300, 24, "loop_start → loop_end", 13, color="#2B7A2B")
    # the line between samples: step 0.37, from the chip
    y1 = 420
    a, _ = checks["line_0.37"]
    b, _ = checks["nearest_0.37"]
    k = 54
    frame(d, 60, y1, 740, 260)
    plot(d, 60, y1, 740, 260, list(s[b:b + k]), -14000, 14000, C_STAIR, 2, step=True)
    plot(d, 60, y1, 740, 260, list(s[a:a + k]), -14000, 14000, C_LINE, 2)
    d.text(60, y1 - 34, 740, 30, "<b>step 0.37</b>: the chip's samples, "
           "<font color='#6C8EBF'>a line between two</font>, "
           "<font color='#B85450'>or the nearest: stairs</font>", 15)
    d.text(840, y1, 740, 260,
           "Each sample the voice moves by its step: 1.0 plays the recording as made, "
           "2.0 an octave up, 0.37 almost an octave and a half down. The position has a "
           "whole part, the sample s[i], and a fraction, 0 to 1023. Between s[i] and "
           "s[i+1] the voice draws a straight line:<br><br>"
           "<b>s = s[i] + (s[i+1] − s[i]) × frac / 1024</b><br><br>"
           "One multiply. Without it, the sample stays on s[i] until the step moves on: "
           "stairs, which the ear hears as a buzz on top of the note.", 15)
    # aliasing: the spectra
    y2 = 770
    for col, (name, label, color) in enumerate(
            (("as_recorded", "step 1.0: the string's 20 harmonics, nothing else", C_LINE),
             ("too_high_7.0", "step 7.0: harmonics past 12 kHz fold back", C_STAIR))):
        if name == "as_recorded":
            first = checks["string_h1"][0]
            seg = s[first:first + 8192]
        else:
            first, n = checks[name]
            seg = s[first:first + n]
        draw_spectrum(d, 100 + col * 790, y2, 700, 220, seg, 0, color, f"<b>{label}</b>")
    d.text(60, 1050, 1520, 190,
           "A recording holds only what is below half the sample rate, 12 053 Hz. Played "
           "7 times faster, its 4th harmonic would be at 12.3 kHz, above that line. A sampled "
           "system cannot hold it: it folds back, to 24 107 − 12 272 Hz = 11 835 Hz, a tone "
           "that is not in the note. Those are <b>aliases</b>, the grass between the harmonics "
           "on the right. The cure is to filter the recording before playing it that high, or "
           "to keep a second, duller recording for the top octaves, as samplers do.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 3. The fetch ahead: the SDRAM's time
#--------------------------------------------------------------------------
def draw_fetch():
    b4, b8 = budget("tb_wavetable_sdram4"), budget("tb_wavetable_sdram8")
    br = budget("tb_wavetable_bram8")
    d = Drawing("lab18-fetch", 1640, 900)
    d.banner("Fetch ahead: a FIFO a voice hides the SDRAM's wait",
             "the fetcher keeps each voice's FIFO full; the datapath reads only the FIFO")
    d.box(60, 130, 300, 260, "<b>SDRAM</b><br>a word: 2 samples<br><br>"
          f"{b8['per_word']:.1f} clocks a word, at most {b8['longest']} (refresh, a "
          "row to open)", box_style(DARK, 15, "fontColor=#FFFFFF;"))
    d.box(440, 150, 260, 220, "<b>the fetcher</b><br><br>round robin over the voices: "
          "the next with room for a word asks for one; after the loop's end, its start",
          box_style(YEL, 14))
    d.line([(360, 260), (440, 260)], wire_style(arrow=True), "word")
    d.line([(440, 200), (360, 200)], wire_style(arrow=True), "address")
    for v in range(8):
        y = 130 + v * 33
        fill = min(16, 6 + (v * 5) % 11)
        d.text(780, y, 70, 30, f"voice {v}", 12)
        for k in range(16):
            c = BLU if k < fill else GRY
            d.box(850 + k * 22, y + 4, 20, 24, "", "rounded=0;html=1;"
                  f"fillColor={c[0]};strokeColor={c[1]};")
    d.line([(700, 260), (780, 260)], wire_style(arrow=True))
    d.text(850, 400, 360, 26, "16 samples a voice: 8 × 16 × 16 bits", 13, color="#555555")
    d.box(1290, 150, 300, 220, "<b>the datapath</b><br><br>each sample, voice after "
          "voice: the first two samples of its FIFO, the line, the gain; then drop the "
          "samples the step went past", box_style(YEL, 14))
    d.line([(1210, 260), (1290, 260)], wire_style(arrow=True))
    # the budget bar: a sample's 4480 clocks
    y = 520
    d.text(60, y - 50, 1520, 30, "<b>A sample's 4480 clocks</b>, 8 voices at the top step "
           "(7.999: 4 words a voice, a sample), as the bench measured them", 16)
    x0, w = 60, 1520
    d.box(x0, y, w, 50, "", "rounded=0;html=1;fillColor=#F5F5F5;strokeColor=#666666;")
    used = w * b8["share"] / 100
    d.box(x0, y, max(used, 4), 50, "", "rounded=0;html=1;fillColor=#6C8EBF;strokeColor=none;")
    dp = w * 64 / 4480
    d.box(x0, y + 60, max(dp, 4), 30, "", "rounded=0;html=1;fillColor=#D6B656;strokeColor=none;")
    d.text(x0 + used + 10, y + 10, 900, 30, f"the SDRAM busy: {b8['share']:.1f}% "
           f"({b8['words']:.0f} words a sample)", 15, color="#6C8EBF")
    d.text(x0 + dp + 10, y + 60, 900, 30, "the datapath: 64 clocks, 1.4%", 15,
           color="#B8860B")
    rows = [("block RAM, 8 voices", br), ("SDRAM, 4 voices", b4), ("SDRAM, 8 voices", b8)]
    t = ("<table border='1' cellpadding='6' style='border-collapse:collapse'><tr>"
         "<th>memory, voices</th><th>clocks a word</th><th>longest answer</th>"
         "<th>memory busy</th><th>a sample, at most</th></tr>")
    for name, r in rows:
        t += (f"<tr><td>{name}</td><td>{r['per_word']:.1f}</td><td>{r['longest']}</td>"
              f"<td>{r['share']:.1f}%</td><td>{r['clks']} clocks</td></tr>")
    t += "</table>"
    d.text(60, 640, 900, 200, t, 14)
    voices = int(4480 / (b8["per_word"] * 4 + 8))
    d.text(1000, 640, 580, 200,
           f"The budget: a voice at the top step needs 4 words a sample, "
           f"{b8['per_word'] * 4:.0f} clocks of the SDRAM, and 8 of the datapath. "
           f"4480 clocks hold about <b>{voices} voices</b>. We play 8: the SDRAM has room "
           "for the CPU and the video beside them.", 15)
    d.save(OUT)



#--------------------------------------------------------------------------
# 4. The MOD player: the way of a song, and a song itself
#--------------------------------------------------------------------------
def draw_mod():
    lab = os.path.join(HERE, "..", "LAB_3---ModPlayer")
    sys.path.insert(0, os.path.join(lab, "2.sim"))
    sys.dont_write_bytecode = True
    import make_mod
    import mod_ref
    with tempfile.TemporaryDirectory() as t:
        mod = os.path.join(t, "TUNE.MOD")
        subprocess.run([sys.executable, "-B", os.path.join(lab, "make_tune.py"), "-o", mod,
                        os.path.join(HERE, "../../../4.sw/music/banjaluka.mid")], check=True)
        with open(mod, "rb") as f:
            song = mod_ref.Song(f.read())
    orders = mod_ref.play(song, 24107)

    d = Drawing("lab18-mod", 1700, 1010)
    d.banner("lab 18, part 3: a MOD player",
             "the song says when; the CPU gives orders 40 times a second; the hardware plays "
             "the recordings")
    # the way of a song
    d.box(20, 130, 170, 110, "<b>microSD card</b><br>BANJALUK.MOD<br>8 KB", box_style(DARK, 15,
                                                                      "fontColor=#FFFFFF;"))
    d.box(270, 115, 420, 140, "", box_style(BLU, 15))
    d.text(285, 118, 390, 26, "<b>SDRAM</b>, 8 MB", 15)
    d.box(290, 150, 180, 90, "<b>the file</b>, as it is<br>notes and 8-bit recordings",
          box_style(GRY, 14))
    d.box(490, 150, 180, 90, "<b>the recordings</b><br>once more, in 16 bits", box_style(GRY, 14))
    d.line([(470, 195), (490, 195)], wire_style(arrow=True))
    d.box(800, 115, 330, 140, "<b>synth_wavetable</b>: 8 voices<br>a step, a loop, a level each<br>"
          "MOD uses 4; one sample every 4480 clocks", box_style(YEL, 15))
    d.line([(690, 185), (800, 185)], wire_style("#6C8EBF", 3, arrow=True), "samples")
    d.box(1220, 130, 190, 110, "<b>i2s_master</b><br>24 107 Hz", box_style(LAV, 15))
    d.line([(1130, 185), (1220, 185)], wire_style(arrow=True), "sum")
    d.box(1500, 130, 180, 110, "<b>MAX98357A</b><br>and the speaker", box_style(DARK, 15,
                                                                      "fontColor=#FFFFFF;"))
    d.line([(1410, 185), (1500, 185)], wire_style(arrow=True))
    d.line([(190, 185), (270, 185)], wire_style(arrow=True))
    d.box(270, 310, 860, 90, "<b>the CPU: mod_player.c</b><br>loads the song once. Then, each tick: "
          "a new row, or a slide, a tremble, a fade; the orders for what changed",
          box_style(GRN, 16))
    d.line([(380, 310), (380, 240)], wire_style("#82B366", 2, arrow=True), "reads the notes")
    d.line([(900, 310), (900, 255)], wire_style("#D79B00", 3, arrow=True), "")
    d.text(735, 270, 160, 26, "play, change, stop", 14, "right", "#B8860B")
    d.line([(1050, 255), (1050, 310)], wire_style("#666666", 2, arrow=True, dashed=True), "")
    d.text(1058, 270, 200, 26, "ticks: the time in samples", 14, color="#666666")

    # the song's table: the first rows
    colors = [YEL, BLU, ORA, GRN]
    names = ["1: the tune", "2: the bass", "3: the drum", "4: the echo"]
    x0, y0, cw, rh, rows = 80, 480, 150, 28, 16
    d.text(20, 415, 700, 30, "<b>The song is a table.</b> A row is a sixteenth: 150 ms", 17)
    for c in range(4):
        d.box(x0 + c * cw, y0 - 32, cw - 6, 28, f"<b>{names[c]}</b>",
              f"rounded=0;whiteSpace=wrap;html=1;fillColor={colors[c][1]};strokeColor=none;"
              f"fontColor=#FFFFFF;fontSize=14;{FONT}")
    for r in range(rows):
        beat = r % 4 == 0
        d.text(20, y0 + r * rh, 50, rh - 2, f"<b>{r:02d}</b>" if beat else f"{r:02d}", 14, "right")
        for c, (smp, per, fx, arg) in enumerate(song.cells(0, r)):
            note = "· · ·"
            if per:
                i = make_mod.PERIODS.index(per)
                note = f"<b>{make_mod.NOTES[i % 12]}{i // 12 + 1}</b> {smp:02d}"
            if fx or arg:
                note += f" <font color='#B85450'>{fx:X}{arg:02X}</font>"
            fill = colors[c][0] if per else "#FFFFFF" if not beat else "#F2F2F2"
            d.box(x0 + c * cw, y0 + r * rh, cw - 6, rh - 3, note,
                  f"rounded=0;whiteSpace=wrap;html=1;fillColor={fill};strokeColor=#DDDDDD;"
                  "fontFamily=Courier New;fontSize=14;")
    d.text(20, y0 + rows * rh + 4, 680, 44, "note, recording, <font color='#B85450'>effect</font>: "
           "F64 = 100 beats a minute, C.. = loudness, 452 = vibrato", 14, color="#555555")

    # the same song as the voices play it
    px, py, pw, ph = 760, 480, 900, 448
    d.text(px, 415, 900, 30, "<b>What the voices play:</b> all 22.8 s, pitch up, time to the right "
           "(the drum at the bottom)", 17)
    d.box(px, py, pw, ph, "", "rounded=0;whiteSpace=wrap;html=1;fillColor=#FFFFFF;"
          "strokeColor=#999999;strokeWidth=1;")
    end = orders[-1][0]
    strings = [o[3] for o in orders if o[1] == 0 and o[2] != 2]
    lo, hi = math.log2(min(strings)) - 0.15, math.log2(max(strings)) + 0.1

    def ypos(step):
        return py + ph - 50 - (math.log2(step) - lo) / (hi - lo) * (ph - 70)

    d.line([(px, py + ph - 38), (px + pw, py + ph - 38)], wire_style("#CCCCCC", 1))
    for v in (3, 1, 0, 2):
        ev = [o for o in orders if o[2] == v]
        k = 0
        while k < len(ev):
            if ev[k][1] != 0:
                k += 1
                continue
            stop = k + 1
            while stop < len(ev) and ev[stop][1] == 2 and ev[stop][4] > 0:
                stop += 1
            a, b = ev[k][0], ev[min(stop, len(ev) - 1)][0]
            xa, xb = px + pw * a / end, px + pw * b / end
            if v == 2:
                loud = ev[k][4] > 40
                d.box(xa, py + ph - (32 if loud else 22), 5, 26 if loud else 16, "",
                      f"rounded=0;html=1;fillColor={colors[2][1]};strokeColor=none;")
            else:
                h = {0: 13, 1: 13, 3: 6}[v]
                d.box(xa, ypos(ev[k][3]) - h / 2, max(3, xb - xa - 2), h, "",
                      f"rounded=1;arcSize=30;html=1;fillColor={colors[v][1]};strokeColor=none;")
            k = stop
    d.text(px, py + ph + 4, 900, 44, "The echo is the tune again, on a voice of its own, "
           "3 rows late and softer: only more rows in the table", 14, color="#555555")
    d.save(OUT)


#--------------------------------------------------------------------------
# 5. The effects: a click through each, from tb_effects' samples
#--------------------------------------------------------------------------
def draw_effects():
    x, echo, chorus, reverb = np.loadtxt(os.path.join(SIM, "effects.txt"), max_rows=44000).T
    d = Drawing("lab18-effects", 1700, 1060)
    d.banner("lab 18, part 4: effects from memory",
             "every effect is the sound's own past, read back from a delay line")
    d.text(20, 105, 420, 30, "<b>The delay line is a circle</b>", 17)
    cx, cy, rad = 200, 320, 130
    for k in range(24):
        a = 2 * math.pi * k / 24 - math.pi / 2
        px, py = cx + rad * math.cos(a), cy + rad * math.sin(a)
        c = GRN if k == 0 else ORA if k == 17 else BLU
        d.box(px - 15, py - 15, 30, 30, "", box_style(c, 12))
    d.text(cx - 75, cy - 40, 150, 80, "the samples<br>stay; the start<br>moves back,<br>"
           "one a sample", 14, "center")
    d.text(cx - 60, cy - rad - 62, 120, 40, "<b>newest</b><br>tap 0", 14, "center", "#5A8F3D")
    a = 2 * math.pi * 17 / 24 - math.pi / 2
    d.text(cx + rad * math.cos(a) + 20, cy + rad * math.sin(a) - 14, 70, 26, "<b>tap d</b>", 14,
           "left", "#B8860B")
    d.text(20, 500, 380, 90, "<b>tap d</b> is the sample d ago. Nothing is ever copied: "
           "one write and a few reads a sample.", 14)
    rows = (("echo", "8192", "300 ms", "8"), ("chorus", "1024", "24 ms", "1"),
            ("reverb", "4096", "six delays, 158 ms", "4"))
    t = ("<table border='1' cellpadding='6' style='border-collapse:collapse'><tr><th>effect</th>"
         "<th>samples</th><th>used</th><th>block RAMs</th></tr>")
    for row in rows:
        t += "<tr>" + "".join(f"<td>{c}</td>" for c in row) + "</tr>"
    d.text(20, 620, 390, 200, t + "</table>", 14)
    d.text(20, 840, 380, 120, "The chip has 46 block RAMs of 2 KB. For seconds of echo, the same "
           "circle fits in the SDRAM: 8 MB is 174 s.", 14)

    def chain(y, name, color, formula, blocks, note):
        d.box(430, y, 1250, 290, "", box_style(GRY, 13))
        d.text(450, y + 8, 560, 30, f"<b>{name}</b> &nbsp; {formula}", 17)
        w = 480 / len(blocks)
        for k, (t, c) in enumerate(blocks):
            d.box(450 + k * w, y + 60, w - 26, 100, t, box_style(c, 14))
            if k:
                d.line([(450 + k * w - 26, y + 110), (450 + k * w, y + 110)],
                       wire_style(arrow=True))
        d.text(450, y + 175, 480, 100, note, 14, color="#444444")
        return 970, y + 45

    def stems(x0, y0, sig, span, step, color, lo, hi, marks):
        w, h = 680, 200
        d.box(x0, y0, w, h, "", "rounded=0;html=1;fillColor=#FFFFFF;strokeColor=#999999;")
        yz = y0 + h * hi / (hi - lo)
        d.line([(x0, yz), (x0 + w, yz)], wire_style("#BBBBBB", 1))
        for k in range(0, span, step):
            part = sig[k:k + step]
            v = part[np.argmax(abs(part))]
            if v:
                xx = x0 + 6 + (w - 12) * k / span
                v = max(lo, min(hi, v))
                d.line([(xx, yz), (xx, yz - v / (hi - lo) * h)], wire_style(color, 2))
        for ms in marks:
            xx = x0 + 6 + (w - 12) * ms * RATE / 1000 / span
            d.text(xx - 40, y0 + h + 2, 80, 22, f"{ms} ms", 13, "center", "#555555")

    a = chain(110, "Echo", GRN, "y = x + y[−300 ms] / 2",
              [("<b>+</b>", YEL), ("<b>delay line</b><br>7232 samples", BLU),
               ("<b>÷ 2</b><br>and back to the +", YEL)],
              "The output goes back in, so each echo has its own echo. A half is a shift: "
              "no multiplier. It rounds towards 0, or a −1 would echo for ever.")
    stems(*a, echo, 40000, 60, "#5A8F3D", -4000, 33000, (0, 300, 600, 900, 1200, 1500))
    a = chain(420, "Chorus", ORA, "y = (x + x[−d]) / 2, &nbsp; d swings from 16 to 24 ms",
              [("<b>delay line</b><br>1024 samples", BLU),
               ("<b>a line</b><br>between two samples", YEL), ("<b>+ x</b><br>half and half", YEL)],
              "The delay moves, so the copy is a little sharp, then a little flat: 14 cents at "
              "most, over 2 s. Two players, not one. Right: the delay.")
    n = np.arange(0, int(4 * RATE), 200)
    ph = (n * 89081 / 2**32) % 1
    ms = (384 + 192 * np.where(ph < .5, 2 * ph, 2 - 2 * ph)) / RATE * 1000
    d.box(a[0], a[1], 680, 200, "", "rounded=0;html=1;fillColor=#FFFFFF;strokeColor=#999999;")
    pts = [(a[0] + 680 * k / len(n), a[1] + 180 - (m - 14) / 12 * 170) for k, m in enumerate(ms)]
    d.line(pts, wire_style("#D79B00", 4))
    for m in (16, 24):
        yy = a[1] + 180 - (m - 14) / 12 * 170
        d.line([(a[0], yy), (a[0] + 680, yy)], wire_style("#CCCCCC", 1, dashed=True))
        d.text(a[0] + 6, yy + (2 if m == 16 else -24), 80, 22, f"{m} ms", 13, color="#555555")
    for k in range(5):
        d.text(a[0] + 170 * k - (0 if k == 0 else 60 if k == 4 else 30), a[1] + 202, 60, 22, f"{k} s",
               13, "left" if k == 0 else "right" if k == 4 else "center", "#555555")
    a = chain(730, "Reverb", LAV, "a room: six delays (Schroeder, 1962)",
              [("<b>4 combs</b>, side by side<br>30, 37, 41, 44 ms<br>each fed back", BLU),
               ("<b>2 all-passes</b><br>in a row<br>5.0 and 1.7 ms", BLU),
               ("<b>+ x / 2</b>", YEL)],
              "The combs repeat the sound at four different times; the all-passes multiply the "
              "echoes. All six share one memory of 4096 samples and one multiplier. "
              "The tail falls 60 dB in 1 s.")
    stems(*a, reverb, 14000, 22, "#9673A6", -1600, 2600, (0, 100, 200, 300, 400, 500))
    d.save(OUT)


#--------------------------------------------------------------------------
# 6. The table tricks: four spectra, from tb_tricks' samples
#--------------------------------------------------------------------------
def draw_tricks():
    v = np.loadtxt(os.path.join(SIM, "tricks.txt"), dtype=np.int64).T
    d = Drawing("lab18-tricks", 1700, 1010)
    d.banner("lab 18, part 5: tricks for tables",
             "one tone, 1502 Hz, from four sines. The tall line is the tone; all the rest is error")
    cards = (("The table", "256 entries, 15 bits (13 as sin − x)", "101", 1, RED,
              "the error repeats with the tone: extra tones"),
             ("Phase dither", "the same table, noise on the phase", "300", 3, ORA,
              "the same error, now random: a hiss, no tones"),
             ("Coarse and fine", "two tables of 256: as one of 4096", "8", 4, BLU,
              "16 times the steps for 1.5 times the memory"),
             ("A Taylor step", "the table and one multiply", "1", 5, GRN,
              "the slope of a sine is its cosine: in the same table"))
    for k, (name, how, emax, col, c, why) in enumerate(cards):
        x0, y0 = 20 + 835 * (k % 2), 110 + 445 * (k // 2)
        s = v[col].astype(float)
        p = abs(np.fft.rfft(s)) ** 2
        kk = int(p.argmax())
        p[0] = 0
        db = 10 * np.log10(p / p[kk] + 1e-16)
        q = p.copy()
        q[kk] = 0
        sfdr, sinad = -db[np.arange(len(db)) != kk].max(), 10 * math.log10(p[kk] / q.sum())
        d.box(x0, y0, 825, 430, "", box_style(GRY, 13))
        d.text(x0 + 20, y0 + 8, 560, 28, f"<b>{name}</b>: {how}", 17)
        d.text(x0 + 20, y0 + 36, 560, 24, why, 14, color="#555555")
        d.box(x0 + 600, y0 + 12, 205, 52, f"largest extra tone<br><b>−{sfdr:.1f} dB</b>",
              box_style(c, 15))
        px, py, pw, ph = x0 + 70, y0 + 80, 735, 290
        d.box(px, py, pw, ph, "", "rounded=0;html=1;fillColor=#FFFFFF;strokeColor=#999999;")
        for g in range(0, 161, 40):
            yy = py + ph * g / 160
            d.line([(px, yy), (px + pw, yy)], wire_style("#DDDDDD", 1))
            d.text(px - 62, yy - 11, 56, 22, f"−{g} dB" if g else "0", 13, "right", "#555555")
        # the highest line of each of 368 slices
        n = 368
        edge = np.linspace(1, len(db), n + 1).astype(int)
        for i in range(n):
            t = db[edge[i]:edge[i + 1]].max()
            if t > -160:
                xx = px + pw * (i + 0.5) / n
                tone = edge[i] <= kk < edge[i + 1]
                d.line([(xx, py + ph), (xx, py + ph * -t / 160)],
                       wire_style("#000000" if tone else c[1], 3 if tone else 1.5))
        for hz in (0, 3000, 6000, 9000, 12000):
            d.text(px + pw * hz / (RATE / 2) - 40, py + ph + 4, 80, 22, f"{hz // 1000} kHz", 13, "center",
                   "#555555")
        d.text(x0 + 70, y0 + 398, 735, 26, f"all the error together: {sinad:.1f} dB below the tone; "
               f"one sample at most {emax} off, of 32 767", 14)
    d.save(OUT)


DRAWINGS = {"blocks": draw_blocks, "voice": draw_voice, "fetch": draw_fetch, "mod": draw_mod,
            "effects": draw_effects, "tricks": draw_tricks}

if __name__ == "__main__":
    for name in sys.argv[3:] or ("blocks", "voice", "fetch", "mod"):
        DRAWINGS[name]()
