#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 18, as draw.io files (lab18-*.drawio): the chip, a
# voice (part 1) and the fetch ahead (part 2). The waves and numbers come
# from the benches' output (bash 2.sim/run-sim.sh): the
# wave table's samples and checks (tb_wavetable_*.txt, *-partials.txt),
# its budget lines (tb_wavetable_*.log); the recordings from sounds_pkg.sv.
#
#   python3 0.doc/draw-lab18.py [sim_out] [out_dir]
#
# sim_out: default 2.sim/output; out_dir: default 0.doc. Then export each
# to PNG with draw.io (draw.io -x -f png -s 1.25 -b 0 -o x.png x.drawio).

import html
import math
import os
import re
import sys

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


if __name__ == "__main__":
    draw_blocks()
    draw_voice()
    draw_fetch()
