#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 19, as draw.io files (lab19-*.drawio). Python 3,
# stdlib only.
#
#   python3 0.doc/draw-lab19.py [out_dir]
#
# out_dir: default 0.doc. Then export each to PNG with draw.io
# (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import html
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # our blocks
BLU = ("#DAE8FC", "#6C8EBF")  # upstream's blocks
GRN = ("#D5E8D4", "#82B366")  # outputs
LAV = ("#E1D5E7", "#9673A6")  # the I2S master
ORA = ("#FAD7AC", "#D79B00")  # clocks
GRY = ("#F5F5F5", "#666666")  # the bench
DARK = ("#2B2B2B", "#000000")  # chips that are not ours
PURPLE = "#9033D6"


def box_style(c, fs=16, extra=""):
    return (f"rounded=1;arcSize=10;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=2;shadow=1;fontSize={fs};{FONT}{extra}")


def text_style(fs=16, align="left", color="#000000"):
    return (f"text;html=1;whiteSpace=wrap;strokeColor=none;fillColor=none;{FONT}"
            f"fontSize={fs};align={align};verticalAlign=middle;fontColor={color};")


def wire_style(color="#000000", width=2, dashed=False):
    d = "dashed=1;" if dashed else ""
    return (f"endArrow=classic;endFill=1;html=1;rounded=0;strokeWidth={width};"
            f"strokeColor={color};{d}fontSize=14;{FONT}labelBackgroundColor=#FFFFFF;")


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

    def text(self, x, y, w, h, text, fs=16, align="left", color="#000000"):
        self.box(x, y, w, h, text, text_style(fs, align, color))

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

    def banner(self, title, sub):
        self.box(20, 20, self.w - 40, 70,
                 f"<b>{title}</b><br><span style=\"font-size:16px\">{sub}</span>",
                 "whiteSpace=wrap;html=1;rounded=1;arcSize=12;fillColor=#9033D6;"
                 f"strokeColor=none;fontColor=#FFFFFF;{FONT}fontSize=24;")

    def save(self, out):
        body = "\n".join(self.cells)
        xml = (f'<mxfile host="drawio" type="device"><diagram name="{self.name}" id="{self.name}">'
               f'<mxGraphModel dx="{self.w}" dy="{self.h}" grid="0" gridSize="10" guides="1" '
               f'tooltips="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" '
               f'pageWidth="{self.w}" pageHeight="{self.h}" background="#ffffff" math="0" '
               f'shadow="0"><root><mxCell id="0" /><mxCell id="1" parent="0" />\n{body}\n'
               f'</root></mxGraphModel></diagram></mxfile>\n')
        with open(os.path.join(out, f"{self.name}.drawio"), "w") as f:
            f.write(xml)


def port():
    """Part 1: opl3_fpga as it is, its player, the I2S out, and the bench."""
    d = Drawing("lab19-port", 1500, 760)
    d.banner("lab_19_1: opl3_fpga as it is, on the Tang Nano 20K",
             "one clock, 35 MHz; a sample every 704 clocks: 49 715.909 Hz, the YMF262's own rate")

    # clock
    d.box(40, 130, 150, 70, "<b>27 MHz</b><br>oscillator", box_style(ORA))
    d.box(240, 130, 260, 70, "<b>opl3_pll</b><br>27 / 9 × 35 = 105 MHz<br>CLKOUTD3: ÷ 3 = 35 MHz",
          box_style(ORA, 14))
    d.line([(190, 165), (240, 165)], wire_style())
    d.text(510, 130, 330, 70, "clk and srst_n to every block below. "
           "The I2S frame is 64 × 11 clocks: the same 704", 14)

    # player
    d.box(40, 260, 230, 150, "<b>vgm_player</b><br>ROM: opl3-test.INIT.vh<br>"
          "write, wait, mark<br>(make_vgm.py)<br>in the CPU's place", box_style(YEL, 15))
    d.line([(270, 335), (380, 335)], wire_style(), "cs_n, wr_n<br>A1 A0, D7..0")

    # the OPL3
    d.box(380, 240, 620, 330, "", box_style(BLU, 14, "verticalAlign=top;"))
    d.text(390, 245, 600, 30, "<b>opl3</b>: gtaylormb/opl3_fpga at 93f8bcb, LGPL-3.0, as it is", 16)
    d.box(400, 290, 170, 100, "<b>host_if</b><br>the YMF262's bus<br>+ afifo (ours: one clock)",
          box_style(BLU, 13))
    d.box(600, 290, 180, 100, "<b>control_operators</b><br>36 slots in turn,<br>2 clocks each",
          box_style(BLU, 13))
    d.box(810, 290, 170, 100, "<b>operator</b><br>phase, envelope,<br>log-sine, exp",
          box_style(BLU, 13))
    d.box(600, 430, 380, 110, "<b>channels</b><br>each slot's output weighed into L and R<br>"
          "L = A + C, R = B + D, clamped to 16 bits", box_style(BLU, 13))
    d.box(400, 430, 170, 110, "<b>clk_div</b><br>sample_clk_en<br>every 704 clocks", box_style(BLU, 13))
    d.line([(570, 340), (600, 340)], wire_style())
    d.line([(780, 340), (810, 340)], wire_style())
    d.line([(895, 390), (895, 430)], wire_style())
    d.line([(570, 485), (600, 485)], wire_style())

    # mono and I2S
    d.box(1050, 430, 170, 110, "<b>mono</b><br>L + R,<br>clipped to ±32 767", box_style(YEL, 14))
    d.line([(980, 485), (1050, 485)], wire_style(), "L, R")
    d.box(1050, 260, 170, 120, "<b>i2s_master</b><br>lab 14<br>FIFO 8 samples<br>BCLK_HALF 11",
          box_style(LAV, 14))
    d.line([(1135, 430), (1135, 380)], wire_style())
    d.box(1290, 260, 170, 120, "<b>MAX98357A</b><br>I2S amplifier<br>pins 56, 55, 54, 51",
          box_style(DARK, 14, "fontColor=#FFFFFF;"))
    d.line([(1220, 320), (1290, 320)], wire_style(), "BCLK, LRCK, DIN")
    d.text(1250, 395, 230, 40, "LED0-3: key on; LED4: clipped; LED5: a click", 13)

    # the bench
    d.box(40, 610, 1420, 120, "", box_style(GRY, 14, "dashed=1;verticalAlign=top;"))
    d.text(55, 615, 1390, 30, "<b>tb_lab_19_1</b>, the bench: Nuked-OPL3, the golden model "
           "(C, LGPL-2.1, DPI-C)", 16)
    d.text(55, 650, 1390, 70, "every register write on the bus goes into Nuked too; at each "
           "sample Nuked makes one; L against Nuked's A, R against B (B one sample earlier). "
           "Section by section against baseline.txt. The pins: i2s_check, then lab19_1.wav", 14)
    d.line([(155, 410), (155, 610)], wire_style("#666666", 2, True), "writes")
    d.line([(790, 540), (790, 610)], wire_style("#666666", 2, True), "samples")
    d.save(OUT)


def host():
    """Part 2: the host bus, the register file, the timers, the time base."""
    d = Drawing("lab19-host", 1500, 900)
    d.banner("lab_19_2: the host bus, the register file, the timers",
             "ours (yellow) on one clock; upstream's (blue) take their registers from opl3_regs")

    # the bus
    d.box(40, 140, 200, 130, "<b>host</b><br>vgm_player now,<br>the CPU in part 8", box_style(YEL, 15))
    d.line([(240, 205), (330, 205)], wire_style(), "cs_n, wr_n<br>A1 A0, D")

    # host_if
    d.box(330, 130, 300, 150, "<b>opl3_host_if</b><br>1. A0 = 0: the register's number,<br>"
          "A1 the bank<br>2. A0 = 1: the data: <i>reg_wr</i><br>"
          "<s>FIFO, 64 words</s>: gone", box_style(YEL, 14))
    d.line([(630, 205), (700, 205)], wire_style(), "reg_wr")

    # the register file
    d.box(700, 120, 340, 260, "<b>opl3_regs</b>: one decoder<br><br>"
          "<i>glb</i>: 02, 03, 04 timers<br>08 NTS, BD drums, 104 4-op, 105 NEW<br><br>"
          "<i>ch_out</i>[2][9]: C0..C8 outputs, CNT<br>OPL2 mode: A and B only<br><br>"
          "04 bit 7: <i>irq_rst</i>, other bits kept", box_style(YEL, 14))

    # timers
    d.box(1110, 120, 350, 170, "<b>opl3_timers</b><br>timer 1: +1 every 4 samples, 80.5 µs<br>"
          "timer 2: +1 every 16, 321.8 µs<br>past ff: the preset again, a flag<br>"
          "status: IRQ, FT1, FT2", box_style(YEL, 14))
    d.line([(1040, 200), (1110, 200)], wire_style(), "timer, irq_rst")
    d.line([(1285, 120), (1285, 100), (480, 100), (480, 130)], wire_style(), "status: dout")
    d.box(1290, 320, 170, 60, "<b>irq_n</b>", box_style(GRN, 15))
    d.line([(1375, 290), (1375, 320)], wire_style())

    # upstream's blocks
    d.box(330, 440, 1130, 150, "", box_style(BLU, 14, "verticalAlign=top;"))
    d.text(345, 445, 1100, 30, "<b>upstream's</b>, until parts 3 to 7 rework them", 16)
    d.box(350, 485, 340, 90, "<b>control_operators</b><br>20..95, A0..B8, E0..F5 in its RAMs<br>"
          "NTS and BD from <i>glb</i>", box_style(BLU, 13))
    d.box(720, 485, 300, 90, "<b>operator</b><br>phase, envelope, log-sine, exp", box_style(BLU, 13))
    d.box(1050, 485, 390, 90, "<b>channels</b><br>the mix, from <i>ch_out</i>: no 2× in OPL2 mode",
          box_style(BLU, 13))
    d.line([(690, 530), (720, 530)], wire_style())
    d.line([(1020, 530), (1050, 530)], wire_style())
    d.line([(800, 380), (800, 440)], wire_style())
    d.text(810, 382, 150, 25, "glb, ch_out", 14)
    d.line([(600, 280), (600, 440)], wire_style(), "reg_wr")

    # the time base, to scale
    d.box(40, 640, 240, 110, "<b>opl3_strobes</b><br>one counter", box_style(YEL, 15))
    d.line([(160, 640), (160, 515), (350, 515)], wire_style(), "sample_en")
    d.line([(260, 640), (260, 420), (1075, 420), (1075, 250), (1110, 250)],
           wire_style("#000000", 2, True))
    d.text(280, 395, 300, 25, "sample_en: the timers' steps", 13)
    x0, w = 330, 1100
    slot_w = w * 19 / 704
    d.text(x0, 625, w, 25, "a sample at 35 MHz: 704 clocks = 36 slots × 19 + 20 idle "
           "(at 105 MHz: 2112 = 36 × 58 + 24)", 14)
    for i in range(36):
        d.box(x0 + i * slot_w, 655, slot_w, 40, str(i), box_style(ORA, 11, "shadow=0;arcSize=5;"))
    d.box(x0 + 36 * slot_w, 655, w - 36 * slot_w, 40, "", box_style(GRY, 11, "shadow=0;"))
    d.text(x0, 700, 400, 25, "↑ sample_en, slot_en", 13)
    d.text(x0 + 2 * slot_w, 725, 900, 25, "slot_en: a slot starts. Unused in part 2: "
           "the operators will share hardware per slot from part 3", 13)
    d.save(OUT)




def phase():
    """Part 3: the phase generator and the vibrato."""
    d = Drawing("lab19-phase", 1500, 860)
    d.banner("lab_19_3: the phase generator and the vibrato",
             "opl3_phase: one block for upstream's calc_phase_inc, vibrato and phase accumulators")

    # the inputs
    d.box(40, 130, 230, 150, "<b>control_operators</b><br>this operator's registers:<br>"
          "F-number, block (A0..B8)<br>MULT, VIB (20..35)", box_style(BLU, 14))
    d.box(40, 310, 230, 90, "<b>BD bit 6</b>: DVB<br>vibrato 14 or 7 cents", box_style(YEL, 14))
    d.box(40, 430, 230, 110, "<b>samples</b>: a counter<br>+1 a sample, at operator 35<br>"
          "top 3 bits: vibrato step", box_style(YEL, 14))

    # the stages
    d.box(330, 130, 330, 410, "<b>p0</b><br><br>vib = F-number[9:7]<br>"
          "0 at steps 0 and 4<br>half on the slopes<br>half again if DVB = 0<br><br>"
          "f = F-number ± vib<br>(− at steps 5, 6, 7)", box_style(YEL, 15))
    d.box(700, 130, 300, 410, "<b>p1</b><br><br>base = (f &lt;&lt; block) &gt;&gt; 1<br><br>"
          "MULT_X2:<br>1, 2, 4, 6 .. 20,<br>20, 24, 24, 30, 30"
          "<br><br>step = base × MULT_X2 / 2<br><br>17 × 5 bits,<br>"
          "upstream: 19 × 5, one DSP", box_style(YEL, 15))
    d.box(1040, 130, 420, 270, "<b>p2</b><br><br>acc = <i>acc</i> + step<br>"
          "a key-on: acc = 0 + step, as Nuked<br>(upstream: 0, one step short)<br><br>"
          "phase = acc[18:9]: 1024 steps a turn", box_style(YEL, 15))
    d.box(1040, 430, 420, 110, "<b>acc_ram</b>: 64 × 19 bits<br>one accumulator per operator<br>"
          "read at p1, written at p2; LUT RAM", box_style(YEL, 14))
    d.line([(270, 205), (330, 205)], wire_style())
    d.line([(270, 355), (330, 355)], wire_style())
    d.line([(270, 485), (330, 485)], wire_style())
    d.line([(660, 335), (700, 335)], wire_style(), "f")
    d.line([(1000, 265), (1040, 265)], wire_style(), "step")
    d.line([(1250, 430), (1250, 400)], wire_style(), "acc")
    d.line([(1460, 265), (1480, 265), (1480, 600), (1250, 600), (1250, 640)], wire_style(), "phase_p2")

    # upstream's, after
    d.box(900, 640, 560, 80, "<b>phase_generator</b> (upstream's): rhythm, + modulation,<br>"
          "waveform, log-sine, exponent: parts 4 and 6", box_style(BLU, 14))
    d.box(900, 740, 560, 60, "<b>envelope_generator</b>: the key-on, as <i>pg_reset_p2</i>",
          box_style(BLU, 14))
    d.line([(900, 770), (870, 770), (870, 580), (1020, 580), (1020, 370), (1040, 370)],
           wire_style("#000000", 2, True))

    # the vibrato triangle
    x0, y0, sw, h = 40, 640, 100, 40
    d.text(x0, 600, 800, 30, "<b>The vibrato</b>: 8 steps of 1024 samples, 6.1 Hz; "
           "the F-number moves by vib", 15)
    lv = [0, 1, 2, 1, 0, -1, -2, -1]
    names = ["0", "+½", "+1", "+½", "0", "−½", "−1", "−½"]
    for i, v in enumerate(lv):
        y = y0 + 60 - v * 30
        d.box(x0 + i * sw, y, sw - 6, h, names[i], box_style(ORA, 14, "shadow=0;arcSize=5;"))
    d.text(x0, 800, 800, 30, "steps 0 to 7, each 1024 samples (Nuked: vibpos)", 13)
    d.save(OUT)


def wave_points(ws, n=96):
    """One turn of waveform ws at full level, -1..1, as the chip makes it."""
    pts = []
    for k in range(n + 1):
        p = (k * 1024 // n) & 1023 if k < n else 1023
        x = p / 1024 * 2 * math.pi
        h, q = p >> 9, (p >> 8) & 1
        if ws == 0:
            v = math.sin(x)
        elif ws == 1:
            v = max(math.sin(x), 0)
        elif ws == 2:
            v = abs(math.sin(x))
        elif ws == 3:
            v = 0 if q else abs(math.sin(x))
        elif ws == 4:
            v = 0 if h else math.sin(2 * x)
        elif ws == 5:
            v = 0 if h else abs(math.sin(2 * x))
        elif ws == 6:
            v = -1 if h else 1
        else:  # the attenuation grows 8 steps a phase step: 2^(-p / 32)
            s = (p & 511) ^ (511 if h else 0)
            v = (-1 if h else 1) * 2 ** (-s / 32)
        pts.append((k / n, v))
    return pts


def tables():
    """Part 4: the log-sine and exponent tables in one ROM; the 8 waveforms."""
    d = Drawing("lab19-tables", 1500, 1060)
    d.banner("lab_19_4: the log-sine and exponent tables",
             "gain without a multiplier: add in the log domain, then one exponent. "
             "opl3_wave: one ROM, three tables, one port")

    # the inputs
    d.box(40, 130, 220, 110, "<b>phase_p3</b>: 10 bits<br>1024 steps a turn<br>"
          "(with the modulation)", box_style(BLU, 14))
    d.box(40, 260, 220, 80, "<b>ws</b>: E0..F5<br>one of 8 waveforms", box_style(BLU, 14))
    d.box(40, 360, 220, 110, "<b>env_p3</b>: 11 bits<br>the envelope,<br>0.1875 dB a step",
          box_style(BLU, 14))

    # p3
    d.box(310, 130, 300, 210, "<b>p3: where to read</b><br><br>a quarter wave: phase[7:0]<br>"
          "2nd quarter: backwards, ~phase<br>ws 4, 5: twice as fast<br>"
          "ws 6, 7: the log-saw<br>mute, neg: from phase[9:8]", box_style(YEL, 14))
    d.line([(260, 185), (310, 185)], wire_style())
    d.line([(260, 300), (310, 300)], wire_style())

    # the ROM
    d.box(680, 130, 280, 340, "", box_style(YEL, 14, "verticalAlign=top;"))
    d.text(690, 135, 260, 30, "<b>rom</b>: 1024 × 12, one port", 15, "center")
    d.box(700, 170, 240, 85, "<b>0..255: log-sine</b><br>−log2(sin x) × 256: 2137 .. 0",
          box_style(ORA, 13))
    d.box(700, 265, 240, 85, "<b>512..1023: log-saw</b><br>x × 8 (ws 7); word 0 for ws 6",
          box_style(ORA, 13))
    d.box(700, 360, 240, 95, "<b>256..511: exponent</b><br>2<sup>x / 256</sup> × 1024:<br>"
          "2042 .. 1024", box_style(ORA, 13))
    d.line([(610, 235), (680, 235)], wire_style(), "p3: where")

    # p4
    d.box(1030, 130, 430, 150, "<b>p4: att = word + env × 8</b><br><br>"
          "a product is a sum of logs:<br>sin × gain = 2<sup>−(att)</sup>", box_style(YEL, 14))
    d.line([(960, 235), (1030, 235)], wire_style(), "p4: word")
    d.line([(260, 415), (290, 415), (290, 500), (1245, 500), (1245, 280)], wire_style())
    d.line([(1100, 280), (1100, 300), (980, 300), (980, 385), (960, 385)], wire_style(), "att[7:0]")

    # p5, p6
    d.box(1030, 320, 200, 150, "<b>p5</b><br>(exp × 2) &gt;&gt; att[11:8]<br>"
          "att ≥ 12 × 256: 0", box_style(YEL, 14))
    d.box(1280, 320, 180, 150, "<b>p6: out</b><br>13 bits, signed<br>neg: ~mag", box_style(GRN, 14))
    d.line([(1230, 395), (1280, 395)], wire_style())
    d.line([(960, 440), (1030, 440)], wire_style(), "p5: exp")
    d.text(300, 360, 360, 120, "<b>Upstream</b>: a ROM for each table, 2 block RAMs, and logic for ws 6, 7. "
           "Here one ROM does all. The sweep starts an operator every 2 clocks, "
           "so its p3 and the last one's p4 never meet", 13)

    # the ROM's port, clock by clock
    x0, y0, cw = 310, 560, 140
    d.text(40, y0, 260, 40, "<b>The ROM's port</b>,<br>clock by clock:", 14)
    who = ["op k: wave", "op k: exp", "op k+1: wave", "op k+1: exp",
           "op k+2: wave", "op k+2: exp", "op k+3: wave", "op k+3: exp"]
    for i, t in enumerate(who):
        d.box(x0 + i * cw, y0, cw - 6, 40, t, box_style(ORA if i % 2 == 0 else YEL, 12,
                                                        "shadow=0;arcSize=5;"))

    # the 8 waveforms
    names = ["0: sine", "1: half-sine", "2: abs-sine", "3: pulse-sine",
             "4: sine, 2× (OPL3)", "5: abs-sine, 2× (OPL3)", "6: square (OPL3)",
             "7: log-saw (OPL3)"]
    d.text(40, 630, 1400, 30, "<b>The 8 waveforms</b>: one turn of the phase each, at full level. "
           "The same table, read another way", 15)
    bw, bh = 340, 170
    for ws in range(8):
        bx = 40 + (ws % 4) * (bw + 15)
        by = 670 + (ws // 4) * (bh + 15)
        d.box(bx, by, bw, bh, "", box_style(GRY, 12, "shadow=0;"))
        d.text(bx + 8, by + 4, bw - 16, 24, f"<b>{names[ws]}</b>", 13)
        px, py, pw, ph = bx + 15, by + 32, bw - 30, bh - 44
        d.line([(px, py + ph / 2), (px + pw, py + ph / 2)],
               "endArrow=none;html=1;strokeWidth=1;strokeColor=#999999;")
        pts = [(px + u * pw, py + ph / 2 - v * ph / 2) for u, v in wave_points(ws)]
        d.line(pts, f"endArrow=none;html=1;rounded=0;strokeWidth=2;strokeColor={PURPLE};")
    d.save(OUT)


def envelope():
    """Part 5: the envelope (ADSR), KSL, KSR, tremolo, and the attenuation sum."""
    d = Drawing("lab19-envelope", 1500, 1000)
    d.banner("lab_19_5: the envelope, KSL, KSR, tremolo",
             "opl3_env: one block for upstream's envelope_generator, calc_envelope_shift, "
             "ksl_add_rom and tremolo")

    # ADSR: loudness over time, one note
    gx, gy, gw, gh = 40, 130, 640, 310
    d.box(gx, gy, gw, gh, "", box_style(GRY, 12, "shadow=0;"))
    d.text(gx + 10, gy + 5, gw - 20, 26, "<b>One note</b>: loudness over time "
           "(the level is its attenuation: 0 loud, 511 silent)", 14)
    bx, by, bw, bh = gx + 30, gy + 50, gw - 60, gh - 120
    d.line([(bx, by + bh), (bx + bw, by + bh)], "endArrow=classic;html=1;strokeWidth=1;"
           "strokeColor=#666666;")
    d.line([(bx, by + bh), (bx, by - 10)], "endArrow=classic;html=1;strokeWidth=1;"
           "strokeColor=#666666;")
    pts = []
    for k in range(13):  # the attack: a curve, fast at first
        u = k / 12
        pts.append((bx + u * 110, by + bh * (1 - u) ** 3))
    sus = by + bh * 0.35
    pts += [(bx + 230, sus), (bx + 400, sus), (bx + 560, by + bh)]
    d.line(pts, f"endArrow=none;html=1;rounded=0;strokeWidth=3;strokeColor={PURPLE};")
    for x, w, t in [(bx, 110, "attack"), (bx + 110, 120, "decay"), (bx + 230, 170, "sustain"),
                    (bx + 400, 160, "release")]:
        d.text(x, by + bh + 4, w, 24, f"<b>{t}</b>", 13, "center")
    d.text(bx + 240, sus - 34, 150, 26, "SL: 3 dB a step", 12, "center")
    d.text(bx - 5, by + bh + 28, 300, 24, "▲ key on", 12)
    d.text(bx + 390, by + bh + 28, 200, 24, "▲ key off", 12)

    # the four phases
    fx, fy = 720, 130
    d.box(fx, fy, 200, 90, "<b>ATTACK</b><br>AR; a part of the<br>distance to 0", box_style(YEL, 13))
    d.box(fx + 260, fy, 200, 90, "<b>DECAY</b><br>DR; up 1, 2 or 4", box_style(YEL, 13))
    d.box(fx + 520, fy, 220, 90, "<b>SUSTAIN</b><br>holds with EGT,<br>else RR", box_style(YEL, 13))
    d.box(fx + 260, fy + 200, 200, 90, "<b>RELEASE</b><br>RR, down to silent", box_style(YEL, 13))
    d.line([(fx + 200, fy + 45), (fx + 260, fy + 45)], wire_style(), "level 0")
    d.line([(fx + 460, fy + 45), (fx + 520, fy + 45)], wire_style(), "level = SL")
    d.line([(fx + 630, fy + 90), (fx + 630, fy + 245), (fx + 460, fy + 245)], wire_style(),
           "key off")
    d.line([(fx + 360, fy + 90), (fx + 360, fy + 200)], wire_style(), "key off")
    d.line([(fx + 260, fy + 245), (fx + 100, fy + 245), (fx + 100, fy + 90)], wire_style(),
           "key on: the phase restarts")
    d.text(fx, fy + 305, 740, 26, "AR 15: the attack jumps to 0. 0x1f8 and up: silent, 511", 13)

    # the rate
    d.box(40, 470, 640, 150, "<b>The rate</b>, 0..63, one per phase<br><br>"
          "rate = AR, DR or RR × 4 + ks<br>ks = {block, F-number bit 9 (NTS: 8)}: "
          "all with KSR, else / 4<br>rate's top 4 bits: how often it steps; low 2: in between<br>"
          "eg_timer, every other sample: its lowest set bit sets the pace",
          box_style(YEL, 13))

    d.box(720, 470, 740, 150, "<b>Fixed here</b>, upstream and Carlos's alike:<br>"
          "1. the fast rates' table (Nuked's eg_incstep) read backwards<br>"
          "2. the tremolo a sample early; a new DAM at once, not at the sample's end<br>"
          "The envelope alone, 40 000 samples: 350 428 of 1 440 000 wrong; now 0",
          box_style(ORA, 13, "align=left;spacingLeft=10;"))

    # the sum
    sy = 690
    d.text(40, sy - 40, 1400, 30, "<b>The attenuation</b> opl3_wave gets: a sum of four, "
           "0.1875 dB a step", 15)
    parts = [("level", "the envelope,<br>0..511"), ("TL × 4", "total level,<br>0.75 dB a step"),
             ("KSL", "higher notes quieter:<br>table + block × 8 − 64,<br>× 0, ½, 1, 2"),
             ("tremolo", "AM on: 0..26,<br>DAM: 4.8 or 1 dB")]
    for i, (t, s) in enumerate(parts):
        x = 40 + i * 280
        d.box(x, sy, 220, 110, f"<b>{t}</b><br>{s}", box_style(YEL, 13))
        if i:
            d.text(x - 55, sy + 30, 50, 50, "<b>+</b>", 28, "center")
    d.text(1150 - 55, sy + 30, 50, 50, "<b>=</b>", 28, "center")
    d.box(1150, sy, 310, 110, "<b>env_p3</b>, 11 bits<br>to opl3_wave: att = word + env × 8",
          box_style(GRN, 13))

    # the pipeline, the tremolo
    d.box(40, 840, 640, 130, "<b>p0</b> read phase and level (64 × 11, LUT RAM); the rate; "
          "KSL's table<br><b>p1</b> how far to step; level + TL, KSL + tremolo<br>"
          "<b>p2</b> the new level written back; the key-on to the phase<br>"
          "<b>p3</b> env out", box_style(YEL, 13, "align=left;spacingLeft=10;"))
    tx, ty = 720, 850
    d.text(tx, ty - 10, 740, 26, "<b>The tremolo</b>: 210 steps, one every 64 samples, 3.7 Hz", 14)
    d.line([(tx + 20, ty + 110), (tx + 360, ty + 30), (tx + 700, ty + 110)],
           f"endArrow=none;html=1;rounded=0;strokeWidth=3;strokeColor={PURPLE};")
    d.text(tx + 20, ty + 112, 700, 24, "it moves once a sample, after the last operator, "
           "with DAM as it is then (as Nuked)", 12)
    d.save(OUT)


def chain(d, x, y, ops, label):
    """A 4-op connection: ops is a list of groups; each group modulates in a row."""
    d.text(x, y, 300, 22, f"<b>{label}</b>", 13)
    cy = y + 30
    n = 1
    for grp in ops:
        gx = x + 10
        for i in range(grp):
            d.box(gx, cy, 40, 30, f"<b>{n}</b>", box_style(YEL, 13, "shadow=0;"))
            if i:
                d.line([(gx - 22, cy + 15), (gx, cy + 15)], wire_style(width=1))
            gx += 62
            n += 1
        d.line([(gx - 22, cy + 15), (x + 270, cy + 15)], wire_style(GRN[1], 1, dashed=True))
        cy += 38
    d.text(x + 272, y + 30, 30, 38 * len(ops), "<b>Σ</b>", 18, "center")


def operator():
    """Part 6: the operator's pipeline, the connections, feedback, the drums."""
    d = Drawing("lab19-operator", 1500, 1060)
    d.banner("lab_19_6: the operator, FM, feedback, 4-op, rhythm",
             "opl3_operator: one datapath for 36 operators, in turn; opl3_rhythm: five drums "
             "from three channels")

    # the pipeline
    y = 130
    d.text(40, y - 5, 1400, 26, "<b>One operator</b>, a slot of 2 clocks: phase + modulation, "
           "then the tables of part 4", 15)
    y += 30
    d.box(40, y, 200, 80, "<b>opl3_phase</b><br>part 3: the phase,<br>10 bits", box_style(YEL, 13))
    d.box(300, y, 210, 80, "<b>opl3_rhythm</b><br>a drum's phase<br>(rhythm mode)",
          box_style(YEL, 13))
    d.box(570, y + 10, 60, 60, "<b>+</b>", box_style(GRY, 24, "shadow=0;"))
    d.box(690, y, 240, 80, "<b>opl3_wave</b><br>part 4: log-sine + env,<br>exponent, sign",
          box_style(YEL, 13))
    d.box(990, y, 200, 80, "<b>out</b><br>13 bits, signed", box_style(GRN, 13))
    d.box(690, y + 120, 240, 60, "<b>opl3_env</b>, part 5: the attenuation", box_style(YEL, 13))
    d.line([(240, y + 40), (300, y + 40)], wire_style())
    d.line([(510, y + 40), (570, y + 40)], wire_style())
    d.line([(630, y + 40), (690, y + 40)], wire_style())
    d.line([(930, y + 40), (990, y + 40)], wire_style())
    d.line([(810, y + 120), (810, y + 80)], wire_style())
    d.box(1230, y, 230, 80, "<b>p0</b> key, connection, feedback sum<br><b>p1</b> the shift, the source<br>"
          "<b>p2</b> + modulation  <b>p3..p6</b> opl3_wave", box_style(GRY, 12,
          "align=left;spacingLeft=8;shadow=0;"))

    # the modulation: three sources
    my = y + 220
    d.box(40, my, 300, 110, "<b>none</b><br>a carrier alone (CNT 1),<br>"
          "the hi-hat, snare, tom, cymbal", box_style(GRY, 13))
    d.box(380, my, 330, 110, "<b>feedback</b>: a first operator's own<br>last two outputs:<br>"
          "(out[n-1] + out[n-2]) >> (9 − FB)", box_style(YEL, 13))
    d.box(750, my, 330, 110, "<b>FM</b>: the operator 3 slots before:<br>its p6 is this one's "
          "p0.<br>Its channel's first, or the pair's", box_style(YEL, 13))
    for x in (190, 545, 915):
        d.line([(x, my), (x, my - 30), (600, my - 30), (600, y + 70)], wire_style(PURPLE, 2))
    d.box(1120, my, 340, 110, "<b>The feedback RAM</b>: 2 × 32 × 13, one per channel.<br>"
          "Even samples write one, odd the other:<br>the sum needs no order. A second "
          "operator writes its first's output", box_style(ORA, 12, "align=left;spacingLeft=8;"))

    # the connections
    cy = my + 160
    d.text(40, cy - 10, 1400, 26, "<b>The connections</b>: CNT per channel; 104 pairs channels "
           "c and c + 3 into one of four (operators 1 to 4; → FM, Σ the output)", 15)
    cy += 25
    chain(d, 40, cy, [2], "2-op, CNT 0: FM")
    chain(d, 40, cy + 90, [1, 1], "2-op, CNT 1: added (AM)")
    chain(d, 400, cy, [4], "4-op 0, 0")
    chain(d, 400, cy + 90, [2, 2], "4-op 0, 1")
    chain(d, 760, cy, [1, 3], "4-op 1, 0")
    chain(d, 760, cy + 120, [1, 2, 1], "4-op 1, 1")

    # the drums
    dy = cy + 290
    d.text(40, dy - 10, 1400, 26, "<b>Rhythm mode</b> (BD bit 5): channels 6, 7, 8 of bank 0 "
           "become five drums, keyed by BD bits 4..0", 15)
    dy += 25
    drums = [("bass drum", "channel 6: an FM pair,<br>as any other"),
             ("hi-hat", "7, first: noise,<br>the two phases' XOR"),
             ("snare", "7, second: noise,<br>the hi-hat's bit 8"),
             ("tom-tom", "8, first: a plain sine"),
             ("cymbal", "8, second: the XOR,<br>no noise")]
    for i, (t, s) in enumerate(drums):
        d.box(40 + i * 230, dy, 210, 90, f"<b>{t}</b><br>{s}", box_style(YEL, 13))
    d.box(1200, dy, 260, 90, "<b>The noise</b>: 23-bit LFSR,<br>taps 14 and 0, a step<br>"
          "every slot: 36 a sample", box_style(LAV, 13))
    d.box(40, dy + 120, 1420, 60, "<b>Fixed here</b>, against upstream: the noise (Nuked's "
          "23-bit LFSR every slot, not 0x800302 once a sample); a drum's key ORs the channel's "
          "with BD's; the cymbal's bits only in rhythm mode; OPL2 waveforms masked at the write. "
          "Rhythm, left side: exact",
          box_style(ORA, 13, "align=left;spacingLeft=10;"))
    d.save(OUT)



def mix():
    """Part 7: the chip all ours; a sample's sweep and the mix's delay; the four outputs."""
    d = Drawing("lab19-mix", 1500, 1000)
    d.banner("lab_19_7: the channels, the mix, 49.716 kHz",
             "opl3_op_regs: the registers by slot; opl3_mix: four outputs, as the YMF262 "
             "takes them; no upstream block left")

    # the chip
    y = 130
    d.text(40, y - 5, 1400, 26, "<b>The chip</b>, every block ours: a slot's registers, "
           "its operator, then the mix", 15)
    y += 50
    d.box(40, y, 190, 90, "<b>opl3_host_if</b><br>the YMF262's bus<br>(part 2)", box_style(YEL, 13))
    d.box(290, y - 20, 230, 60, "<b>opl3_regs</b>: chip-wide,<br>C0's outputs and CNT",
          box_style(YEL, 13))
    d.box(290, y + 60, 230, 70, "<b>opl3_op_regs</b>: 20..F5, A0..C8<br>in LUT RAMs, by slot; "
          "the keys", box_style(YEL, 13))
    d.box(580, y + 60, 230, 70, "<b>opl3_operator</b><br>part 6: one for all 36",
          box_style(YEL, 13))
    d.box(870, y, 230, 130, "<b>opl3_mix</b><br>once, twice or not;<br>to A, B, C, D by C0;<br>"
          "36 summed, clamped", box_style(YEL, 13))
    d.box(1160, y, 300, 130, "<b>A, B, C, D</b>: 16 bits each<br>A left, B right: a Sound "
          "Blaster's two.<br>C and D: a second pair, not wired on the card",
          box_style(GRN, 13))
    d.line([(230, y + 45), (260, y + 45), (260, y + 10), (290, y + 10)], wire_style())
    d.line([(260, y + 45), (260, y + 95), (290, y + 95)], wire_style())
    d.line([(520, y + 95), (580, y + 95)], wire_style(), "regs")
    d.line([(810, y + 95), (870, y + 95)], wire_style(), "out")
    d.line([(520, y + 10), (870, y + 10)], wire_style(), "C0, 104, BD")
    d.line([(1100, y + 65), (1160, y + 65)], wire_style())
    d.box(40, y + 150, 480, 50, "<b>opl3_strobes</b>: sample_en every 704 clocks; "
          "then 36 slots, 2 clocks each", box_style(ORA, 13))

    # a sample: the sweep and the delay
    sy = 410
    d.text(40, sy - 10, 1400, 26, "<b>A sample</b>, 704 clocks: the 36 slots in the first 72; "
           "the chip takes B, D after slot 14 and A, C after slot 32", 15)
    sy += 30
    x0, sw = 40, 38
    for s in range(36):
        late_bd = s >= 15
        late_ac = s >= 33
        c = GRN if not late_bd else (LAV if late_ac else BLU)
        d.box(x0 + s * sw, sy, sw - 4, 40, f"{s}", box_style(c, 11, "shadow=0;arcSize=20;"))
    for s, t in ((14, "B, D taken"), (32, "A, C taken")):
        x = x0 + (s + 1) * sw - 2
        d.line([(x, sy - 6), (x, sy + 70)], f"endArrow=none;html=1;strokeWidth=3;"
               f"strokeColor={PURPLE};")
        d.text(x - 80, sy + 72, 160, 24, f"<b>{t}</b>", 13, "center", PURPLE)
    d.box(40, sy + 110, 440, 70, "<b>slots 0..14</b>: this sample's output on all four",
          box_style(GRN, 13))
    d.box(510, sy + 110, 440, 70, "<b>slots 15..32</b>: this sample's on A, C;<br>"
          "the sample before's on B, D", box_style(BLU, 13))
    d.box(980, sy + 110, 480, 70, "<b>slots 33..35</b>: the sample before's on all four.<br>"
          "Each keeps its last output: 21 × 13 LUT RAM", box_style(LAV, 13))

    # how often
    hy = sy + 220
    d.text(40, hy - 10, 1400, 26, "<b>How often</b> an operator counts, then C0 bits 4..7 "
           "send it to A, B, C, D", 15)
    hy += 25
    rows = [("2-op", "the second operator; the first too with CNT 1"),
            ("4-op pair", "by both CNTs; the second channel's C0 routes"),
            ("drums", "twice each; the bass drum's first operator never")]
    for i, (t, s) in enumerate(rows):
        d.box(40 + i * 480, hy, 450, 60, f"<b>{t}</b>: {s}", box_style(YEL, 13))
    d.box(40, hy + 90, 1420, 80, "<b>Fixed here</b>, against upstream, as Nuked-OPL3: "
          "four outputs, each clamped (upstream summed A + C and B + D); the chip's mix delay; a key is a B0 write, and a "
          "pair's first channel keys all four; NTS counts from a channel's next frequency write. "
          "The whole test tune and 100 000 random samples: exact",
          box_style(ORA, 13, "align=left;spacingLeft=10;"))
    d.save(OUT)


def soc():
    """Part 8: eduSOC with a Sound Blaster Pro 2: the ports, the card's blocks, the paths."""
    d = Drawing("lab19-soc", 1500, 880)
    d.banner("lab_19_8: eduSOC with a Sound Blaster Pro 2",
             "the CPU at the PC's I/O ports; part 11's small OPL3, a DSP, a mixer, an 8237; "
             "one I2S frame a sample: 49 632 Hz")

    # the CPU side
    y = 130
    d.box(40, y, 200, 110, "<b>eduBOS5</b><br>sb_player.c<br>MIDI, VGM, effects", box_style(YEL, 14))
    d.box(300, y, 200, 110, "<b>io_split</b><br>page 5: the I/O ports<br>port p at "
          "0x5000_0000 + 4p", box_style(YEL, 13))
    d.line([(240, y + 55), (300, y + 55)], wire_style(), "bus")
    d.box(300, y + 160, 200, 70, "<b>soc_fabric</b><br>DMEM, CSR, video, SDRAM", box_style(BLU, 13))
    d.line([(400, y + 110), (400, y + 160)], wire_style(), "pages 1..4")
    d.box(40, y + 290, 200, 80, "<b>microSD</b><br>TEST.MID, TEST.VGM,<br>FX.RAW, GENMIDI.OP2",
          box_style(DARK, 13, "fontColor=#FFFFFF;"))
    d.box(300, y + 290, 200, 80, "<b>sdram_arb</b><br>the DMA first", box_style(YEL, 13))
    d.line([(400, y + 230), (400, y + 290)], wire_style())
    d.line([(240, y + 330), (270, y + 330), (270, y + 195), (300, y + 195)],
           wire_style("#666666", 2, True), "files")
    d.box(300, y + 420, 200, 60, "<b>SDRAM</b>: the files,<br>the patches, the effect",
          box_style(DARK, 13, "fontColor=#FFFFFF;"))
    d.line([(400, y + 370), (400, y + 420)], wire_style())

    # the card
    cx, cw = 560, 900
    d.box(cx, y - 10, cw, 460, "", box_style(GRY, 14, "dashed=1;verticalAlign=top;"))
    d.text(cx + 15, y - 5, cw - 30, 30, "<b>sb_card</b> (1.lib/audio/sb): the ports decoded; "
           "a store waits while the OPL3 is busy (IOCHRDY)", 15)
    d.line([(500, y + 55), (cx, y + 55)], wire_style())
    bx = cx + 20
    d.box(bx, y + 35, 280, 120, "<b>sb_fm</b>: 220..223, 228, 229, 388..38B<br>part 11's "
          "small OPL3 (opl3.CHILI),<br>a step every 4th clock;<br>a data write held until"
          "<br>the chip is between sweeps", box_style(YEL, 13))
    d.box(bx, y + 175, 280, 120, "<b>sb_dsp</b>: 226, 22A, 22C, 22E<br>DSP 3.02: reset, E1, "
          "40, 48,<br>14, 1C, 90, 91, D0..DA;<br>a 4-byte FIFO, the DAC", box_style(YEL, 13))
    d.box(bx, y + 345, 280, 90, "<b>isa_dma</b>: 02, 03, 08..0F, 83<br>the 8237's channel 1:"
          "<br>address, count, auto-init", box_style(YEL, 13))
    d.line([(bx + 140, y + 345), (bx + 140, y + 295)], wire_style(), "DACK, byte")
    d.line([(500, y + 330), (530, y + 330), (530, y + 390), (bx, y + 390)], wire_style(),
           "reads")
    mx = bx + 340
    d.box(mx, y + 35, 260, 260, "<b>sb_mixer</b>: 224, 225<br>the CT1345:<br>master, voice, "
          "FM<br>3 bits a side, -46..0 dB;<br>0E bit 1: stereo<br><br>(FM g<sub>fm</sub> + PCM "
          "g<sub>v</sub>) / 256<br>+ PC speaker,<br>× g<sub>m</sub> / 256,<br>clipped to ±32 767",
          box_style(YEL, 13))
    d.line([(bx + 280, y + 95), (mx, y + 95)], wire_style(), "A, B")
    d.line([(bx + 280, y + 235), (mx, y + 235)], wire_style(), "PCM L, R")
    d.box(mx, y + 345, 260, 90, "<b>port 20</b>: IRQ 5 (the 8259's IRR)<br><b>port 80</b>: "
          "the POST code,<br>the firmware's marks", box_style(YEL, 13))
    d.line([(bx + 280, y + 270), (mx - 20, y + 270), (mx - 20, y + 390), (mx, y + 390)],
           wire_style(), "IRQ")
    ox = mx + 300
    d.box(ox, y + 35, 200, 110, "<b>i2s_audio</b><br>BCLK_HALF 34:<br>a frame every 2176 "
          "clocks", box_style(LAV, 13))
    d.line([(mx + 260, y + 90), (ox, y + 90)], wire_style(), "L, R")
    d.box(ox, y + 185, 200, 90, "<b>MAX98357A</b><br>49 632 Hz", box_style(DARK, 13,
          "fontColor=#FFFFFF;"))
    d.line([(ox + 100, y + 145), (ox + 100, y + 185)], wire_style())
    d.box(ox, y + 345, 200, 90, "<b>synth_audio</b><br>eduSOC's beeps:<br>the PC speaker",
          box_style(BLU, 13))
    d.line([(ox, y + 390), (mx + 280, y + 390), (mx + 280, y + 200), (mx + 260, y + 200)],
           wire_style())

    # the bench
    d.box(40, 620, 1420, 110, "", box_style(GRY, 14, "dashed=1;verticalAlign=top;"))
    d.text(55, 625, 1390, 30, "<b>tb_lab_19_8</b>: the whole SoC and its firmware, in "
           "Verilator", 16)
    d.text(55, 655, 1390, 65, "the OPL3's bus into Nuked-OPL3: every sample, all four "
           "outputs, exact · the CPU's OPL3 writes against sb_player_ref.py's, in order and on "
           "time · each DMA byte is FX.RAW's, each DAC byte 256 − TC µs apart · each I2S frame "
           "the bench's own CT1345 mix, and the pins carry it", 14)
    d.box(40, 760, 1420, 90, "<b>Why the window.</b> The chip takes a register write between "
          "two samples in Nuked-OPL3, the golden model. The card holds a data write until the "
          "sweep is over: a store waits at most 7 µs, the bus held as an ISA card holds "
          "IOCHRDY. A status bit would not do: the AdLib test wants bits 4..0 of the status "
          "at 0", box_style(ORA, 13, "align=left;spacingLeft=10;"))
    d.save(OUT)


def clock():
    """Part 10: the OPL3 on the chip's own clock: two clock domains, what crosses."""
    d = Drawing("lab19-clock", 1500, 860)
    d.banner("lab_19_10: the OPL3 at the YMF262's own rate",
             "two clocks with no relation: 108 MHz for the PC and the card, 28.63636 MHz for "
             "the OPL3 and the I2S")

    # the clock chip
    y = 115
    d.box(560, y, 380, 80, "<b>MS5351M</b>, the board's clock chip<br>25 MHz × (35 + 28/55) "
          "÷ 31 = 28.63636 MHz", box_style(DARK, 14, "fontColor=#FFFFFF;"))
    d.line([(940, y + 40), (1230, y + 40), (1230, 225)], wire_style("#D79B00", 3),
           "CLK0, pin 10: clk_opl")

    # the two domains
    top, h = 225, 440
    d.box(30, top, 560, h, "", box_style(YEL, 14, "dashed=1;opacity=35;arcSize=4;"))
    d.text(50, top + 5, 520, 30, "<b>clk: 108 MHz</b> (the PC, the card)", 17)
    d.box(910, top, 560, h, "", box_style(ORA, 14, "dashed=1;opacity=35;arcSize=4;"))
    d.text(930, top + 5, 520, 30, "<b>clk_opl: 28.63636 MHz</b> (the chip, the sound)", 17)
    d.text(600, top + 5, 300, 30, "<b>the crossing</b>", 17, "center", PURPLE)

    # left: the card
    d.box(50, 275, 190, 90, "<b>eduBOS5</b><br>sb_player.c", box_style(YEL, 14))
    d.box(320, 275, 250, 90, "<b>sb_card</b>, the ports<br>a write is posted: no wait<br>a "
          "status read waits for them", box_style(YEL, 13))
    d.line([(240, 320), (320, 320)], wire_style(), "ports")
    d.box(320, 460, 250, 100, "<b>sb_mixer</b><br>FM + effect + beeps,<br>once for each OPL3 "
          "sample", box_style(YEL, 13))
    d.box(50, 460, 190, 100, "<b>sb_dsp, isa_dma</b><br>the effects;<br><b>synth_audio</b>, "
          "the beeps", box_style(YEL, 13))
    d.line([(240, 510), (320, 510)], wire_style())

    # right: the sound
    d.box(930, 275, 330, 130, "<b>OPL3</b> (sb_fm: part 11's chip)<br>a step every 2nd "
          "clock, 288 a sample:<br>14.31818 MHz / 288<br><b>= 49 715.9 Hz</b>",
          box_style(BLU, 14))
    d.box(930, 540, 330, 90, "<b>i2s_exact</b><br>18 clocks a BCLK, 576 a frame:<br>one frame, "
          "one sample", box_style(LAV, 14))
    d.box(1310, 540, 140, 90, "<b>MAX98357A</b><br>speaker", box_style(DARK, 13,
          "fontColor=#FFFFFF;"))
    d.line([(1260, 585), (1310, 585)], wire_style())

    # the crossings
    def fifo(yy, text, right):
        d.box(640, yy, 220, 50, text, box_style(GRN, 13))
        ya = yy + 25
        if right:
            d.line([(570, ya), (640, ya)], wire_style(PURPLE, 3))
            d.line([(860, ya), (930, ya)], wire_style(PURPLE, 3))
        else:
            d.line([(930, ya), (860, ya)], wire_style(PURPLE, 3))
            d.line([(640, ya), (570, ya)], wire_style(PURPLE, 3))

    fifo(270, "<b>async FIFO</b>, 16 deep<br>register writes", True)
    d.box(640, 330, 220, 42, "<b>2 flops each</b>: timer flags", box_style(GRN, 13))
    d.line([(930, 351), (860, 351)], wire_style(PURPLE, 3))
    d.line([(640, 351), (570, 351)], wire_style(PURPLE, 3))
    d.box(640, 460, 220, 50, "<b>async FIFO</b>, 4 deep<br>samples A, B: <b>the tick</b>",
          box_style(GRN, 13))
    d.line([(1000, 405), (1000, 485), (860, 485)], wire_style(PURPLE, 3))
    d.line([(640, 485), (570, 485)], wire_style(PURPLE, 3))
    d.box(640, 560, 220, 50, "<b>async FIFO</b>, 4 deep<br>the mix, L and R", box_style(GRN, 13))
    d.line([(445, 560), (445, 585), (640, 585)], wire_style(PURPLE, 3))
    d.line([(860, 585), (930, 585)], wire_style(PURPLE, 3))

    d.box(50, 590, 340, 60, "<b>opl_clk_mon</b>: counts clk_opl for 16 ms.<br>Missing or wrong: "
          "the sound stays in reset", box_style(YEL, 13))

    d.box(30, 690, 1440, 150, "<b>Why gray pointers.</b> A FIFO's pointer crosses to the other "
          "clock, which may sample it while it changes. In binary, 7 → 8 changes four bits at "
          "once (0111 → 1000), and the other side may catch any mix of them. In gray code one "
          "bit changes a step (0100 → 1100): it sees the old value or the new one, and both are "
          "safe.<br><br><b>Who sets the pace.</b> Not a counter at 108 MHz: the OPL3's sample. "
          "Its arrival starts the mix, and the mix comes back before the I2S needs it. No rate "
          "drifts against another, so no FIFO ever fills up or runs dry",
          box_style(GRY, 14, "align=left;spacingLeft=12;spacingRight=12;arcSize=4;"))
    d.save(OUT)


def dsp():
    """Part 8: the sampled channel: the 8237, the DSP's FIFO and DAC, the rate, auto-init."""
    d = Drawing("lab19-dsp", 1500, 760)
    d.banner("lab_19_8: the sampled channel",
             "the SDRAM to the DAC: the 8237 brings bytes, the DSP plays one every "
             "256 − TC µs; an IRQ at each block's end")

    y = 140
    d.box(40, y, 220, 110, "<b>SDRAM</b><br>FX.RAW: 8-bit,<br>unsigned, 22 050 Hz",
          box_style(DARK, 13, "fontColor=#FFFFFF;"))
    d.box(320, y, 260, 110, "<b>isa_dma</b> (8237, ch 1)<br>address, count + 1 bytes;<br>"
          "auto-init: again", box_style(YEL, 13))
    d.box(640, y, 220, 110, "<b>FIFO</b><br>4 bytes<br>DRQ while not full", box_style(YEL, 13))
    d.box(920, y, 240, 110, "<b>the DAC</b><br>a byte every 256 − TC µs;<br>stereo: L, R, L, "
          "R", box_style(YEL, 13))
    d.box(1220, y, 240, 110, "<b>the mix</b><br>(byte − 128) × 256<br>when the speaker "
          "is on (D1)", box_style(GRN, 13))
    d.line([(260, y + 55), (320, y + 55)], wire_style(), "read")
    d.line([(580, y + 55), (640, y + 55)], wire_style(), "DACK")
    d.line([(860, y + 55), (920, y + 55)], wire_style(), "pop")
    d.line([(1160, y + 55), (1220, y + 55)], wire_style())

    # the rate
    ry = 300
    d.text(40, ry, 1420, 30, "<b>The rate</b>: the time constant, command 40", 16)
    d.box(40, ry + 35, 700, 90, "TC = 256 − 1 000 000 / (channels × rate)<br>22 050 Hz mono: "
          "TC = 211, a byte every 45 µs (22 222 Hz)<br>stereo, 11 025 Hz a side: TC = 211 too, 45 µs a byte, "
          "L then R", box_style(YEL, 14, "align=left;spacingLeft=10;"))
    d.box(760, ry + 35, 700, 90, "the DAC's rate is not the I2S rate: each frame (49 632 Hz) "
          "takes the DAC's byte as it is then, a sample-and-hold. "
          "A byte stays for 2.2 frames at 22 kHz", box_style(LAV, 14, "align=left;spacingLeft=10;"))

    # auto-init timeline
    ty = 470
    d.text(40, ty, 1420, 30, "<b>Auto-init</b> (1C): the 8237 counts 2 blocks and starts "
           "over; the DSP raises IRQ 5 after each block (48)", 16)
    bw = 320
    for i, (lbl, c) in enumerate((("block 1", GRN), ("block 2", BLU), ("block 1 again", GRN),
                                  ("block 2: DA, the last", BLU))):
        d.box(40 + i * (bw + 30), ty + 40, bw, 50, f"<b>{lbl}</b>", box_style(c, 13))
        x = 40 + i * (bw + 30) + bw + 15
        d.line([(x, ty + 30), (x, ty + 110)], f"endArrow=none;html=1;strokeWidth=3;"
               f"strokeColor={PURPLE};")
        d.text(x - 60, ty + 110, 120, 24, "<b>IRQ 5</b>", 13, "center", PURPLE)
    d.box(40, ty + 150, 1420, 90, "At each IRQ the firmware reads 22E, the answer. "
          "A long sound refills the half just played (double buffering); <b>DA</b> makes the "
          "block playing the last. sb_player.c plays FX.RAW as two blocks: DA at the first "
          "IRQ, the speaker off (D3) at the second. Single-cycle (14): one block, one IRQ. "
          "High-speed (90, 91): no commands until its end, or a reset",
          box_style(ORA, 13, "align=left;spacingLeft=10;"))
    d.save(OUT)


def tetris():
    """Part 9: TetriSaraj on the card: the superloop, the music path, the effects path, the mix."""
    d = Drawing("lab19-tetris", 1500, 1020)
    d.banner("Part 9: TetriSaraj with a Sound Blaster",
             "lab 8's game, bare metal: FM music a note at a time, recorded effects by DMA, "
             "the CT1345 mixes them")

    # the superloop
    y = 120
    d.text(40, y, 1420, 30, "<b>The superloop</b> (tetris_sb.c): nothing waits; "
           "sound_feed() only writes when a note is due", 18)
    steps = (("frame_poll", "draw, then the<br>game's step", YEL), ("console_poll", "keys", BLU),
             ("buttons_poll", "S1, S2", BLU), ("pad_poll", "the DS2", BLU),
             ("sound_feed", "a note due?<br>an effect over?", GRN))
    for i, (name, sub, c) in enumerate(steps):
        x = 40 + i * 290
        d.box(x, y + 40, 240, 80, f"<b>{name}()</b><br>{sub}", box_style(c, 16))
        if i:
            d.line([(x - 50, y + 80), (x, y + 80)], wire_style())
    d.line([(1400, y + 120), (1400, y + 145), (160, y + 145), (160, y + 120)],
           wire_style(PURPLE, 3), "and round again")

    # the music
    my = 320
    d.text(40, my, 900, 30, "<b>Music</b>: lab 8's song, FM, a note at a time", 18,
           color="#B85450")
    d.box(40, my + 40, 250, 120, "<b>scores.h</b><br>the song's notes,<br>from its .mid file"
          "<br>(lab 8's table)", box_style(BLU, 15))
    d.box(340, my + 40, 300, 120, "<b>music_poll()</b><br>a note's time come: A0, B0,<br>"
          "the key on; 5 ms before<br>its end: the key off", box_style(YEL, 15))
    d.box(690, my + 40, 300, 120, "<b>OPL3</b> (sb_fm), channels 0, 1<br>a GENMIDI.OP2 "
          "instrument:<br>accordion, clarinet, violin", box_style(YEL, 15))
    d.line([(290, my + 100), (340, my + 100)], wire_style())
    d.line([(640, my + 100), (690, my + 100)], wire_style(), "4 to 6<br>writes")

    # the effects
    ey = 520
    d.text(40, ey, 900, 30, "<b>Effects</b>: recordings from the microSD card, by DMA", 18,
           color="#B85450")
    events = (("a game starts", "START"), ("a piece lands", "LOCK"), ("a column clears", "LINE"),
              ("a new level", "LEVEL"), ("a life is lost", "OVER"))
    for i, (ev, f) in enumerate(events):
        d.box(40, ey + 40 + i * 52, 250, 44, f"{ev}: <b>{f}.RAW</b>",
              box_style(ORA, 15, "align=left;spacingLeft=10;"))
    d.box(340, ey + 40, 300, 252, "<b>sound_play()</b><br><br>the 8237 masked: the effect "
          "playing stops<br>DSP 14: a block of n bytes<br>the 8237: its page, address, "
          "count<br>unmasked: the bytes flow<br>FM down (mixer 26)", box_style(YEL, 15))
    d.line([(290, ey + 166), (340, ey + 166)], wire_style())
    d.box(690, ey + 40, 300, 110, "<b>SDRAM</b>, a 64 KB page each<br>8-bit, 22 050 Hz,<br>"
          "loaded at the start", box_style(DARK, 15, "fontColor=#FFFFFF;"))
    d.box(690, ey + 182, 300, 110, "<b>DSP</b> (sb_dsp)<br>a byte every 45 µs;<br>IRQ 5 at "
          "the end: FM up", box_style(YEL, 15))
    d.line([(640, ey + 95), (690, ey + 95)], wire_style(), "program")
    d.line([(840, ey + 150), (840, ey + 182)], wire_style(), "DMA")

    # the mix and out
    xx = 1060
    d.box(xx, my + 40, 400, 380, "<b>CT1345 mixer</b><br><br>FM: −4 dB<br>"
          "<span style=\"color:#B85450\"><b>−11 dB while an effect plays</b></span><br>"
          "(the music ducks under it)<br><br>voice (the effects): 0 dB<br>master: 0 dB"
          "<br><br>clipped to ±32 767", box_style(GRN, 17))
    d.line([(990, my + 100), (xx, my + 100)], wire_style(), "A, B")
    d.line([(990, ey + 237), (1030, ey + 237), (1030, my + 360), (xx, my + 360)],
           wire_style(), "PCM")
    d.box(xx, my + 450, 400, 80, "<b>I2S</b>, 49 632 Hz → MAX98357A<br>→ the speaker",
          box_style(LAV, 17))
    d.line([(xx + 200, my + 420), (xx + 200, my + 450)], wire_style())

    # the cost
    cy = 880
    d.box(40, cy, 1420, 130, "<b>The CPU's part.</b> Lab 8 computes every sample: 359 clocks, "
          "24 107 times a second, <b>8 % of the CPU</b>. Here the card makes them all: "
          "the CPU writes a few registers when a note starts or ends, a few ports when an "
          "effect starts. <b>No sample is the CPU's</b>; an OPL3 write waits at most 6.1 µs "
          "for the chip's window, all the waits together <b>0.26 % of the CPU</b>",
          box_style(ORA, 17, "align=left;spacingLeft=12;"))
    d.save(OUT)


def small():
    """Part 11: the small OPL3; its blocks, one slot's 4 steps, a sample's sweep."""
    d = Drawing("lab19-small", 1500, 1060)
    d.banner("lab_19_11: the small OPL3",
             "part 7's chip, folded: the state in block RAM, one adder for the attenuation, "
             "one for the mix; the same samples")

    # the blocks
    y = 130
    d.text(40, y - 5, 1400, 26, "<b>The chip</b>: part 7's bus, chip-wide registers and "
           "timers; the rest new", 15)
    y += 40
    d.box(40, y, 190, 80, "<b>opl3_host_if</b><br>opl3_regs, opl3_timers<br>(part 2)",
          box_style(YEL, 13))
    d.box(290, y, 250, 80, "<b>opl3s_regs</b>: 20..F5, A0..C8<br>one block RAM, 4 bytes "
          "a word;<br>the keys, NTS in flops", box_style(YEL, 13))
    d.box(600, y, 330, 170, "<b>opl3s_op</b>: one datapath, 4 steps a slot<br>"
          "- state RAM, one block RAM: phase, envelope;<br>&nbsp;&nbsp;the last two outputs "
          "(feedback, late side)<br>- one 15-bit adder: the attenuation<br>- one table port: "
          "log-sine, then 2<sup>x</sup><br>- one multiplier (DSP): the phase step",
          box_style(YEL, 13, "align=left;spacingLeft=10;"))
    d.box(990, y, 220, 170, "<b>opl3s_mix</b><br>a ring of 4 sums,<br>one 20-bit adder:<br>"
          "A, B, C, D<br>a step each", box_style(YEL, 13))
    d.box(1270, y, 190, 170, "<b>A, B, C, D</b><br>16 bits each,<br>after slot 37",
          box_style(GRN, 13))
    d.line([(230, y + 40), (290, y + 40)], wire_style())
    d.line([(540, y + 40), (600, y + 40)], wire_style(), "a word a step")
    d.line([(930, y + 85), (990, y + 85)], wire_style(), "out, last")
    d.line([(1210, y + 85), (1270, y + 85)], wire_style())
    d.box(40, y + 110, 500, 60, "<b>the sweep</b>: sample_en, then 38 slots of 4 steps; "
          "slot s: R reads op s, C computes s - 1, M mixes s - 2", box_style(ORA, 13))

    # one slot
    sy = 420
    d.text(40, sy - 10, 1400, 26, "<b>One operator</b>, three slots: R its reads, C its sums "
           "and tables, M the mix. Each unit takes one step a slot", 15)
    sy += 30
    steps = ["step 0", "step 1", "step 2", "step 3"]
    rows = [
        ("R", BLU, ["read: the operator's word,<br>its state",
                    "read: channel X, the feedback;<br>take the word, the state",
                    "read: channel Y; env rate, KSL;<br>f, MULT; att = level + TL",
                    "read: E0; env step; f × M (DSP);<br>the phase, FM; att + KSL"]),
        ("C", YEL, ["env level, new phase;<br>att + tremolo; read log-sine",
                    "write the state;<br>att + log-sine",
                    "read 2<sup>x</sup>; read the<br>output a sample ago",
                    "the output: 2<sup>-att</sup>,<br>its sign"]),
        ("M", GRN, ["add to A", "add to B", "add to C;<br>"
                    "write this output and the last", "add to D"]),
    ]
    cw = 330
    for i, s in enumerate(steps):
        d.text(120 + i * cw, sy, cw - 10, 24, f"<b>{s}</b>", 14, "center")
    for r, (name, c, cells) in enumerate(rows):
        yy = sy + 30 + r * 80
        d.box(40, yy, 70, 70, f"<b>{name}</b>", box_style(c, 16))
        for i, t in enumerate(cells):
            d.box(120 + i * cw, yy, cw - 10, 70, t, box_style(c, 13, "shadow=0;"))

    # a sample
    ty = sy + 300
    d.text(40, ty - 10, 1400, 26, "<b>A sample</b>, 544 steps in part 8: the sweep in the "
           "first 152; host writes go in after it", 15)
    ty += 25
    x0, sw = 40, 36
    for s in range(38):
        c = BLU if s < 36 else GRY
        d.box(x0 + s * sw, ty, sw - 4, 40, f"{s}", box_style(c, 11, "shadow=0;arcSize=20;"))
    d.box(40, ty + 60, 1360, 70, "<b>Why 4 steps, not more</b>: Nuked-OPL3 takes each write "
          "between two samples. Part 8's card starts a data write only in the 380 steps after "
          "the chip's sample, so the sweep must end within 544 - 380 steps. A longer sweep needs "
          "a write log and a sample of delay: part 12",
          box_style(ORA, 13, "align=left;spacingLeft=10;"))
    d.save(OUT)


def smallest():
    """Part 12: the smallest OPL3; the byte datapath, one slot's 51 steps, a frame."""
    d = Drawing("lab19-smallest", 1500, 1120)
    d.banner("lab_19_12: the smallest OPL3",
             "part 11's math, a byte a clock: one 8-bit adder, its operands in LUT RAM, "
             "a step table says which; the same samples, a sample later")

    # the datapath
    y = 130
    d.text(40, y - 5, 1400, 26, "<b>The datapath</b>: every wide sum goes through one "
           "8-bit adder, low byte first; the carry waits in a flop", 15)
    y += 40
    d.box(40, y, 260, 150, "<b>step table</b><br>LUT ROM, 64 × 35<br>"
          "a word a clock:<br>read, write, TMP address,<br>A, B, carry, DSP, ROM",
          box_style(ORA, 13))
    d.box(380, y, 220, 70, "<b>TMP</b>: LUT RAM, 16 × 8<br>the scratch bytes", box_style(YEL, 13))
    d.box(380, y + 80, 220, 70, "<b>MIX</b>: LUT RAM, 16 × 8<br>A, B, C, D: 3 bytes each",
          box_style(YEL, 13))
    d.box(680, y, 200, 150, "<b>A + B + carry</b><br>8 bits<br><br>B inverted:<br>a subtraction",
          box_style(YEL, 14))
    d.box(380, y + 190, 500, 100, "<b>the byte bus (B)</b>: the block RAM's byte, TMP, "
          "the DSP's product bytes P0..P3, the operator's fields (F-number, phase, level × 8, "
          "TL × 32, KSL × 8, tremolo), the table ROM, the decay step",
          box_style(BLU, 13, "align=left;spacingLeft=10;"))
    d.box(1030, y, 210, 120, "<b>DSP</b>: A × B<br>A: 18 bits, a byte a step<br>"
          "B: 1 &lt;&lt; e, or MULT × 2 &lt;&lt; e<br>the one shifter", box_style(LAV, 13))
    d.box(1030, y + 150, 210, 140, "<b>block RAM</b>, 2048 × 8<br>the host's registers;<br>"
          "16 state bytes an operator:<br>level, phase acc,<br>the last two outputs",
          box_style(BLU, 13))
    d.box(1290, y + 150, 170, 140, "<b>A, B, C, D</b><br>MIX's sums,<br>clamped to 16 bits,"
          "<br>after the tail", box_style(GRN, 13))
    d.line([(300, y + 35), (380, y + 35)], wire_style(), "address")
    d.line([(600, y + 35), (680, y + 35)], wire_style(), "A")
    d.line([(600, y + 115), (680, y + 115)], wire_style(), "A")
    d.line([(780, y + 190), (780, y + 150)], wire_style(), "B")
    d.line([(780, y), (780, y - 15), (490, y - 15), (490, y)], wire_style(PURPLE), "the sum")
    d.line([(880, y + 40), (1030, y + 40)], wire_style(PURPLE), "the sum: A, a byte")
    d.line([(880, y + 130), (1000, y + 130), (1000, y + 175), (1030, y + 175)],
           wire_style(PURPLE))
    d.text(885, y + 108, 60, 20, "state", 12)
    d.line([(1030, y + 90), (950, y + 90), (950, y + 215), (880, y + 215)], wire_style())
    d.text(885, y + 162, 64, 20, "P0..P3", 12)
    d.line([(1030, y + 265), (880, y + 265)], wire_style(), "a byte")
    d.line([(380, y + 125), (350, y + 125), (350, y + 315), (1375, y + 315), (1375, y + 290)],
           wire_style(GRN[1], 2, True), "the tail: the sums out")

    # one slot
    sy = 520
    d.text(40, sy - 10, 1400, 26, "<b>One slot</b>, 51 steps: the mix of the operator "
           "before, while this one's registers come in; then its sums", 15)
    sy += 30
    spans = [
        (0, 12, "mix of the op before<br>4 sums × 3 bytes;<br>read its registers", GRN),
        (12, 14, "f ± vib<br>to DSP", YEL),
        (14, 20, "last out;<br>phase step<br>from DSP", YEL),
        (20, 22, "feed-<br>back", YEL),
        (22, 26, "acc + step<br>4 bytes", YEL),
        (26, 30, "FM;<br>phase", YEL),
        (30, 36, "att = level × 8;<br>new level:<br>attack, decay", YEL),
        (36, 44, "att + TL + KSL<br>+ tremolo<br>+ log-sine", YEL),
        (44, 48, "2<sup>x</sup> to DSP,<br>>> shift", LAV),
        (48, 51, "out,<br>sign", GRN),
    ]
    x0, sw = 40, 27
    for a, b, t, c in spans:
        d.box(x0 + a * sw, sy, (b - a) * sw - 3, 110, t, box_style(c, 11, "shadow=0;"))
        d.text(x0 + a * sw, sy + 112, 40, 20, f"{a}", 11)
    d.text(x0 + 51 * sw - 10, sy + 112, 40, 20, "51", 11)

    # a frame
    ty = sy + 170
    d.text(40, ty - 10, 1400, 26, "<b>A frame</b>, 2176 clocks at 108 MHz: the log, then "
           "36 slots and a tail; host writes wait in the log", 15)
    ty += 25
    d.box(40, ty, 70, 40, "log", box_style(ORA, 11, "shadow=0;arcSize=20;"))
    sw = 33
    for s in range(37):
        c = BLU if s < 36 else GRY
        d.box(115 + s * sw, ty, sw - 3, 40, f"{s}" if s < 36 else "tail",
              box_style(c, 10, "shadow=0;arcSize=20;"))
    d.box(115 + 37 * sw, ty, 1400 - 37 * sw - 75, 40, "idle", box_style(GRY, 11, "shadow=0;"))
    d.box(40, ty + 60, 1400, 90, "<b>The write log</b>: the sweep takes most of the sample, "
          "so a host write can't go in when it comes. It waits in LUT RAM, 64 deep, and goes into "
          "the registers at the next frame's start, a write a clock. The sample that hears it "
          "comes out a frame later: one sample of delay, a new contract with the host",
          box_style(ORA, 13, "align=left;spacingLeft=10;"))
    d.save(OUT)


if __name__ == "__main__":
    port()
    host()
    phase()
    tables()
    envelope()
    operator()
    mix()
    soc()
    dsp()
    tetris()
    clock()
    small()
    smallest()
    print(f"draw-lab19.py: {OUT}/lab19-port.drawio, lab19-host.drawio, lab19-phase.drawio, "
          "lab19-tables.drawio, lab19-envelope.drawio, lab19-operator.drawio, lab19-mix.drawio, "
          "lab19-soc.drawio, lab19-dsp.drawio, lab19-tetris.drawio, "
          "lab19-clock.drawio, lab19-small.drawio, lab19-smallest.drawio")
