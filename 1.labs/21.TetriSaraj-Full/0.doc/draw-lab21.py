#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawing of lab 21, as a draw.io file (lab21-chip.drawio): who draws,
# who plays, who only gives orders; and one OPL3 write between two halves of
# the CPU's.
#
#   python3 0.doc/draw-lab21.py [out_dir]
#
# Then draw.io -x -f png -s 1.25 -b 0 -o x.png x.drawio.

import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # new in this lab
BLU = ("#DAE8FC", "#6C8EBF")  # memories
GRN = ("#D5E8D4", "#82B366")  # the CPU
LAV = ("#E1D5E7", "#9673A6")  # blocks of earlier labs
GRY = ("#F5F5F5", "#666666")
RED = ("#F8CECC", "#B85450")  # wrong
DARK = ("#2B2B2B", "#000000")  # chips that are not ours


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


def draw():
    d = Drawing("lab21-chip", 1700, 1050)
    d.banner("lab 21: TetriSaraj, the full game",
             "the CPU decides; the hardware draws every pixel and plays every note")
    dark = "fontColor=#FFFFFF;"

    # the CPU
    d.box(620, 120, 460, 100, "<b>the CPU: tetris_full.c</b><br>reads the keys, moves the piece, "
          "keeps the score<br>60 times a second", box_style(GRN, 17))
    d.box(20, 120, 230, 100, "<b>the rocker, the gamepad,<br>the console</b>",
          box_style(DARK, 15, dark))
    d.line([(250, 170), (620, 170)], wire_style(arrow=True), "keys")
    d.box(1450, 120, 230, 100, "<b>SPI flash</b><br>the 5 best scores,<br>safe without power",
          box_style(DARK, 15, dark))
    d.line([(1080, 170), (1450, 170)], wire_style(arrow=True, extra="startArrow=classic;"),
           "a record after a game")

    # orders
    d.box(620, 270, 460, 44, "<b>page_split</b>: the bus, by address", box_style(YEL, 15))
    d.line([(850, 220), (850, 270)], wire_style("#82B366", 3, arrow=True))

    # the picture, left
    d.text(20, 335, 560, 30, "<b>The picture</b>: 1280 x 720, 60 frames a second", 17)
    d.box(20, 380, 250, 100, "<b>tiles</b> (lab 3)<br>the board, the walls,<br>the text",
          box_style(LAV, 15))
    d.box(20, 520, 250, 110, "<b>sprite_engine</b> (lab 20)<br>32 sprites: the piece,<br>"
          "its ghost, 24 sparks", box_style(LAV, 15))
    d.box(330, 520, 190, 110, "<b>spr_bridge</b><br>108 MHz to the<br>pixel clock",
          box_style(YEL, 15))
    d.line([(330, 575), (270, 575)], wire_style(arrow=True))
    d.line([(700, 314), (700, 430), (270, 430)], wire_style("#82B366", 2, arrow=True),
           "cells that changed")
    d.line([(740, 314), (740, 575), (520, 575)], wire_style("#82B366", 2, arrow=True),
           "where each sprite is")
    d.box(20, 680, 250, 60, "<b>a sprite's pixel wins</b><br>over the tile's", box_style(GRY, 15))
    d.line([(145, 630), (145, 680)], wire_style(arrow=True))
    d.line([(20, 460), (8, 460), (8, 710), (20, 710)], wire_style(arrow=True))
    d.box(330, 680, 190, 60, "<b>HDMI screen</b>", box_style(DARK, 15, dark))
    d.line([(270, 710), (330, 710)], wire_style(arrow=True))

    # the sound, right
    d.text(1120, 335, 560, 30, "<b>The sound</b>: 49 632 samples a second", 17)
    d.box(1430, 380, 250, 100, "<b>SDRAM</b><br>songs and effects,<br>once from the microSD card",
          box_style(BLU, 15))
    d.box(1080, 380, 250, 100, "<b>song_seq</b><br>waits for each event's ms,<br>then keys the note",
          box_style(YEL, 15))
    d.line([(1430, 430), (1330, 430)], wire_style("#6C8EBF", 3, arrow=True), "events")
    d.line([(960, 314), (960, 430), (1080, 430)], wire_style("#82B366", 2, arrow=True))
    d.text(968, 384, 110, 42, "one address<br>a song", 14, "center")
    d.box(1080, 520, 250, 110, "<b>opl_share</b><br>two writers,<br>one OPL3", box_style(YEL, 15))
    d.line([(1205, 480), (1205, 520)], wire_style(arrow=True))
    d.line([(920, 314), (920, 575), (1080, 575)], wire_style("#82B366", 2, arrow=True))
    d.text(928, 529, 145, 42, "start<br>an effect", 14, "center")
    d.box(1430, 520, 250, 110, "<b>Sound Blaster</b> (lab 19)<br>opl3.CHILI: the music<br>"
          "DSP + DMA: the effects", box_style(LAV, 15))
    d.line([(1330, 575), (1430, 575)], wire_style(arrow=True))
    d.line([(1555, 480), (1555, 520)], wire_style("#6C8EBF", 3, arrow=True), "DMA")
    d.box(1430, 680, 250, 60, "<b>MAX98357A</b> and the speaker", box_style(DARK, 15, dark))
    d.line([(1555, 630), (1555, 680)], wire_style(arrow=True))

    d.box(560, 660, 740, 80, "<span style='background-color:#FFF2CC'>&nbsp;yellow&nbsp;</span> "
          "new here &nbsp; <span style='background-color:#E1D5E7'>&nbsp;violet&nbsp;</span> "
          "from earlier labs &nbsp; <span style='background-color:#D5E8D4'>&nbsp;green&nbsp;</span> "
          "the CPU and its orders", "rounded=0;whiteSpace=wrap;html=1;fillColor=none;"
          f"strokeColor=none;fontSize=15;{FONT}")

    # two writers on one OPL3
    d.text(20, 765, 1660, 30, "<b>Two writers, one OPL3.</b> A write is two: the register's "
           "number, then its data. The chip remembers one number", 17)
    cpu = GRN
    seq = YEL
    rows = [("without opl_share", 805, [
        ("number <b>43</b>", cpu), ("number <b>B0</b>", seq), ("data <b>31</b>", seq),
        ("data <b>3F</b>", cpu)],
        "✗ the CPU's 3F lands in B0: a wrong note, and 43 keeps its old level", RED),
        ("with it", 895, [
            ("number <b>43</b>", cpu), ("number <b>B0</b>", seq), ("data <b>31</b>", seq),
            ("number <b>43</b>", seq, "opl_share"), ("data <b>3F</b>", cpu)],
         "✓ the CPU's number again: its 3F lands in 43", GRN)]
    for name, y, steps, verdict, col in rows:
        d.text(20, y, 160, 60, f"<b>{name}</b>", 16)
        for i, (t, c, *by) in enumerate(steps):
            who = by[0] if by else ("the CPU" if c is cpu else "song_seq")
            d.box(190 + i * 165, y, 150, 60, f"{who}<br>{t}", box_style(c, 15))
        d.box(1040, y, 640, 60, verdict, box_style(col, 16))
    d.text(20, 975, 1660, 40, "time runs to the right; numbers and data in hex: register 43 is an "
           "operator's level, B0 the key of channel 0", 14, color="#555555")
    d.save(OUT)


draw()
