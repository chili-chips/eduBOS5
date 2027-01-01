#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
#
# The drawing of lab 7's bonus, as a draw.io file (lab7-fast-path.drawio):
# the path from the FPGA to the PC, the stream's packet, bursts and gaps.
#
#   python3 0.doc/draw-lab7.py [out_dir]
#
# out_dir: default 0.doc. Then export it to PNG with draw.io
# (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # logic
BLU = ("#DAE8FC", "#6C8EBF")  # hardware
GRN = ("#D5E8D4", "#82B366")  # outputs
LAV = ("#E1D5E7", "#9673A6")
GRY = ("#F5F5F5", "#666666")  # spare
ORA = ("#FAD7AC", "#D79B00")  # the PLL, as in lab 7
DARK = ("#2B2B2B", "#000000")  # chips that are not ours
PURPLE = "#9033D6"
SAMPLE = "#2E7D32"  # sampling edges
SHIFT = "#E65100"  # shifting edges


def box_style(c, fs=16, extra=""):
    return (f"rounded=1;arcSize=10;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=2;shadow=1;fontSize={fs};{FONT}{extra}")


def cell_style(c, fs=15, extra=""):  # a cell of a register or a byte strip: square corners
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


def fast_path():
    d = Drawing("lab7-fast-path", 1400, 640)
    d.banner("The bonus: how fast can the FPGA talk to the PC?",
             "2 Mbaud on the wire is 200 kB/s. The BL616 in the middle decides the rest")

    # the path: FPGA -> BL616 -> PC
    d.box(40, 130, 330, 190, "<b>FPGA, lab_7</b><br>uart_stream: packets<br>uart_tx: 54 clocks a bit"
          "<br><i>Ctrl-B burst gap</i>: start<br><i>Ctrl-C</i>: stop", box_style(BLU))
    d.box(530, 130, 330, 190, "<b>BL616</b> (Sipeed firmware)<br>UART in, a buffer,<br>USB out"
          "<br><br>its firmware loses bytes<br>past about 8 KB back to back", box_style(DARK, extra="fontColor=#FFFFFF;"))
    d.box(1020, 130, 340, 190, "<b>PC</b><br>COM port<br>uart-speed.py:<br>"
          "every byte checked, kB/s", box_style(GRN))
    d.pin(390, 185, "69")
    d.line([(430, 205), (530, 205)], wire_style(arrow=True))
    d.text(380, 230, 160, 50, "2 Mbaud<br>200 kB/s", 15, "center")
    d.line([(860, 205), (1020, 205)], wire_style(arrow=True))
    d.text(870, 220, 150, 60, "USB<br>reported ~80 kB/s", 15, "center")
    d.box(410, 340, 580, 70, "No RTS/CTS between them: the FPGA cannot see the buffer fill. "
          "Faster than the USB side drains it, and bytes are lost", box_style(ORA, 15))

    # the packet
    d.text(40, 440, 400, 30, "<b>A packet: 8 bytes, byte 0 first</b>", 17)
    names = ["seq[7:0]", "seq[15:8]", "seq[23:16]", "seq[31:24]", "55", "AA", "FF", "sum"]
    for i, n in enumerate(names):
        d.box(40 + i * 75, 475, 75, 44, n, cell_style(YEL if i < 4 else GRY if i < 7 else LAV, 13))
    d.text(40, 525, 600, 30, "seq counts from 0; sum makes the 8 bytes add up to 0", 14)

    # bursts and gaps
    d.text(720, 440, 640, 30, "<b>Bursts and gaps: B packets, then G packets of idle line</b>", 17)
    x = 720
    for k in range(2):
        d.box(x, 475, 190, 44, "burst: B packets", cell_style(YEL, 14))
        d.box(x + 190, 475, 120, 44, "gap: G", cell_style(GRY, 14, "dashed=1;"))
        x += 310
    d.text(720, 525, 640, 30, "on average: line rate x B / (B + G). G = 0: back to back", 14)
    d.text(40, 560, 1320, 60, "The sweep of uart-speed.py finds the fastest pacing that still "
           "comes back whole. Measured: whole up to about 8 KB back to back, or paced (30 kB/s at 3 Mbaud)",
           15, "center", "#666666")
    d.save(OUT)


fast_path()
