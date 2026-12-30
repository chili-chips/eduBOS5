#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 22's bonus labs, as draw.io files. Each takes its
# data from the bonus lab's own Python (the templates, the curves, the
# spectra) and its clocks from the benches (the numbers below).
#
#   python3 0.doc/draw-bonus.py <name> ...   correlator, spectrogram, counters
#
# Written into 0.doc as lab22-bonus-<name>.drawio. Then export each to PNG
# with draw.io (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import html
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
LAB = os.path.join(HERE, "..")
sys.dont_write_bytecode = True

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # the CPU, software
BLU = ("#DAE8FC", "#6C8EBF")  # the network
GRN = ("#D5E8D4", "#82B366")  # good, the answer
ORA = ("#FFE6CC", "#D79B00")  # the correlator
LAV = ("#E1D5E7", "#9673A6")  # the MAC array
RED = ("#F8CECC", "#B85450")  # wrong, overflow
GRY = ("#F5F5F5", "#999999")  # spare, empty
WHT = ("#FFFFFF", "#999999")
INK = "#333333"


class Fig:
    def __init__(self, name, w, h, title, sub):
        self.name, self.w, self.h, self.cells, self.n = name, w, h, [], 2
        t = (f'<b style="font-size:32px">{html.escape(title)}</b><br>'
             f'<span style="font-size:20px">{html.escape(sub)}</span>')
        self.box(20, 20, w - 40, h - 40, t, ("#FFFEF2", "#000000"), fs=19, raw=True,
                 extra="verticalAlign=top;align=left;spacingLeft=18;spacingTop=10;rounded=0;")

    def _id(self):
        self.n += 1
        return f"c{self.n}"

    def box(self, x, y, w, h, text, c=WHT, fs=15, raw=False, extra="", width=2):
        v = text if raw else html.escape(text).replace("\n", "<br>")
        s = (f"rounded=1;arcSize=12;whiteSpace=wrap;html=1;strokeWidth={width};fontSize={fs};"
             f"{FONT}fillColor={c[0]};strokeColor={c[1]};align=center;spacingLeft=4;"
             f"spacingRight=4;{extra}")
        self._vertex(v, s, x, y, w, h)

    def rect(self, x, y, w, h, fill, stroke="none"):
        s = f"rounded=0;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
        self._vertex("", s, x, y, w, h)

    def text(self, x, y, w, h, text, fs=15, align="left", color="#000000", raw=False,
             extra=""):
        v = text if raw else html.escape(text).replace("\n", "<br>")
        s = (f"text;html=1;whiteSpace=wrap;strokeColor=none;fillColor=none;{FONT}"
             f"fontSize={fs};align={align};verticalAlign=middle;fontColor={color};{extra}")
        self._vertex(v, s, x, y, w, h)

    def head(self, x, y, w, text):  # a panel's heading: "<b>1. ...</b>: ..."
        self.text(x, y, w, 30, text, fs=20, raw=True)

    def line(self, pts, color=INK, width=2, arrow=False, dashed=False):
        s = (f"html=1;endArrow={'block' if arrow else 'none'};endFill=1;strokeColor={color};"
             f"strokeWidth={width};rounded=0;{'dashed=1;' if dashed else ''}")
        mid = "".join(f'<mxPoint x="{x:.1f}" y="{y:.1f}" />' for x, y in pts[1:-1])
        geo = (f'<mxGeometry relative="1" as="geometry">'
               f'<mxPoint x="{pts[0][0]:.1f}" y="{pts[0][1]:.1f}" as="sourcePoint" />'
               f'<mxPoint x="{pts[-1][0]:.1f}" y="{pts[-1][1]:.1f}" as="targetPoint" />'
               f'{"<Array as=" + chr(34) + "points" + chr(34) + ">" + mid + "</Array>" if mid else ""}'
               f"</mxGeometry>")
        self.cells.append(f'<mxCell id="{self._id()}" style="{s}" edge="1" parent="1">{geo}</mxCell>')

    def arrow(self, x0, y0, x1, y1, color=INK, width=2):
        self.line([(x0, y0), (x1, y1)], color, width, arrow=True)

    def bars(self, x, y, w, h, vals, top, c, base=0.0):
        """A bar for each value, from base up, top at the chart's top"""
        bw = w / len(vals)
        for i, v in enumerate(vals):
            bh = h * max(0.0, v - base) / (top - base)
            if bh > 0.5:
                self.rect(x + i * bw + 1, y + h - bh, bw - 2, bh, c[0], c[1])
        self.line([(x, y + h), (x + w, y + h)], "#999999", 1)

    def _vertex(self, v, s, x, y, w, h):
        self.cells.append(
            f'<mxCell id="{self._id()}" value="{html.escape(v, quote=True)}" style="{s}" '
            f'vertex="1" parent="1"><mxGeometry x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" '
            f'height="{h:.1f}" as="geometry" /></mxCell>')

    def save(self):
        path = os.path.join(HERE, f"{self.name}.drawio")
        body = "".join(self.cells)
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(f'<mxfile host="drawio" type="device"><diagram name="{self.name}" '
                    f'id="{self.name}"><mxGraphModel dx="{self.w}" dy="{self.h}" grid="1" '
                    f'gridSize="10" guides="1" tooltips="1" connect="1" arrows="1" fold="1" '
                    f'page="1" pageScale="1" pageWidth="{self.w}" pageHeight="{self.h}" '
                    f'background="#ffffff" math="0" shadow="0"><root><mxCell id="0" />'
                    f'<mxCell id="1" parent="0" />{body}</root></mxGraphModel></diagram>'
                    f"</mxfile>\n")
        print(path)


def chart(f, x, y, w, h, xs, series, ylo, yhi, yticks, xlabels, ylabel):
    """Lines on a plain grid: series = [(values, colour, label), ...]"""
    for t in yticks:
        yy = y + h - h * (t - ylo) / (yhi - ylo)
        f.line([(x, yy), (x + w, yy)], "#DDDDDD", 1)
        f.text(x - 58, yy - 10, 52, 20, f"{t:g}{ylabel}", fs=13, align="right")
    f.line([(x, y + h), (x + w, y + h)], "#666666", 1)
    f.line([(x, y), (x, y + h)], "#666666", 1)
    for i, lab in enumerate(xlabels):
        xx = x + w * i / (len(xs) - 1)
        f.text(xx - 30, y + h + 4, 60, 20, lab, fs=13, align="center")
    for j, (vals, color, label) in enumerate(series):
        pts = [(x + w * i / (len(xs) - 1), y + h - h * (v - ylo) / (yhi - ylo))
               for i, v in enumerate(vals)]
        f.line(pts, color, 3)
        for px, py in pts:
            f.box(px - 5, py - 5, 10, 10, "", (color, color), width=1, extra="rounded=0;")
        f.line([(x + 14, y + 14 + 26 * j), (x + 44, y + 14 + 26 * j)], color, 3)  # the legend
        f.text(x + 52, y + 3 + 26 * j, 300,
               22, label, fs=14, align="left", color=color, extra="fontStyle=1;")


#--------------------------------------
# Bonus 1: the correlator
#--------------------------------------
def correlator():
    sys.path.insert(0, os.path.join(LAB, "BONUS_1---Correlator"))
    import correlator as c

    q, label, test, _ = c.notes()
    t = c.templates(q[~test], label[~test])
    mean = np.array([q[~test][label[~test] == k].mean(0) for k in range(len(c.INSTR))])
    f = Fig("lab22-bonus-correlator", 1600, 760, "Which instrument? A correlator first",
            "one template a instrument, or a trained network: the same notes, the same MAC")

    # 1. the templates
    f.head(50, 115, 520, "<b>1. Five fingerprints</b>: each one's mean harmonics")
    for k, name in enumerate(c.INSTR):
        y = 160 + k * 102
        f.text(50, y, 110, 70, name, fs=16, extra="fontStyle=1;")
        f.bars(160, y, 400, 70, mean[k], 127, ORA)
    f.text(160, 668, 400, 22, "harmonic 1 to 32: 0 dB to -48 dB under the strongest", fs=13,
           align="center", color="#666666")

    # 2. the correlator as a layer
    f.head(610, 115, 470, "<b>2. The correlator is one layer</b>")
    vt = np.nonzero(test & (label == 3))[0]  # a violin note from the test, named right
    k0 = int(vt[np.argmax(c.correlate(t, q[vt])[1] == 3)])
    f.text(610, 160, 240, 22, "a violin note never seen: q", fs=15)
    f.bars(610, 185, 200, 60, q[k0], 127, GRY)
    scores = q[k0] @ t.T
    f.arrow(815, 215, 870, 215)
    f.box(870, 175, 200, 80, "× each template,\nadd up: 5 dot products\non the MAC, 1 layer", LAV,
          fs=14)
    f.line([(970, 255), (970, 268), (880, 268)], INK, 2, arrow=True)
    base = int((scores.min() - (scores.max() - scores.min())) // 1000 * 1000)
    f.text(720, 448, 340, 18, f"bars from {base:,} up", fs=12, color="#666666")
    for k, name in enumerate(c.INSTR):
        y = 280 + k * 34
        best = k == int(scores.argmax())
        f.text(610, y, 100, 28, name, fs=14, align="right")
        w = 300 * (scores[k] - base) / (scores.max() - base)
        f.rect(720, y + 4, max(w, 2), 20, (GRN if best else ORA)[0], (GRN if best else ORA)[1])
        f.text(725 + max(w, 2), y, 130, 28, f"{scores[k]:,}" + ("  wins" if best else ""), fs=13,
               extra="fontStyle=1;" if best else "")
    f.box(610, 480, 470, 185,
          "<b>Why it works with no division:</b><br>each template has its mean taken off, so "
          "the note's mean drops out;<br>all have the same length, so none wins by size;<br>"
          "the note's own length scales every score alike.<br>So q · t ranks just as the "
          "<b>normalised cross-correlation</b>: no square root, one layer of 5 rows.",
          ("#FFFFFF", "#D79B00"), fs=15, raw=True, extra="align=left;spacingLeft=12;")

    # 3. what each needs to learn
    xs = CURVE_EXAMPLES
    f.head(1120, 115, 450, "<b>3. How many examples?</b> test notes right")
    chart(f, 1180, 165, 370, 300, xs, [(CURVE_CORR, ORA[1], "correlator: mean templates"),
                                        (CURVE_NET, BLU[1], "network: trained")],
          20, 70, (20, 30, 40, 50, 60, 70), xs, " %")
    f.text(1180, 490, 370, 22, "training notes a instrument (each counts the same)", fs=13,
           align="center", color="#666666")
    f.box(1120, 525, 450, 140, RESULT_TEXT, ("#FFFFFF", "#6C8EBF"), fs=14, raw=True,
          extra="align=left;spacingLeft=12;")
    f.save()


# from correlator.py curve and the bench (BONUS_1---Correlator/2.sim/run-sim.sh)
CURVE_EXAMPLES = ["1", "2", "4", "8", "16", "32", "all"]
CURVE_CORR = [26.7, 32.2, 36.4, 39.2, 39.5, 43.5, 45.5]
CURVE_NET = [27.9, 32.7, 36.9, 38.9, 39.8, 46.8, 57.8]
RESULT_TEXT = ("<b>On the 769 test notes</b> (chance: 20 %):<br>correlator <b>45.5 %</b>, 160 bytes, "
               "no training<br>network <b>59.0 %</b>, 760 bytes, 400 passes of training<br>"
               "<b>Clocks a note</b>, CPU / MAC: correlator 5,763 / 562;<br>network 23,285 / 683")


#--------------------------------------
# Bonus 2: the spectrogram
#--------------------------------------
def shade(v):
    """0..1 to white..dark blue"""
    a, b = np.array([255, 255, 255]), np.array([31, 78, 121])
    r, g, bl = (a + (b - a) * min(max(v, 0.0), 1.0)).round().astype(int)
    return f"#{r:02X}{g:02X}{bl:02X}"


def spectrogram():
    sys.path.insert(0, os.path.join(LAB, "BONUS_2---Spectrogram"))
    import spectrogram as sp

    f = Fig("lab22-bonus-spectrogram", 1600, 800, "A spectrogram on the MAC",
            "a window, a spectrum, a level: features from raw samples, made on the chip")

    # 1. leakage
    leak = sp.leak()
    f.head(50, 115, 520, "<b>1. Why a window</b>: a tone between two bins")
    for j, (name, c, note) in enumerate((
            ("none", RED, "no window: the frame's edges cut the tone, so it leaks into every bin"),
            ("Hann", GRN, "Hann: the edges fade to 0; 4 bins away 43 dB down, further 49 and more"))):
        y = 160 + j * 230
        f.text(50, y, 500, 22, note, fs=15)
        f.bars(90, y + 30, 460, 140, np.maximum(leak[name] + 70, 0), 70, c)
        for t in (0, -35, -70):
            f.text(40, y + 30 + 140 * (-t) / 70 - 9, 46, 18, f"{t} dB", fs=12, align="right")
        f.text(90, y + 172, 460, 18, "bins 0 to 31, 375 Hz each; the tone at bin 8.5", fs=12,
               align="center", color="#666666")
    f.box(50, 625, 510, 120,
          "<b>Leakage</b>: a frame is a slice; its hard edges add every frequency. The window "
          "trades a wider peak for far less leak. On the MAC it costs nothing: it is folded "
          "into the DFT's weights.", ("#FFFFFF", "#82B366"), fs=15, raw=True,
          extra="align=left;spacingLeft=12;")

    # 2. two ways to the spectrum
    f.head(600, 115, 480, "<b>2. Two ways to the spectrum</b>")
    f.box(600, 160, 470, 150,
          "<b>The MAC: a DFT as one layer</b><br>64 rows: cos and -sin of 32 bins, times the "
          "window, int8<br>a push a sample into step 6's ring;<br>every 32 pushes, the 64 rows "
          f"run<br><b>{SPEC_CLOCKS[0]:,} clocks a frame</b>, the CPU's part included", LAV, fs=15,
          raw=True)
    f.box(600, 330, 470, 230,
          "<b>The CPU: a radix-2 FFT</b>, 6 stages of 32 butterflies<br>its own ring, read in "
          "<b>bit-reversed</b> order, the window on the way in", YEL, fs=15, raw=True,
          extra="verticalAlign=top;spacingTop=10;")
    f.text(600, 518, 470, 30, f"<b>{SPEC_CLOCKS[1]:,} clocks a frame</b>; a DFT in C: "
           f"{SPEC_CLOCKS[2]:,}", fs=15, align="center", raw=True)
    for i in range(8):  # the bit reversal of 8 points: the read order
        x = 640 + i * 46
        f.box(x, 400, 40, 30, str(i), WHT, fs=14, extra="rounded=0;")
        f.box(x, 460, 40, 30, str(sp.bitrev(i, 3)), ORA, fs=14, extra="rounded=0;")
        f.arrow(x + 20, 430, x + 20, 460)
    f.text(1010, 400, 60, 30, "read i", fs=13)
    f.text(1010, 460, 60, 30, "sample", fs=13)
    f.box(600, 580, 470, 165,
          "<b>Then the level</b>, the same both ways:<br>re² + im², its log2 in 1/8 steps: "
          "the place of its leading one, and the 3 bits after it. No logarithm, no square "
          "root.<br>A note's feature: each bin's level, averaged over its 23 frames.",
          ("#FFFFFF", "#9673A6"), fs=15, raw=True, extra="align=left;spacingLeft=12;")

    # 3. what it buys
    q, label, test, _, audio = sp.c.notes(with_audio=True)
    k0 = int(np.nonzero(test & (label == 3))[0][0])  # a violin note
    s = sp.samples(audio[k0])
    y = sp.mac_out(sp.frames(s) @ sp.dft_weights().T)
    lv = sp.level(y[:, :sp.BINS], y[:, sp.BINS:])  # frames x bins
    f.head(1120, 115, 450, "<b>3. What the models gain</b>")
    f.text(1120, 155, 450, 22, "a violin note: 23 frames, 32 bins, darker is louder", fs=14)
    cw, ch = 14, 6
    for fr in range(lv.shape[0]):
        for b in range(lv.shape[1]):
            f.rect(1150 + fr * cw, 185 + (sp.BINS - 1 - b) * ch, cw, ch,
                   shade((lv[fr, b] - 80) / 130))
    f.text(1150, 380, 322, 18, "time: 32 ms", fs=12, align="center", color="#666666")
    f.text(1475, 185, 90, 18, "12 kHz", fs=12, color="#666666")
    f.text(1475, 360, 90, 18, "0 Hz", fs=12, color="#666666")
    f.text(1120, 410, 450, 22, "test notes right, network (correlator):", fs=15,
           extra="fontStyle=1;")
    for j, (name, net, corr, c) in enumerate(GAIN):
        yy = 445 + j * 58
        f.text(1120, yy, 200, 40, name, fs=14)
        f.rect(1320, yy + 8, 2.2 * net, 24, c[0], c[1])
        f.text(1325 + 2.2 * net, yy + 4, 80, 32, f"{net:.0f} % ({corr:.0f})", fs=14,
               extra="fontStyle=1;")
    f.save()


# from spectrogram.py eval and the bench (BONUS_2---Spectrogram/2.sim/run-sim.sh)
SPEC_CLOCKS = [9218, 54128, 106949]
GAIN = [("raw samples, 64", 38.8, 26.3, RED),
        ("spectrum, no window", 52.4, 45.2, ORA),
        ("spectrum, Hann", 77.0, 61.5, GRN),
        ("harmonics (bonus 1, PC)", 57.8, 45.5, BLU)]


#--------------------------------------
# Bonus 3: the result queue's counters
#--------------------------------------
def slots(f, cx, cy, r, n, full, first, bad=-1):
    """n slots in a circle, full of them from first on; bad: written over"""
    for i in range(n):
        a = 2 * math.pi * i / n - math.pi / 2
        x, y = cx + r * math.cos(a), cy + r * math.sin(a)
        used = (i - first) % n < full
        c = RED if i == bad else (LAV if used else GRY)
        f.box(x - 20, y - 15, 40, 30, str(i), c, fs=13, extra="rounded=0;")


def counters():
    f = Fig("lab22-bonus-counters", 1600, 1190, "Ring counters in hardware",
            "the MAC's results in a queue: how many wait, how much room, and what got lost")

    # 1. the queue
    f.head(50, 115, 520, "<b>1. The queue</b>: 16 slots, two pointers, two counters")
    slots(f, 300, 380, 150, 16, 10, 3)
    f.text(230, 350, 140, 60, "<b>entries 10<br>free 6</b>", fs=18, align="center", raw=True)
    f.text(440, 190, 170, 40, "<b>rp</b>: the oldest,<br>the CPU pops it", fs=14, raw=True)
    f.arrow(470, 232, 448, 302)
    f.text(50, 190, 230, 40, "<b>wp</b>: the next free slot,<br>the array writes it", fs=14,
           raw=True)
    f.arrow(120, 232, 150, 302)
    f.box(50, 620, 510, 125,
          "<b>Why counters</b>: wp = rp says empty <i>and</i> full. The two counters say "
          "which, and the CPU reads both in one register: no pointers in the firmware, no "
          "subtraction round the end. Each moves a step a clock: up on a write, down on a "
          "pop, still on both.", ("#FFFFFF", "#9673A6"), fs=15, raw=True,
          extra="align=left;spacingLeft=12;")

    # 2. flow control
    f.head(600, 115, 480, "<b>2. Flow control</b>: the CPU and the MAC")
    f.box(600, 160, 470, 175,
          "<b>Back-pressure, by the counters</b><br>room = free - 1 (one push may be on its "
          "way)<br>push that many samples<br>pop as many as <b>entries</b> says<br>"
          f"<b>{Q_RUN[0]} samples in {Q_RUN[1]} bursts, {Q_RUN[2]} clocks a sample</b>",
          YEL, fs=15, raw=True)
    f.box(600, 355, 470, 200,
          "<b>Overflow</b>: the array has no stall, so a result with no room is "
          "<b>dropped</b>, not waited for.<br>The drop sets <b>flags.overflow</b>: sticky, "
          "it stays up until the CPU writes 1 to it (a 0 leaves it). So no loss goes "
          "unseen, however late the CPU looks.", RED, fs=15, raw=True)
    for i, (t, c) in enumerate((("full", LAV), ("drop", RED), ("flag = 1", RED),
                                ("...", WHT), ("write 1", YEL), ("flag = 0", GRN))):
        x = 600 + i * 79
        f.box(x, 580, 72, 34, t, c, fs=13)
        if i:
            f.arrow(x - 7, 597, x, 597)
    f.box(600, 640, 470, 105,
          "The firmware's own test: 19 pushes into 16 slots, no pops. The flag is up, the "
          "first 16 results are kept, in order; then entries 0, free 16, and an empty pop "
          "reads 0.", ("#FFFFFF", "#B85450"), fs=15, raw=True,
          extra="align=left;spacingLeft=12;")

    # 3. the planted bug
    f.head(1120, 115, 450, "<b>3. The planted bug</b>: a wrap one slot early")
    slots(f, 1245, 280, 110, 16, 15, 0, bad=0)
    f.text(1380, 190, 190, 180,
           "BUG = 1: the pointers wrap after slot 14. 15 slots, but the counters count to "
           "16: the 16th result lands on slot 0, over the oldest.", fs=14)
    f.text(1120, 432, 450, 22, "the bench, tb_queue: random bursts against a model", fs=15,
           extra="fontStyle=1;")
    for j, (name, err, n, c) in enumerate((("BUG = 0", 0, Q_CHECKS, GRN),
                                           ("BUG = 1", Q_BUG, Q_CHECKS, RED),
                                           ("BUG = 2", Q_BUG2, Q_CHECKS2, RED))):
        yy = 462 + j * 40
        f.text(1120, yy, 110, 34, name, fs=15)
        f.box(1230, yy + 3, 330, 28, f"{err} errors in {n:,} checks", c, fs=14)
    f.box(1120, 590, 440, 155,
          "<b>Why only a full queue shows it</b>: below 15 results, both pointers wrap "
          "alike and all is well. The bug needs the queue full <i>and</i> wrapped, so the "
          "bench's bursts push past the room again and again "
          f"({Q_OVF} overflows).", ("#FFFFFF", "#B85450"), fs=15, raw=True,
          extra="align=left;spacingLeft=12;")

    # 4. two helpers for the CPU
    f.head(50, 790, 1100, "<b>4. Two helpers for the CPU</b>: push-and-pop in one read, "
           "and a valid bit in the popped word")
    f.box(50, 835, 510, 150,
          "<b>Push-and-pop</b> (PLUS_PUSHPOP): one read, and its address carries the "
          "sample<br><b>lw w, 0x6004_0400 + 4 × x</b><br>It pops the oldest result and "
          "pushes x. A store cannot do it: the CPU takes no data back from a write.",
          YEL, fs=15, raw=True)
    f.text(50, 1000, 510, 24, "<b>popv</b> and push-and-pop's word (PLUS_POP_VALID)", fs=15,
           raw=True)
    f.box(50, 1028, 90, 44, "<b>31</b><br>valid", GRN, fs=13, raw=True, extra="rounded=0;")
    f.box(140, 1028, 420, 44, "<b>30 .. 0</b><br>the result", LAV, fs=13, raw=True,
          extra="rounded=0;")
    f.text(50, 1080, 510, 60, "Pop until bit 31 is 0: one <b>bgez</b>, no counter read. "
           "Empty reads 0.", fs=15, raw=True)

    f.box(600, 835, 470, 150,
          "<b>Both, one loop</b><br>for each sample x:<br>"
          "&nbsp;&nbsp;w = pushpop(x)<br>&nbsp;&nbsp;if w is valid: keep it<br>"
          "then pop until all are in", YEL, fs=15, raw=True,
          extra="align=left;spacingLeft=16;")
    f.box(600, 1000, 470, 145,
          "<b>BUG = 2</b>: valid looks at the queue <i>after</i> this pop (entries &gt; 1), "
          "not at the word it rides with. The last result reads as not valid, and is "
          "lost: the bench reads popv on a nearly empty queue.", RED, fs=15, raw=True,
          extra="align=left;spacingLeft=12;")

    f.text(1120, 835, 450, 24, "<b>Clocks a sample</b> (fir_queue.c, N = 8)", fs=15, raw=True)
    top = max(c for _, c, _ in Q_WAYS)
    for j, (name, clk, c) in enumerate(Q_WAYS):
        yy = 870 + j * 54
        f.text(1120, yy, 170, 40, name, fs=14, raw=True)
        f.box(1290, yy + 4, 250 * clk / top, 32, f"<b>{clk}</b>", c, fs=14, raw=True,
              extra="rounded=0;")
    f.save()


# from the benches (BONUS_3---RingCounters/2.sim/run-sim.sh, N = 8)
Q_RUN = [512, 37, 60]  # samples, bursts, clocks a sample
Q_BUG = 325
Q_CHECKS = 19675
Q_OVF = 506
Q_BUG2 = 443  # BUG = 2, both helpers on
Q_CHECKS2 = 22265
Q_WAYS = [("step 6: push, read R", 42, GRY), ("by the counters", 60, LAV),
          ("by the valid bit", 59, LAV), ("by push-and-pop", 34, GRN), ("by both", 40, GRN)]


def main():
    names = sys.argv[1:] or ["correlator", "spectrogram", "counters"]
    for n in names:
        {"correlator": correlator, "spectrogram": spectrogram, "counters": counters}[n]()


if __name__ == "__main__":
    main()
