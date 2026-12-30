#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 2: what TFLite Micro was built for, as a draw.io file
# (lab22-tinyml.drawio). A TinyML microcontroller and eduSOC side by side,
# each with TFLite Micro's composer in its code memory, to scale; then the
# same model compiled ahead (aot/aot.py). The numbers are step 2's
# (run-libs.sh: sizes.txt), the board's from Nordic's nRF52840 page.
#
#   python3 0.doc/draw-tinyml.py [out_dir]
#
# out_dir: default 0.doc. Then export it to PNG with draw.io
# (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # our parts
BLU = ("#DAE8FC", "#6C8EBF")  # the microcontroller's parts
GRN = ("#D5E8D4", "#82B366")  # fits
RED = ("#F8CECC", "#B85450")  # does not fit
GRY = ("#F5F5F5", "#666666")  # room left
LAV = ("#E1D5E7", "#9673A6")  # TFLite Micro
PURPLE = "#9033D6"

# step 2's bytes (sizes.txt), in KB of 1024
TFLM_KB = 51.9      # composer_tflm: the interpreter, its float maths, the model, ours
INTERP_KB = 45.0    # of it, before the model: library 25.9, float 16.6, libm/c 1.0, ...
AOT_KB = 6.2        # composer_aot: the same model compiled ahead
IMEM_KB = 32
FLASH_KB = 1024     # nRF52840


def box_style(c, fs=16, extra=""):
    return (f"rounded=1;arcSize=10;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=2;fontSize={fs};{FONT}{extra}")


def cell_style(c, fs=15, extra=""):
    return (f"rounded=0;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=1;fontSize={fs};{FONT}{extra}")


def text_style(fs=16, align="left", color="#000000", extra=""):
    return (f"text;html=1;whiteSpace=wrap;strokeColor=none;fillColor=none;{FONT}"
            f"fontSize={fs};align={align};verticalAlign=middle;fontColor={color};{extra}")


class Drawing:
    def __init__(self, name, w, h):
        self.name, self.w, self.h = name, w, h
        self.cells = []
        self.n = 1

    def box(self, x, y, w, h, text, style):
        self.n += 1
        self.cells.append(
            f'<mxCell id="c{self.n}" value="{html.escape(text, quote=True)}" style="{style}" '
            f'vertex="1" parent="1"><mxGeometry x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" '
            f'height="{h:.1f}" as="geometry" /></mxCell>')

    def text(self, x, y, w, h, text, fs=16, align="left", color="#000000"):
        self.box(x, y, w, h, text, text_style(fs, align, color))

    def vline(self, x, y0, y1, color, width=3):
        self.n += 1
        self.cells.append(
            f'<mxCell id="c{self.n}" value="" style="endArrow=none;html=1;dashed=1;'
            f'strokeWidth={width};strokeColor={color};" edge="1" parent="1">'
            f'<mxGeometry relative="1" as="geometry"><mxPoint x="{x:.1f}" y="{y0:.1f}" '
            f'as="sourcePoint" /><mxPoint x="{x:.1f}" y="{y1:.1f}" as="targetPoint" />'
            f'</mxGeometry></mxCell>')

    def banner(self, title, sub):
        self.box(20, 20, self.w - 40, 76,
                 f"<b>{title}</b><br><span style=\"font-size:17px\">{sub}</span>",
                 "whiteSpace=wrap;html=1;rounded=1;arcSize=12;fillColor=#9033D6;"
                 f"strokeColor=none;fontColor=#FFFFFF;{FONT}fontSize=26;")

    def num(self, x, y, n, d=32):
        self.box(x, y, d, d, f"<b>{n}</b>",
                 f"ellipse;whiteSpace=wrap;html=1;aspect=fixed;fillColor={PURPLE};"
                 f"strokeColor=none;fontColor=#FFFFFF;fontSize=17;{FONT}")

    def save(self):
        body = "\n".join(self.cells)
        xml = (f'<mxfile host="drawio" type="device"><diagram name="{self.name}" id="{self.name}">'
               f'<mxGraphModel dx="{self.w}" dy="{self.h}" grid="0" gridSize="10" guides="1" '
               f'tooltips="1" connect="1" arrows="1" fold="1" page="1" pageScale="1" '
               f'pageWidth="{self.w}" pageHeight="{self.h}" background="#ffffff" math="0" '
               f'shadow="0"><root><mxCell id="0" /><mxCell id="1" parent="0" />\n{body}\n'
               f'</root></mxGraphModel></diagram></mxfile>\n')
        path = os.path.join(OUT, f"{self.name}.drawio")
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(xml)
        print("wrote", path)


def chip(d, x, y, w, title, parts):
    """A chip: its title, then its parts as rows of (label, colour)"""
    h = 56 + 58 * len(parts)
    d.box(x, y, w, h, "", box_style(("#FFFFFF", "#000000"), extra="verticalAlign=top;"))
    d.text(x + 16, y + 8, w - 32, 40, title, 20)
    for k, (label, c) in enumerate(parts):
        d.box(x + 16, y + 52 + 58 * k, w - 32, 48, label,
              box_style(c, 16, "align=left;spacingLeft=10;"))
    return y + h


def bar(d, x, y, w, total_kb, parts, scale_label):
    """A memory to scale: parts of (KB, label, colour) from the left"""
    d.box(x, y, w, 44, "", cell_style(GRY))
    at = x
    for kb, label, c in parts:
        pw = max(3.0, w * kb / total_kb)
        d.box(at, y, pw, 44, label if pw > 60 else "", cell_style(c, 15))
        at += pw
    d.text(x, y + 46, w, 26, scale_label, 15, "left", "#444444")


def main():
    d = Drawing("lab22-tinyml", 1600, 900)
    d.banner("What TFLite Micro was built for",
             "a microcontroller runs its code from flash, so 45 KB of interpreter is small change; "
             "eduSOC runs its code from block RAM, 32 KB in all")

    # 1. the microcontroller
    x1, x2, w = 40, 820, 740
    d.num(x1, 120, 1)
    d.text(x1 + 42, 116, w - 42, 40, "<b>A TinyML microcontroller</b>: "
           "the nRF52840 of the Arduino Nano 33 BLE Sense", 19)
    chip(d, x1, 166, w, "<b>nRF52840</b>: what TFLite Micro expects", [
        ("<b>CPU</b>: Arm Cortex-M4F at 64 MHz, with an FPU and DSP instructions", BLU),
        ("<b>flash, 1 MB</b>: the code runs from it, behind a small cache", BLU),
        ("<b>SRAM, 256 KB</b>: the arena, the stack, the buffers", BLU),
        ("<b>fast kernels</b> from Arm: CMSIS-NN, a drop-in for the reference", BLU),
    ])
    d.text(x1, 466, w, 30, "<b>Its flash, to scale:</b> TFLite Micro's composer in 1 MB", 17)
    bar(d, x1, 500, w, FLASH_KB, [(TFLM_KB, "", LAV)],
        f"{TFLM_KB} KB of 1024, about 5 %: the rest is free for the app, the radio, more models.")

    # 2. eduSOC
    d.num(x2, 120, 2)
    d.text(x2 + 42, 116, w - 42, 40, "<b>eduSOC</b>: eduBOS5 on the Tang Nano 20K's GW2AR-18", 19)
    chip(d, x2, 166, w, "<b>eduSOC</b>: a CPU we built, in an FPGA", [
        ("<b>CPU</b>: eduBOS5, RV32IM at 108 MHz: a multiplier, no FPU, no SIMD", YEL),
        ("<b>IMEM, 32 KB</b> of block RAM: all the code, 16 of the chip's 46 blocks", YEL),
        ("<b>DMEM, 4 KB</b>; the 8 MB SDRAM holds data, not code: no cache", YEL),
        ("<b>fast kernels</b>: ours, on our own MAC (steps 3 to 5)", YEL),
    ])
    d.text(x2, 466, w, 30, "<b>Its IMEM, to scale:</b> the same composer in 32 KB", 17)
    scale = 64.0  # KB across the bar, so 51.9 sticks out past 32
    bw = w * IMEM_KB / scale
    d.box(x2, 500, bw, 44, "", cell_style(GRY))
    d.box(x2, 500, w * TFLM_KB / scale, 44, "<b>TFLite Micro: 51.9 KB</b> ❌",
          cell_style(RED, 16, "align=left;spacingLeft=12;"))
    d.vline(x2 + bw, 486, 560, "#B85450")
    d.text(x2 + bw + 6, 548, 300, 26, "<b>32 KB: IMEM ends</b>", 15, "left", "#B85450")
    d.text(x2, 548, bw - 10, 26, "20 KB too many; 64 KB would take 47 blocks of 46", 15, "left",
           "#444444")

    # 3. compiled ahead
    d.num(x1, 610, 3)
    d.text(x1 + 42, 606, 1500, 40, "<b>Compiled ahead</b> (aot.py): the same model, "
           "TFLite Micro's own kernel, no interpreter", 19)
    y = 660
    d.box(x1, y, 700, 44, "", cell_style(GRY))
    d.box(x1, y, 700 * INTERP_KB / TFLM_KB, 44,
          "<b>the interpreter: 45 KB</b>: parser, planner, float maths at start-up",
          cell_style(LAV, 15))
    d.box(x1 + 700 * INTERP_KB / TFLM_KB, y, 700 * (TFLM_KB - INTERP_KB) / TFLM_KB, 44,
          "the net", cell_style(GRN, 14))
    d.text(x1, y + 46, 700, 26, f"TFLite Micro, {TFLM_KB} KB: the net is the small part", 15,
           "left", "#444444")
    d.box(x2, y, w * AOT_KB / scale, 44, f"<b>{AOT_KB} KB</b>", cell_style(GRN, 15))
    d.box(x2 + w * AOT_KB / scale, y, bw - w * AOT_KB / scale, 44, "", cell_style(GRY))
    d.vline(x2 + bw, 646, 720, "#B85450")
    d.text(x2 + bw + 8, y, w - bw - 8, 44, "✅ <b>fits</b>, and runs on eduSOC", 17)
    d.text(x2, y + 46, bw, 26, "the weights as const arrays, a 96-byte arena", 15, "left",
           "#444444")

    d.box(x1, 770, 1520, 100,
          "💡 <b>The interpreter is what costs the bytes; the maths itself is small.</b> On a "
          "microcontroller with flash, the interpreter's 45 KB buy any model, swapped without a "
          "new build. Where the code must fit in 32 KB of block RAM, compile the model ahead: "
          "what the interpreter works out on the chip, at start-up, the PC works out once.",
          box_style(YEL, 18, "align=left;spacingLeft=14;spacingRight=14;"))
    d.save()


if __name__ == "__main__":
    main()

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
