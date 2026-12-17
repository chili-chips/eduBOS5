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
          "f = F-number ± vib<br>(− at steps 5, 6, 7)<br><br>"
          "base = (f &lt;&lt; block) &gt;&gt; 1", box_style(YEL, 15))
    d.box(700, 130, 300, 410, "<b>p1</b><br><br>MULT_X2:<br>1, 2, 4, 6 .. 20,<br>20, 24, 24, 30, 30"
          "<br><br>step = base × MULT_X2 / 2<br><br>17 × 5 bits,<br>"
          "upstream: 19 × 5, one DSP", box_style(YEL, 15))
    d.box(1040, 130, 420, 270, "<b>p2</b><br><br>acc = <i>acc</i> + step<br>"
          "a key-on: acc = 0 + step, as Nuked<br>(upstream: 0, one step short)<br><br>"
          "phase = acc[18:9]: 1024 steps a turn", box_style(YEL, 15))
    d.box(1040, 430, 420, 110, "<b>acc_ram</b>: 64 × 19 bits<br>one accumulator per operator<br>"
          "read at p0, written at p2", box_style(YEL, 14))
    d.line([(270, 205), (330, 205)], wire_style())
    d.line([(270, 355), (330, 355)], wire_style())
    d.line([(270, 485), (330, 485)], wire_style())
    d.line([(660, 335), (700, 335)], wire_style(), "base")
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


if __name__ == "__main__":
    port()
    host()
    phase()
    print(f"draw-lab19.py: {OUT}/lab19-port.drawio, lab19-host.drawio, lab19-phase.drawio")
