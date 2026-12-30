#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawing of lab 8's bonus, as a draw.io file (lab8-femtorv.drawio):
# eduBOS5 and FemtoRV in the same SoC, their ports, and the clocks each
# instruction takes.
#
#   python3 0.doc/draw-femtorv.py [out_dir]
#
# out_dir: default 0.doc. Then export it to PNG with draw.io
# (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # software
BLU = ("#DAE8FC", "#6C8EBF")  # hardware
GRN = ("#D5E8D4", "#82B366")  # memories
LAV = ("#E1D5E7", "#9673A6")  # our wrapper
ORA = ("#FAD7AC", "#D79B00")  # the cores
GRY = ("#F5F5F5", "#666666")
PURPLE = "#9033D6"
EDU = "#6C8EBF"  # eduBOS5's bars
FEM = "#D79B00"  # FemtoRV's bars

# Clocks an instruction in eduSOC: eduBOS5's 3-state from its README
# (2.rtl/2.eduBOS5), FemtoRV's from its state machine (FETCH, WAIT,
# EXECUTE, then a wait for the memory or the divider)
CPI = [  # instruction, eduBOS5, FemtoRV
    ("add, sub, xor ...", 3, 3),
    ("jump, branch taken", 4, 3),
    ("lw from DMEM", 6, 4),
    ("sw to DMEM", 3, 4),
    ("mul", 6, 3),
]

# measured, eduBOS5 then FemtoRV: Gowin EDA's Fmax of clk (MHz), the clocks a
# sound sample takes (synth_clocks), and that time at each one's Fmax (us)
FMAX = (109.7, 72.5)
SAMPLE = (352.9, 304.6)
TIME = tuple(f"{c / f:.1f}" for c, f in zip(SAMPLE, FMAX))


def box_style(c, fs=16, extra=""):
    return (f"rounded=1;arcSize=10;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=2;shadow=1;fontSize={fs};{FONT}{extra}")


def bar_style(color):
    return (f"rounded=0;whiteSpace=wrap;html=1;fillColor={color};strokeColor=none;"
            f"fontColor=#FFFFFF;fontSize=15;fontStyle=1;align=right;spacingRight=6;{FONT}")


def text_style(fs=16, align="left", color="#000000", extra=""):
    return (f"text;html=1;whiteSpace=wrap;strokeColor=none;fillColor=none;{FONT}"
            f"fontSize={fs};align={align};verticalAlign=middle;fontColor={color};{extra}")


def wire_style(color="#000000", width=2, extra=""):
    return (f"endArrow=classic;endFill=1;startArrow=classic;startFill=1;html=1;rounded=0;"
            f"strokeWidth={width};strokeColor={color};fontSize=14;{FONT}"
            f"labelBackgroundColor=#FFFFFF;{extra}")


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



def memories(d, x, y, labels):
    """The memories and the fabric, a column; their left edges' centres."""
    ends = []
    for k, (name, sub) in enumerate(labels):
        c = BLU if name == "the fabric" else GRN
        d.box(x, y + k * 74, 250, 58, f"<b>{name}</b>: {sub}", box_style(c, 15))
        ends.append((x, y + k * 74 + 29))
    return ends


def femtorv():
    d = Drawing("lab8-femtorv", 1500, 990)
    d.banner("Bonus: one game, two CPUs",
             "The same tetris.bin in the same SoC: only the core changes")

    # eduBOS5: a fetch port and a data port
    d.text(40, 110, 680, 30, "<b>eduBOS5</b>, ours: soc_cpu.EDUBOS5.sv", 19)
    d.box(40, 150, 230, 270, "<b>eduBOS5</b><br>RV32IM, Zicntr<br>3-state<br><br>"
          "a fetch port<br>a data port", box_style(ORA, 16))
    ends = memories(d, 470, 150, [("IMEM port A", "fetches"), ("IMEM port B", "loads"),
                                  ("DMEM port A", "loads, stores"),
                                  ("the fabric", "CSR, video ...")])
    d.line([(270, ends[0][1]), ends[0]], wire_style(), "fetch")
    d.line([(270, ends[2][1]), (380, ends[2][1])], wire_style(extra="startArrow=classic;"
                                                             "endArrow=none;"), "data")
    d.line([(380, ends[1][1]), (380, ends[3][1])], wire_style(extra="startArrow=none;"
                                                             "endArrow=none;"))
    for e in ends[1:]:
        d.line([(380, e[1]), e], wire_style(extra="startArrow=none;"))

    # FemtoRV: one port, and our wrapper
    d.text(780, 110, 680, 30, "<b>FemtoRV32 electron</b>, Bruno Levy's: soc_cpu.FEMTORV.sv", 19)
    d.box(780, 150, 200, 270, "<b>FemtoRV</b><br>RV32IM, rdcycle<br>a state machine<br><br>"
          "one port", box_style(ORA, 16))
    d.box(1010, 150, 180, 270, "<b>by address</b><br><br>a one-clock strobe, held as vld "
          "until rdy", box_style(LAV, 15))
    d.line([(980, 285), (1010, 285)], wire_style())
    ends = memories(d, 1230, 150, [("IMEM port A", "fetches, loads"),
                                   ("DMEM port A", "loads, stores"),
                                   ("the fabric", "CSR, video ...")])
    for e in ends:
        d.line([(1190, e[1]), e], wire_style())
    d.text(1230, 372, 250, 50, "IMEM port B: the UART loader, in both", 14, "left", "#444444")

    # the clocks an instruction takes, as bars
    top = 460
    d.text(40, top, 1420, 34, "<b>Clocks an instruction</b> in eduSOC: "
           "<span style=\"color:#6C8EBF\"><b>eduBOS5</b></span> and "
           "<span style=\"color:#D79B00\"><b>FemtoRV</b></span>", 19)
    unit = 70  # pixels a clock
    for k, (name, e, f) in enumerate(CPI):
        y = top + 50 + k * 72
        d.text(40, y, 260, 60, name, 16, "right")
        d.box(320, y + 2, e * unit, 26, f"{e}", bar_style(EDU))
        d.box(320, y + 32, f * unit, 26, f"{f}", bar_style(FEM))
    d.text(40, top + 50 + len(CPI) * 72, 760, 30, "div, rem: 37 and 36", 16, "left", "#444444")

    # the price: the clock each makes, and the time a sound sample takes
    x = 820
    d.box(x, top + 60, 640, 120,
          "<b>FemtoRV takes fewer clocks.</b> A one-clock multiply, no refetch after a jump, "
          "a load in 4. The synth of this lab: " f"<b>{SAMPLE[1]}</b> clocks a sound sample, "
          f"eduBOS5 <b>{SAMPLE[0]}</b>.", box_style(ORA, 16, "align=left;spacing=10;"))
    d.box(x, top + 210, 640, 120,
          "<b>eduBOS5 takes a faster clock.</b> Its fetch and register file have two clocks "
          f"to settle: <b>{FMAX[0]} MHz</b>. FemtoRV's multiply runs from the register file "
          f"through a DSP and back in one clock: <b>{FMAX[1]} MHz</b>.",
          box_style(BLU, 16, "align=left;spacing=10;"))
    d.text(x, top + 350, 640, 50, f"A sample at each one's Fmax: eduBOS5 <b>{TIME[0]} µs</b>, "
           f"FemtoRV <b>{TIME[1]} µs</b>", 17, "center")
    d.save(OUT)


femtorv()
