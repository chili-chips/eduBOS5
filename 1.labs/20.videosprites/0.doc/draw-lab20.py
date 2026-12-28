#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 20, as draw.io files (lab20-*.drawio). Python 3,
# stdlib only.
#
#   python3 0.doc/draw-lab20.py [out_dir]
#
# out_dir: default 0.doc. Then export each to PNG with draw.io
# (draw.io -x -f png -s 1.5 -b 10 -o x.png x.drawio). Text is HTML: write
# &lt; for <.

import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # new in this part
BLU = ("#DAE8FC", "#6C8EBF")  # from the labs before
GRN = ("#D5E8D4", "#82B366")  # outputs
ORA = ("#FAD7AC", "#D79B00")  # clocks, buttons, the blanking
GRY = ("#F5F5F5", "#666666")  # notes
PURPLE = "#9033D6"

# the ball's palette (bounce_fsm.sv)
BALL = [("0", None, "transparent"), ("1", "#111133", "outline"), ("2", "#EE1111", "red"),
        ("3", "#FFFFFF", "white"), ("4", "#991111", "red, rim"), ("5", "#AAAABB", "white, rim"),
        ("6", "#FFFFCC", "shine")]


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


def ball_style(fill="#EE1111"):
    return (f"ellipse;whiteSpace=wrap;html=1;fillColor={fill};strokeColor=#111133;"
            f"strokeWidth=3;shadow=1;")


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


def palette_row(d, x, y, title):
    """The ball's colours as swatches: index, colour, name."""
    d.text(x, y, 700, 30, f"<b>{title}</b>", 15)
    for k, (i, c, name) in enumerate(BALL):
        bx = x + k * 105
        if c is None:  # transparent: a checkerboard of grey squares
            d.box(bx, y + 35, 50, 40, "", "fillColor=#FFFFFF;"
                  "strokeColor=#666666;strokeWidth=2;dashed=1;")
            d.box(bx, y + 35, 25, 20, "", "fillColor=#CCCCCC;strokeColor=none;")
            d.box(bx + 25, y + 55, 25, 20, "", "fillColor=#CCCCCC;strokeColor=none;")
        else:
            d.box(bx, y + 35, 50, 40, "", f"fillColor={c};strokeColor=#333333;strokeWidth=2;")
        d.text(bx - 20, y + 78, 95, 40, f"<b>{i}</b><br>{name}", 12, "center")


def blocks():
    """Part 1: the blocks, the buses, the buttons."""
    d = Drawing("lab20-1-blocks", 1500, 760)
    d.banner("lab_20_1: one sprite over the tiles",
             "no CPU; one pixel clock, 60.48 MHz; the sprite engine sits between the frame "
             "buffer and the HDMI back end")

    # the video path
    d.box(60, 200, 300, 150, "<b>fake_frame_buffer</b><br>lab 3<br>40 × 30 tiles of 32 × 24<br>"
          "map + character set", box_style(BLU, 15))
    d.box(480, 180, 360, 190, "<b>sprite_engine</b><br>registers X, Y, CTRL<br>"
          "palette: 16 × RGB444<br>image: 64 × 64 × 4 bit<br>the sprite over the tile",
          box_style(YEL, 15))
    d.box(960, 200, 240, 150, "<b>hdmi_backend</b><br>lab 2<br>scans x, y<br>TMDS out",
          box_style(BLU, 15))
    d.box(1290, 215, 170, 120, "<b>HDMI monitor</b><br>1280 × 720", box_style(GRN, 15))
    d.line([(1080, 200), (1080, 140), (210, 140), (210, 200)], wire_style(), "x, y")
    d.line([(660, 140), (660, 180)], wire_style())
    d.line([(360, 275), (480, 275)], wire_style(), "tile pixel")
    d.line([(840, 275), (960, 275)], wire_style(), "pix")
    d.line([(1200, 275), (1290, 275)], wire_style(), "HDMI")

    # the writers
    d.box(60, 470, 300, 140, "<b>line_fsm</b><br>lab 3<br>paints the tiles,<br>"
          "moves a line of them", box_style(BLU, 15))
    d.box(480, 470, 360, 140, "<b>bounce_fsm</b><br>paints the ball once;<br>"
          "each frame 3 bus writes:<br>X, Y, CTRL", box_style(YEL, 15))
    d.line([(210, 470), (210, 350)], wire_style(), "bus")
    d.line([(660, 470), (660, 370)], wire_style(), "bus: req, we, addr, wdata")
    d.line([(100, 350), (100, 470)], wire_style(ORA[1], 2, True), "vblank")
    d.line([(360, 330), (420, 330), (420, 540), (480, 540)], wire_style(ORA[1], 2, True),
           "vblank")
    d.text(430, 380, 40, 30, "", 12)

    # buttons and LEDs
    d.box(960, 470, 240, 140, "<b>S1</b> held: the ball is off<br><b>S2</b> held: pause",
          box_style(ORA, 15))
    d.line([(960, 540), (840, 540)], wire_style(), "hide, pause")
    d.text(960, 620, 500, 50, "LED0: moving left · LED1: moving up · LED4: off · "
           "LED5: paused", 14)

    d.text(60, 680, 1400, 50, "<b>yellow</b>: new in this part · <b>blue</b>: from labs 2 and "
           "3 · <b>orange dashed</b>: vblank, 1 while no line is drawn: the writers' time", 15)
    d.save(OUT)


def pixel():
    """Part 1: one pixel through the sprite engine, three clocks."""
    d = Drawing("lab20-1-pixel", 1500, 860)
    d.banner("One pixel, three clocks",
             "the sprite engine looks 2 pixels ahead, as the frame buffer does: its pixel is "
             "ready when hdmi_backend asks")
    for k, (x, t) in enumerate([(40, "clock 0: where?"), (520, "clock 1: which colour index?"),
                                (1000, "clock 2: which colour?")]):
        d.box(x, 110, 460, 40, f"<b>{t}</b>", box_style(ORA, 16, "align=center;"))

    # clock 0
    d.box(60, 180, 420, 90, "<b>2 pixels ahead</b><br>xa = x + 2, ya = y<br>"
          "(past the end of a line: the next line)", box_style(YEL, 15))
    d.box(60, 310, 420, 150, "<b>on the sprite?</b><br>dx = xa − X, dy = ya − Y<br>"
          "dx &lt; 64 and dy &lt; 64,<br>CTRL.on, on the screen", box_style(YEL, 15))
    d.line([(270, 270), (270, 310)], wire_style())
    d.box(60, 490, 420, 120, "X = 150, Y = 40, pixel 170, 50:<br>dx = 20, dy = 10: <b>on</b><br>"
          "pixel 140: dx = 140 − 150 = −10 = 4086 in 12 bits: <b>off</b>. "
          "One compare does both sides", box_style(GRY, 14))

    # clock 1
    d.box(540, 310, 420, 150, "<b>image RAM</b><br>64 × 64 × 4 bit: a block RAM<br>"
          "address {dy, dx} = 10 × 64 + 20", box_style(YEL, 15))
    d.line([(480, 385), (540, 385)], wire_style(), "address")
    d.box(540, 490, 420, 120, "a pixel is a <b>colour index</b>, 4 bits, not a colour: "
          "4096 × 4 = 16 Kbit, where RGB444 would take 48", box_style(GRY, 14))

    # clock 2
    d.box(1020, 180, 420, 100, "<b>palette</b><br>16 × RGB444: LUT RAM<br>index → colour",
          box_style(YEL, 15))
    d.line([(960, 385), (990, 385), (990, 230), (1020, 230)], wire_style(), "index")
    d.box(1020, 320, 420, 130, "<b>sprite or tile?</b><br>on the sprite and index ≠ 0: "
          "the palette's colour<br>else: the tile's pixel", box_style(YEL, 15))
    d.line([(1230, 280), (1230, 320)], wire_style())
    d.box(1020, 490, 200, 80, "<b>tile pixel</b><br>lab 3, also 2 clocks", box_style(BLU, 14))
    d.line([(1120, 490), (1120, 450)], wire_style())
    d.box(1260, 490, 180, 80, "<b>pix</b><br>to hdmi_backend", box_style(GRN, 15))
    d.line([(1350, 450), (1350, 490)], wire_style())

    palette_row(d, 60, 660, "The ball's palette: index 0 lets the tile show through")
    d.save(OUT)


def frame():
    """Part 1: draw in the picture, move in the blanking; the bounce."""
    d = Drawing("lab20-1-frame", 1500, 760)
    d.banner("Draw in the picture, move in the blanking",
             "a frame: 741 lines of 1360 pixels; the last 21 lines and 80 pixels of each line "
             "show nothing")

    # the screen, half size
    d.box(60, 130, 640, 360, "", "rounded=0;fillColor=#DAE8FC;strokeColor=#6C8EBF;strokeWidth=2;")
    d.text(70, 135, 400, 30, "<b>visible: 1280 × 720</b>: the video reads, no writes", 15)
    d.box(700, 130, 40, 360, "", f"rounded=0;fillColor={ORA[0]};strokeColor={ORA[1]};")
    d.text(700, 270, 40, 80, "H<br>blank", 12, "center")
    d.box(60, 490, 680, 60, "<b>V blanking, 21 lines</b> (drawn 4× taller): vblank = 1. "
          "bounce_fsm writes X, Y, CTRL: 3 clocks of 28 560",
          f"rounded=0;whiteSpace=wrap;html=1;fillColor={ORA[0]};strokeColor={ORA[1]};"
          f"fontSize=14;{FONT}")

    # the ball's path: down and right, a turn at the right edge, then down and left
    pts = [(420, 210), (520, 270), (620, 330), (668, 360), (590, 410), (500, 450)]
    cs = [(x + 16, y + 16) for x, y in pts]
    for a, b in zip(cs, cs[1:]):
        d.line([a, b], wire_style("#666666", 2, True))
    for k, (x, y) in enumerate(pts):
        d.box(x, y, 32, 32, "", ball_style("#EE1111" if k == 3 else "#F08080"))
    d.text(470, 372, 190, 26, "X = 1216: turn", 14, "right")

    # the rules
    d.box(800, 130, 640, 190, "<b>The bounce</b>, each frame, in the blanking, per axis:<br>"
          "moving right and X = 1216 (1280 − 64): turn, X − 1<br>"
          "moving left and X = 0: turn, X + 1<br>else: X ± 1<br>"
          "Y the same, 0 to 656 (720 − 64)", box_style(YEL, 15, "align=left;spacingLeft=12;"))
    d.box(800, 350, 640, 140, "<b>Why in the blanking?</b> A write while the picture is drawn "
          "shows at once: the ball's top half moved, its bottom not yet, a <b>tear</b>. In the "
          "blanking, each frame shows one whole position.",
          box_style(GRY, 15, "align=left;spacingLeft=12;"))
    d.box(800, 520, 640, 90, "1 pixel a frame × 60 frames = 60 pixels a second: "
          "across the screen in 20 s", box_style(GRN, 15))
    d.save(OUT)


# part 2: the main colour of each palette (swarm_fsm.sv, index 2)
PAL2 = ["#EE1111", "#2222EE", "#11CC33", "#9933DD"]


def chip(d, x, y, n, on=True, w=44, h=40):
    """A sprite as a small numbered square, in its palette's colour."""
    if on:
        d.box(x, y, w, h, f"<b>{n}</b>", f"rounded=1;arcSize=20;whiteSpace=wrap;html=1;"
              f"fillColor={PAL2[n // 4 % 4]};strokeColor=#111133;strokeWidth=2;"
              f"fontColor=#FFFFFF;fontSize=14;{FONT}")
    else:
        d.box(x, y, w, h, f"{n}", "rounded=1;arcSize=20;whiteSpace=wrap;html=1;"
              f"fillColor=#F5F5F5;strokeColor=#999999;strokeWidth=2;dashed=1;"
              f"fontColor=#999999;fontSize=14;{FONT}")


def blocks2():
    """Part 2: the blocks; inside the sprite engine, fetch and line buffers."""
    d = Drawing("lab20-2-blocks", 1500, 880)
    d.banner("lab_20_2: 32 sprites through a line buffer",
             "no CPU; one pixel clock, 60.48 MHz; up to 16 sprites on each line")

    # the engine and what is in it
    d.box(320, 130, 800, 520, "", box_style(YEL, 16, "verticalAlign=top;"))
    d.text(340, 135, 400, 30, "<b>sprite_engine</b>", 18)
    d.box(350, 180, 230, 90, "<b>registers × 32</b><br>X, Y, CTRL<br>LUT RAM",
          box_style(GRY, 14))
    d.box(350, 300, 230, 90, "<b>images</b><br>4 × 64 × 64 × 4 bit<br>block RAM",
          box_style(GRY, 14))
    d.box(620, 180, 220, 210, "<b>fetch</b>, during each line,<br>for the next one:<br><br>"
          "1. <b>scan</b> the 32 sprites:<br>the first 16 go into<br>a slot list<br>"
          "2. <b>draw</b> the slots,<br>last to first", box_style(YEL, 14))
    d.box(880, 180, 220, 210, "", box_style(YEL, 14, "verticalAlign=top;"))
    d.text(890, 183, 200, 26, "<b>line buffers</b>, block RAM", 14, "center")
    d.box(895, 212, 190, 52, "<b>A</b>: shown", box_style(GRN, 14))
    d.box(895, 270, 190, 52, "<b>B</b>: the next line, drawn", box_style(YEL, 14))
    d.box(895, 328, 190, 52, "<b>C</b>: cleared", box_style(GRY, 14))
    d.box(880, 430, 220, 80, "<b>palettes</b><br>4 × 16 × RGB444, LUT RAM", box_style(GRY, 14))
    d.box(880, 550, 220, 80, "<b>sprite or tile?</b><br>index 0: the tile", box_style(YEL, 14))
    d.line([(580, 225), (620, 225)], wire_style())
    d.line([(580, 345), (620, 345)], wire_style())
    d.line([(840, 296), (895, 296)], wire_style())
    d.line([(990, 390), (990, 430)], wire_style(), "index")
    d.line([(990, 510), (990, 550)], wire_style(), "colour")
    d.box(620, 430, 220, 80, "<b>STATUS.overflow</b><br>a line had more than 16:<br>"
          "1 until written 1", box_style(GRY, 13))
    d.line([(730, 390), (730, 430)], wire_style())

    # the video path around it
    d.box(40, 330, 230, 130, "<b>fake_frame_buffer</b><br>lab 3<br>the tiles", box_style(BLU, 15))
    d.box(1170, 540, 150, 90, "<b>hdmi_backend</b><br>lab 2", box_style(BLU, 15))
    d.box(1360, 540, 110, 90, "<b>HDMI</b><br>1280 × 720", box_style(GRN, 15))
    d.line([(1245, 540), (1245, 110), (155, 110), (155, 330)], wire_style(), "x, y")
    d.line([(720, 110), (720, 130)], wire_style())
    d.line([(270, 430), (300, 430), (300, 590), (880, 590)], wire_style(), "tile pixel")
    d.line([(1100, 590), (1170, 590)], wire_style(), "pix")
    d.line([(1320, 585), (1360, 585)], wire_style())

    # the writers
    d.box(40, 700, 230, 90, "<b>line_fsm</b>, lab 3<br>paints, moves the tiles",
          box_style(BLU, 14))
    d.box(480, 700, 360, 90, "<b>swarm_fsm</b><br>paints 4 images, 4 palettes; lines up<br>"
          "the 32; each frame: X, Y, CTRL × 32", box_style(YEL, 14))
    d.line([(225, 700), (225, 460)], wire_style(), "bus")
    d.line([(760, 700), (760, 650)], wire_style(), "bus")
    d.line([(560, 650), (560, 700)], wire_style(ORA[1], 2, True), "vblank")
    d.line([(85, 460), (85, 700)], wire_style(ORA[1], 2, True), "vblank")
    d.box(900, 700, 260, 90, "<b>S1</b> held: line up again,<br>clear the flag<br>"
          "<b>S2</b> held: pause", box_style(ORA, 14))
    d.line([(900, 745), (840, 745)], wire_style())
    d.text(1180, 700, 300, 90, "<b>LED0</b>: overflow<br><b>LED4</b>: S1 · <b>LED5</b>: S2", 14)
    d.text(40, 815, 1420, 40, "<b>yellow</b>: new in this part · <b>blue</b>: from labs 2 "
           "and 3 · <b>orange dashed</b>: vblank, 1 while the writers may write", 15)
    d.save(OUT)


def linebuf2():
    """Part 2: three line buffers taking turns, and the clock budget of a line."""
    d = Drawing("lab20-2-linebuf", 1500, 830)
    d.banner("Three line buffers: one shown, one drawn, one cleared",
             "each line they move on a job; a line has 1360 clocks, the fetch needs at most "
             "1074")
    roles = [("shown", GRN, "the video reads it"), ("drawn", YEL, "the fetch writes the "
             "next line"), ("cleared", GRY, "0 written, an entry a clock")]
    for c, ln in enumerate(["line L", "line L + 1", "line L + 2"]):
        d.box(280 + c * 390, 120, 360, 40, f"<b>while the screen shows {ln}</b>",
              box_style(ORA, 15, "align=center;"))
    for r, b in enumerate("ABC"):
        y = 180 + r * 80
        d.text(70, y, 190, 65, f"<b>buffer {b}</b>", 18, "center")
        for c in range(3):
            name, colr, what = roles[(r - c) % 3]
            d.box(280 + c * 390, y, 360, 65, f"<b>{name}</b>: {what}", box_style(colr, 14))
    d.text(70, 420, 1360, 40, "At the end of a line: <b>drawn → shown</b>, "
           "<b>cleared → drawn</b>, <b>shown → cleared</b>. A buffer is read or written in a "
           "line, never both: each is a simple block RAM", 15, "center")

    # the budget, 1 px a clock
    x0, y0 = 70, 530
    d.text(x0, y0 - 40, 900, 30, "<b>One line, 1360 clocks, to scale</b>", 16)
    d.box(x0, y0, 1280, 50, "video: 1280 visible pixels", box_style(BLU, 14))
    d.box(x0 + 1280, y0, 80, 50, "blank", box_style(ORA, 12))
    y1 = y0 + 80
    d.box(x0, y1, 32, 50, "", box_style(ORA, 12))
    d.text(x0 - 30, y1 + 55, 120, 40, "scan: 32", 13, "center")
    for s in range(16):
        d.box(x0 + 32 + s * 65, y1, 65, 50, f"{15 - s}", box_style(YEL, 12))
    d.box(x0 + 32 + 16 * 65, y1, 1360 - 32 - 16 * 65, 50, "spare: 286", box_style(GRY, 13))
    d.text(x0 + 32, y1 + 55, 1040, 40, "draw: 16 slots × 65 clocks (1 to load, 64 pixels), "
           "the last slot first", 13, "center")
    d.box(70, 730, 1360, 70, "16 sprites × 65 = 1040 clocks, 286 to spare: 20 would fit, 21 not. "
          "Bigger sprites or more of them need more clocks: 2 pixels a clock, or a wider "
          "line buffer", box_style(GRY, 15))
    d.save(OUT)


def priority2():
    """Part 2: the painter's way, and the per-line limit."""
    d = Drawing("lab20-2-priority", 1500, 760)
    d.banner("Who is in front, and how many fit on a line",
             "lower number in front; 16 sprites a line; the 17th sets the overflow flag")

    # left: three steps of the painter
    d.text(40, 110, 680, 30, "<b>The painter's way</b>: draw the back first", 17)
    steps = [("1. draw sprite 2", [2]), ("2. sprite 1 over it", [2, 1]),
             ("3. sprite 0 last: on top", [2, 1, 0])]
    pos = {2: (20, 80), 1: (70, 30), 0: (110, 100)}
    col = {2: "#11CC33", 1: "#2222EE", 0: "#EE1111"}
    for k, (t, ns) in enumerate(steps):
        bx = 40 + k * 230
        d.box(bx, 150, 210, 230, "", "rounded=0;fillColor=#DAE8FC;strokeColor=#6C8EBF;")
        d.text(bx, 385, 210, 30, t, 14, "center")
        for n in ns:
            px, py = pos[n]
            d.box(bx + px, 150 + py, 80, 80, f"<b>{n}</b>",
                  f"rounded=0;whiteSpace=wrap;html=1;fillColor={col[n]};strokeColor=#111133;"
                  f"strokeWidth=2;fontColor=#FFFFFF;fontSize=18;{FONT}")
    d.box(40, 430, 670, 110, "<b>A transparent pixel is not written</b>: what is behind "
          "it stays. Sprite 0's ring has a hole: sprite 1 shows through it, and where neither "
          "has a pixel, the tile does", box_style(GRY, 15, "align=left;spacingLeft=12;"))
    d.box(40, 560, 670, 80, "The slots are drawn 15 to 0: the lowest number lands last, "
          "on top", box_style(YEL, 15, "align=left;spacingLeft=12;"))

    # right: the limit
    d.text(770, 110, 700, 30, "<b>The per-line limit</b>: 20 sprites cross this line", 17)
    for n in range(20):
        r, c = divmod(n, 10)
        chip(d, 780 + c * 66, 160 + r * 60, n, n < 16)
    d.text(800, 280, 640, 50, "the scan takes them by number: <b>0 to 15</b> get the 16 "
           "slots; 16 to 19 are not drawn on this line", 15)
    d.box(780, 350, 660, 90, "<b>overflow = 1</b>, and it stays 1 (sticky): software "
          "sees that a line was too full, even frames later. Write 1 to clear it",
          box_style(ORA, 15, "align=left;spacingLeft=12;"))
    d.box(780, 460, 660, 180, "<b>On the board</b>: the 32 start side by side on one row. "
          "Only sprites 0 to 15 show: the right half of the row is missing, LED0 lights. "
          "They fly apart at their own speeds, and the missing ones come back. "
          "The NES had 8 a line, and games flickered to show more",
          box_style(GRN, 15, "align=left;spacingLeft=12;"))
    d.save(OUT)


# part 3: an 8 x 8 glyph, an "F" with a dot, to show the mirrors
GLYPH = ["########", "#.......", "#.......", "######..", "#.......", "#.......", "#.....##",
         "#.....##"]


def glyph(d, x, y, cell, hf=False, vf=False, sx=1, sy=1, color="#2222EE"):
    """The glyph as cells, mirrored, stretched sx, sy."""
    for r in range(8):
        for c in range(8):
            gr = 7 - r if vf else r
            gc = 7 - c if hf else c
            on = GLYPH[gr][gc] == "#"
            d.box(x + c * cell * sx, y + r * cell * sy, cell * sx, cell * sy, "",
                  f"rounded=0;fillColor={color if on else '#FFFFFF'};strokeColor=#BBBBBB;")


def blocks3():
    """Part 3: the blocks; what is new: ATTR, 8 images, BGKEY, time over."""
    d = Drawing("lab20-3-blocks", 1500, 880)
    d.banner("lab_20_3: stretch, mirror, animation, over or under the tiles",
             "no CPU; one pixel clock, 60.48 MHz; part 2's engine, a register more a sprite")

    d.box(320, 130, 800, 520, "", box_style(YEL, 16, "verticalAlign=top;"))
    d.text(340, 135, 400, 30, "<b>sprite_engine</b>", 18)
    d.box(350, 180, 230, 110, "<b>registers × 32</b><br>X, Y<br>CTRL: on, image, palette<br>"
          "<b>ATTR</b>: mirror, stretch, behind", box_style(GRY, 14))
    d.box(350, 310, 230, 80, "<b>images</b><br><b>8</b> × 64 × 64 × 4 bit<br>block RAM",
          box_style(GRY, 14))
    d.box(620, 180, 220, 210, "<b>fetch</b>, for the next line:<br><br>"
          "1. <b>scan</b>: keep a sprite while<br>16 sprites and <b>1320 clocks</b> last<br>"
          "2. <b>draw</b>: 64, 128 or 256<br>clocks a sprite; the image<br>pixel <b>dx ÷ s</b>, "
          "mirrored", box_style(YEL, 14))
    d.box(880, 180, 220, 210, "", box_style(YEL, 14, "verticalAlign=top;"))
    d.text(890, 183, 200, 26, "<b>line buffers</b>, block RAM", 14, "center")
    d.box(895, 212, 190, 52, "<b>A</b>: shown", box_style(GRN, 14))
    d.box(895, 270, 190, 52, "<b>B</b>: drawn, + behind", box_style(YEL, 14))
    d.box(895, 328, 190, 52, "<b>C</b>: cleared", box_style(GRY, 14))
    d.box(880, 430, 220, 80, "<b>palettes</b><br>4 × 16 × RGB444, LUT RAM", box_style(GRY, 14))
    d.box(880, 550, 220, 90, "<b>sprite or tile?</b><br>behind: only where the<br>"
          "tile is <b>BGKEY</b>", box_style(YEL, 14))
    d.line([(580, 235), (620, 235)], wire_style())
    d.line([(580, 350), (620, 350)], wire_style())
    d.line([(840, 296), (895, 296)], wire_style())
    d.line([(990, 390), (990, 430)], wire_style(), "index")
    d.line([(990, 510), (990, 550)], wire_style(), "colour")
    d.box(620, 430, 220, 90, "<b>STATUS</b>, sticky:<br>bit 0 overflow (17 sprites)<br>"
          "bit 1 <b>time over</b> (clocks)", box_style(GRY, 13))
    d.box(620, 545, 220, 70, "<b>BGKEY</b><br>the tiles' background", box_style(GRY, 13))
    d.line([(730, 390), (730, 430)], wire_style())
    d.line([(840, 580), (880, 580)], wire_style())

    d.box(40, 330, 230, 130, "<b>fake_frame_buffer</b><br>lab 3<br>the tiles", box_style(BLU, 15))
    d.box(1170, 540, 150, 90, "<b>hdmi_backend</b><br>lab 2", box_style(BLU, 15))
    d.box(1360, 540, 110, 90, "<b>HDMI</b><br>1280 × 720", box_style(GRN, 15))
    d.line([(1245, 540), (1245, 110), (155, 110), (155, 330)], wire_style(), "x, y")
    d.line([(720, 110), (720, 130)], wire_style())
    d.line([(270, 430), (300, 430), (300, 630), (880, 630)], wire_style(), "tile pixel")
    d.line([(1100, 590), (1170, 590)], wire_style(), "pix")
    d.line([(1320, 585), (1360, 585)], wire_style())

    d.box(40, 700, 230, 90, "<b>line_fsm</b>, lab 3<br>paints, moves the tiles",
          box_style(BLU, 14))
    d.box(440, 700, 420, 90, "<b>show_fsm</b><br>paints 8 images, 4 palettes; each frame<br>"
          "X, Y, CTRL, ATTR × 32: 128 writes", box_style(YEL, 14))
    d.line([(225, 700), (225, 460)], wire_style(), "bus")
    d.line([(760, 700), (760, 650)], wire_style(), "bus")
    d.line([(540, 650), (540, 700)], wire_style(ORA[1], 2, True), "vblank")
    d.line([(85, 460), (85, 700)], wire_style(ORA[1], 2, True), "vblank")
    d.box(900, 700, 260, 90, "<b>S1</b> held: every sprite<br>behind the tiles<br>"
          "<b>S2</b> held: pause", box_style(ORA, 14))
    d.line([(900, 745), (860, 745)], wire_style())
    d.text(1180, 700, 300, 90, "<b>LED0</b>: overflow<br><b>LED1</b>: time over<br>"
           "<b>LED4</b>: S1 · <b>LED5</b>: S2", 14)
    d.text(40, 815, 1420, 40, "<b>yellow</b>: changed in this part · <b>grey</b>: memories and "
           "registers · <b>blue</b>: from labs 2 and 3 · <b>orange dashed</b>: vblank", 15)
    d.save(OUT)


def address3():
    """Part 3: stretch and mirror are in the image address; what a stretch costs."""
    d = Drawing("lab20-3-address", 1500, 900)
    d.banner("Stretch and mirror: all in the image address",
             "the engine draws screen pixel dx of a sprite; which image pixel is that?")

    # four mirrors
    d.text(40, 110, 700, 30, "<b>Mirror</b>: count the image backwards, 63 − px = ~px", 17)
    for k, (hf, vf, t) in enumerate([(0, 0, "ATTR = 0"), (1, 0, "hflip"), (0, 1, "vflip"),
                                     (1, 1, "both")]):
        bx = 50 + k * 175
        glyph(d, bx, 160, 18, hf, vf)
        d.text(bx - 10, 310, 164, 30, f"<b>{t}</b>", 15, "center")
    d.box(40, 350, 700, 80, "One image, four ways: Pac-Man going left is Pac-Man going right, "
          "mirrored: <b>no new image</b>, one ATTR bit", box_style(GRY, 15,
                                                                   "align=left;spacingLeft=12;"))

    # stretch
    d.text(780, 110, 700, 30, "<b>Stretch</b>: px = dx ÷ s, a shift; rows the same", 17)
    glyph(d, 790, 160, 9, sx=1, sy=1)
    d.text(770, 312, 112, 26, "x1", 14, "center")
    glyph(d, 900, 160, 9, sx=2, sy=1)
    d.text(900, 312, 144, 26, "x2 across", 14, "center")
    glyph(d, 1080, 160, 9, sx=1, sy=2)
    d.text(1060, 312, 112, 26, "x2 down", 14, "center")
    glyph(d, 1190, 160, 9, sx=2, sy=2)
    d.text(1190, 312, 144, 26, "x2 both", 14, "center")
    d.box(780, 350, 680, 80, "x4: 256 × 256 on the screen from the same 64 × 64 image. "
          "Coarser pixels, no more memory", box_style(GRY, 15, "align=left;spacingLeft=12;"))

    # the address
    d.box(40, 460, 1420, 90, "<b>image address</b> = { image, <b>py</b>, <b>px</b> } · "
          "px = (dx &gt;&gt; xs), then ~px if hflip · py = (dy &gt;&gt; ys), then ~py if vflip"
          "<br>Example, x2 across, hflip: dx = 9 → 9 &gt;&gt; 1 = 4 → ~4 = 59",
          box_style(YEL, 17))

    # the budget, to scale: 0.85 px a clock
    k, x0, y0 = 0.85, 70, 620
    d.text(x0, y0 - 45, 1300, 30, "<b>What a stretch costs</b>: the draw writes a screen pixel "
           "a clock. A sprite costs 1 + 64, 128 or 256 clocks; a line gives 1320", 16)
    d.box(x0, y0, 32 * k, 46, "", box_style(ORA, 12))
    d.text(x0 - 30, y0 + 50, 100, 26, "scan: 32", 13, "center")
    for s5 in range(5):
        d.box(x0 + (32 + s5 * 257) * k, y0, 257 * k, 46, "x4: 257", box_style(YEL, 13))
    d.box(x0 + (32 + 5 * 257) * k, y0, (1360 - 32 - 5 * 257) * k, 46, "", box_style(GRY, 12))
    d.box(x0 + (32 + 5 * 257) * k, y0 + 60, 257 * k, 46, "6th: 257, not drawn",
          "rounded=1;whiteSpace=wrap;html=1;fillColor=#F8CECC;strokeColor=#B85450;"
          f"strokeWidth=2;dashed=1;fontSize=13;{FONT}")
    xb = x0 + (32 + 1320) * k
    d.line([(xb, y0 - 10), (xb, y0 + 120)], wire_style("#B85450", 3, True))
    d.text(xb - 150, y0 + 115, 300, 26, "<b>budget</b>: 1320 clocks", 13, "center", "#B85450")
    d.box(70, 770, 1360, 80, "5 × 257 = 1285 fit, a 6th would end past the line: it is not "
          "drawn, and <b>time over</b> sets, sticky. The SNES had both limits: 32 sprites and "
          "34 slivers of 8 pixels a line", box_style(GRY, 15, "align=left;spacingLeft=12;"))
    d.save(OUT)


def behind3():
    """Part 3: over or under the tiles; the VIC-II's quirk; animation."""
    d = Drawing("lab20-3-behind", 1500, 820)
    d.banner("Over or under the tiles, and a new image each step",
             "ATTR.behind: the sprite shows only where the tile is the background colour, BGKEY")

    def scene(x, y, title):
        d.box(x, y, 300, 240, "", "rounded=0;fillColor=#111122;strokeColor=#666666;")
        for gx in range(0, 300, 60):  # the grid
            d.box(x + gx, y, 2, 240, "", "rounded=0;fillColor=#333344;strokeColor=none;")
        d.box(x + 120, y + 60, 120, 120, "", "rounded=0;fillColor=#FF8800;strokeColor=#884400;"
              "strokeWidth=3;")  # a block tile
        d.text(x, y + 245, 300, 50, title, 14, "center")

    # 1: in front
    scene(40, 120, "<b>in front</b> (behind = 0): over everything")
    d.box(70, 150, 140, 140, "", ball_style("#EE1111"))
    # 2: behind
    scene(400, 120, "<b>behind</b> = 1: shows on BGKEY only;<br>the block and the grid cut it")
    d.box(430, 150, 140, 140, "", ball_style("#EE1111"))
    d.box(520, 180, 120, 120, "", "rounded=0;fillColor=#FF8800;strokeColor=#884400;"
          "strokeWidth=3;")
    d.box(460, 120, 2, 240, "", "rounded=0;fillColor=#333344;strokeColor=none;")
    # 3: the quirk: 1 in front of the tiles, 0 behind them and over 1
    scene(760, 120, "<b>the VIC-II's quirk</b>: 0 behind, over 1 in front:<br>"
          "where the block hides 0, 1 is gone too")
    d.box(850, 140, 170, 160, "", "rounded=0;fillColor=#2222EE;strokeColor=#111133;"
          "strokeWidth=2;")
    d.text(985, 145, 30, 30, "<b>1</b>", 16, "center", "#FFFFFF")
    d.box(790, 210, 140, 140, "", ball_style("#EE1111"))
    d.text(800, 265, 40, 30, "<b>0</b>", 16, "center", "#FFFFFF")
    d.box(880, 210, 46, 90, "", "rounded=0;fillColor=#FF8800;strokeColor=none;")
    d.line([(1040, 330), (920, 270)], wire_style("#FFFFFF", 2))
    d.text(980, 325, 100, 40, "a hole<br>in 1", 13, "center", "#FFFFFF")
    d.box(1100, 120, 360, 240, "A line buffer entry holds <b>one</b> sprite's pixel: the front "
          "one's, with its behind bit. Where it loses to the tile, the sprite below it is "
          "already gone. The C64 did the same, and games used it on purpose",
          box_style(GRY, 14, "align=left;spacingLeft=10;"))

    # animation
    d.text(40, 450, 1400, 30, "<b>Animation</b>: 4 images of Pac-Man; every 4 frames one CTRL "
           "write picks the next: 4, 5, 6, 7, 6, 5, ...", 17)
    for k, (img, a) in enumerate([(4, 0.0), (5, 0.039), (6, 0.074), (7, 0.102),
                                  (6, 0.074), (5, 0.039)]):
        bx = 60 + k * 170
        d.box(bx, 500, 120, 120, "", f"shape=mxgraph.basic.pie;startAngle={a:.3f};"
              f"endAngle={1 - a:.3f};rotation=90;fillColor=#FFEE22;strokeColor=#000011;"
              "strokeWidth=3;" if a > 0 else ball_style("#FFEE22"))
        d.text(bx, 625, 120, 30, f"image <b>{img}</b>", 15, "center")
        if k < 5:
            d.line([(bx + 125, 560), (bx + 165, 560)], wire_style())
    d.box(1100, 500, 360, 150, "Going left: the same 4 images with <b>hflip</b>. 4 images "
          "and a mirror bit give 8 looks; one bus write a step, 15 a second",
          box_style(YEL, 15, "align=left;spacingLeft=10;"))
    d.box(40, 690, 1420, 90, "The image is a number in CTRL, so the CPU never copies pixels: "
          "the engine fetches another image the next line. The VIC-II did it with its sprite "
          "pointers, 8 bits a sprite", box_style(GRY, 15, "align=left;spacingLeft=12;"))
    d.save(OUT)



# ---- part 4 ----

def blocks4():
    """Part 4: the sprites on eduSOC: the bus page, the clock crossing, the CSR."""
    d = Drawing("lab20-4-blocks", 1500, 900)
    d.banner("lab_20_4: the sprites on eduSOC",
             "the CPU at 108 MHz writes them; the engine draws at the pixel clock, 74.25 MHz")

    d.box(40, 130, 230, 120, "<b>eduBOS5 CPU</b><br>RV32, 108 MHz<br>traps, interrupts",
          box_style(BLU, 15))
    d.box(40, 300, 230, 90, "<b>io_split</b><br>page 6: 0x6000_0000", box_style(BLU, 15))
    d.box(40, 440, 230, 100, "<b>eduSOC</b>: UART, SDRAM,<br>sound, SD card, keys",
          box_style(BLU, 14))
    d.line([(155, 250), (155, 300)], wire_style(), "bus")
    d.line([(155, 390), (155, 440)], wire_style())
    d.line([(270, 345), (330, 345)], wire_style())

    d.box(330, 300, 200, 90, "<b>spr_bridge</b><br>108 MHz → pixel clock<br>req / ack",
          box_style(BLU, 14))
    d.line([(530, 345), (580, 345)], wire_style())

    d.box(580, 130, 600, 540, "", box_style(YEL, 16, "verticalAlign=top;"))
    d.text(600, 135, 400, 30, "<b>spr_soc</b>, at the pixel clock", 18)
    d.box(610, 180, 260, 250, "<b>sprite_engine</b><br>part 3's: 32 sprites, 8 images,<br>"
          "stretch, mirror, behind<br><br><b>+ collisions</b>, as it draws:<br>"
          "sprite on sprite: both bits,<br>and the first pair<br>"
          "sprite on a tile: its bit", box_style(YEL, 14))
    d.box(910, 180, 250, 370, "<b>spr_csr</b>, from <b>spr.rdl</b><br>(PeakRDL)<br><br>"
          "STATUS: overflow, time over,<br>raster; write 1: clear<br>IRQ_EN: raster<br>"
          "RASTER: the line<br>BGKEY<br>COLL_SS, COLL_ST, COLL_PAIR:<br>the last frame's<br>"
          "BEAM: the line now", box_style(GRY, 14))
    d.line([(870, 300), (910, 300)], wire_style(), "flags")
    d.box(610, 470, 260, 80, "<b>raster</b>: x = 0 and<br>y = RASTER", box_style(YEL, 14))
    d.line([(870, 510), (910, 510)], wire_style())
    d.box(610, 580, 550, 70, "words 0x80..0x87: spr_csr; the rest: X, Y, CTRL, ATTR, "
          "palettes, images", box_style(GRY, 13))

    d.box(1230, 470, 230, 80, "<b>irq</b> = STATUS.raster<br>and IRQ_EN.raster",
          box_style(ORA, 14))
    d.line([(1160, 510), (1230, 510)], wire_style())
    d.line([(1345, 470), (1345, 110), (300, 110), (300, 190), (270, 190)],
           wire_style(ORA[1], 3), "irq_ext (2 flops to 108 MHz)")

    d.box(40, 720, 230, 90, "<b>video</b>: the tiles<br>160 × 45 text, eduSOC", box_style(BLU, 14))
    d.box(1230, 720, 230, 90, "<b>HDMI</b><br>1280 × 720, 60 Hz", box_style(GRN, 15))
    d.line([(270, 765), (720, 765), (720, 670)], wire_style(), "x, y, tile pixel")
    d.line([(1000, 670), (1000, 765), (1230, 765)], wire_style(), "pix")
    d.text(40, 830, 1420, 40, "<b>yellow</b>: new in this part · <b>grey</b>: registers · "
           "<b>blue</b>: eduSOC and parts 1-3 · <b>orange</b>: the interrupt", 15)
    d.save(OUT)


def coll4():
    """Part 4: how a collision is seen; the raster interrupt in a frame."""
    d = Drawing("lab20-4-coll", 1500, 780)
    d.banner("Collisions for free, and an interrupt at a line",
             "the engine already reads the line buffer where it draws: what is there is a touch")

    d.box(40, 130, 680, 300, "", "rounded=0;fillColor=#111122;strokeColor=#666666;")
    d.box(120, 190, 200, 200, "", ball_style("#2266EE"))
    d.text(190, 270, 60, 40, "<b>1</b>", 22, "center", "#FFFFFF")
    d.box(250, 160, 200, 200, "", ball_style("#EE2222"))
    d.text(320, 240, 60, 40, "<b>0</b>", 22, "center", "#FFFFFF")
    d.box(560, 130, 120, 300, "", "rounded=0;fillColor=#AA2222;strokeColor=none;")
    d.box(500, 250, 120, 120, "", ball_style("#22AA22"))
    d.text(530, 290, 60, 40, "<b>2</b>", 22, "center", "#FFFFFF")
    d.text(40, 440, 680, 60, "Drawn last to first: 1, then 0. Where 0 lands on a pixel 1 "
           "left: COLL_SS gets bits 0 and 1; COLL_PAIR = {valid, b = 1, a = 0}. Ball 2 over a "
           "tile that is not BGKEY: COLL_ST bit 2", 15)

    d.box(780, 130, 680, 300, "<b>The draw, one clock a pixel</b><br><br>"
          "1. read the drawn buffer at x (the same port as the clear)<br>"
          "2. the next clock: write the sprite's pixel, and if a<br>"
          "&nbsp;&nbsp;&nbsp;&nbsp;pixel of sprite <i>k</i> was there: <b>touch</b><br>"
          "3. touch: bits <i>n</i> and <i>k</i>; the first pair a frame kept<br><br>"
          "At the screen: the shown sprite over a tile ≠ BGKEY: its bit<br><br>"
          "At the frame's end: copied to the registers, cleared",
          box_style(YEL, 15, "align=left;spacingLeft=12;verticalAlign=top;"))

    # the frame: a raster timeline
    d.text(40, 530, 1400, 30, "<b>A frame of 750 lines</b>, sprites_bounce.c's two "
           "interrupts", 17)
    d.box(40, 570, 960, 60, "picture, lines 0 to 719", box_style(GRN, 15))
    d.box(1000, 570, 40 * 1.333, 60, "", box_style(ORA, 13))
    d.text(1060, 580, 380, 40, "blanking, 720 to 749", 15)
    d.line([(520, 540 + 120), (520, 630)], wire_style(ORA[1], 3), "")
    d.line([(1000, 540 + 120), (1000, 630)], wire_style(ORA[1], 3), "")
    d.box(330, 670, 380, 80, "<b>line 360</b>: the balls' body<br>colours darker; RASTER = 720",
          box_style(ORA, 14))
    d.box(830, 670, 610, 80, "<b>line 720</b>: read COLL_SS, COLL_ST, COLL_PAIR; touching "
          "balls get the flash palette; move, bounce; colours back; RASTER = 360. All in the "
          "30 lines of blanking", box_style(ORA, 14, "align=left;spacingLeft=10;"))
    d.save(OUT)


# ---- part 5 ----


def mux5():
    """Part 5: multiplexing, the C64 way; flicker, the NES way."""
    d = Drawing("lab20-5-mux", 1500, 900)
    d.banner("More sprites than the hardware has",
             "multiplexing: a sprite reused lower down; flicker: a full line shown in turns")

    # the screen: 4 bands, a column of balls, the moves
    d.box(40, 120, 600, 560, "", "rounded=0;fillColor=#111122;strokeColor=#666666;")
    colours = ["#EE4444", "#44CC44", "#4488FF", "#FFCC22"]
    for b in range(4):
        y0 = 120 + b * 140
        d.box(40, y0, 600, 2, "", "rounded=0;fillColor=#444466;strokeColor=none;")
        d.text(650, y0 + 40, 140, 40, f"band {b}<br>balls {16 * b}..{16 * b + 15}", 13)
        for c in range(4):
            yy = y0 + 15 + ((c * 37 + b * 11) % 70)
            d.box(70 + c * 140, yy, 50, 50, "", ball_style(colours[b]))
            n = (16 * b + c) % 32
            d.text(70 + c * 140, yy + 10, 50, 30, f"<b>{n}</b>", 14, "center", "#FFFFFF")
    d.line([(125, 228), (190, 228)], wire_style("#FFFFFF", 2))
    d.text(190, 205, 140, 40, "sprite 0 free", 12, "left", "#FFFFFF")
    d.line([(56, 200), (56, 410)], wire_style("#FF8800", 3, True))
    d.text(40, 690, 760, 60, "Numbers on the balls: the sprite each uses. 64 balls, 32 sprites: "
           "ball i + 32 waits for ball i's sprite. <b>Orange</b>: the raster interrupt moves "
           "sprite 0 down to ball 32", 14)

    d.box(820, 120, 640, 250, "<b>Each frame, in C</b><br><br>"
          "1. in the blanking (line 720): move the balls; sort them by y<br>"
          "2. balls 0..31 (sorted) on sprites 0..31<br>"
          "3. ball i + 32: on sprite i % 32 at the line after ball i's last;<br>"
          "&nbsp;&nbsp;&nbsp;&nbsp;RASTER = the first such line<br>"
          "4. each interrupt: every move due, then RASTER = the next<br><br>"
          "A move must land between ball i's last line and ball i + 32's first: "
          "the bench sees a late one as a ball cut short",
          box_style(YEL, 14, "align=left;spacingLeft=12;verticalAlign=top;"))

    # flicker
    d.text(820, 440, 640, 30, "<b>Flicker</b>: 24 balls on one line, 16 fit", 16)
    for t in range(3):
        y0 = 480 + t * 60
        d.text(820, y0 + 8, 90, 30, f"frame {t}", 13)
        for v in range(24):
            on = (v + 8 * t) % 24 < 16
            look = ("fillColor=#44CC44;strokeColor=#226622;" if on
                    else "fillColor=#FFFFFF;strokeColor=#BBBBBB;dashed=1;")
            d.box(910 + v * 22, y0, 18, 40, "", "rounded=0;" + look)
    d.text(820, 665, 640, 80, "Ball v on sprite (v + 8 t) % 24: the engine keeps the 16 lowest "
           "numbers, so a different 8 vanish each frame. Each ball shows 2 frames of 3: "
           "it flickers, but no ball is gone", 14)
    d.save(OUT)


# ---- part 6 ----


def blocks6():
    """Part 6: the Copper and the blitter beside part 4's engine."""
    d = Drawing("lab20-6-blocks", 1500, 900)
    d.banner("lab_20_6: a Copper and a blitter",
             "two helpers that do the CPU's work: the Copper writes the sprites at their line, "
             "the blitter draws into the text screen")

    d.box(40, 130, 230, 100, "<b>eduBOS5 CPU</b><br>108 MHz", box_style(BLU, 15))
    d.box(40, 280, 230, 90, "<b>io_split</b><br>page 6: 0x6000_0000", box_style(BLU, 15))
    d.box(40, 420, 230, 80, "<b>spr_bridge</b><br>→ pixel clock", box_style(BLU, 14))
    d.line([(155, 230), (155, 280)], wire_style(), "bus")
    d.line([(155, 370), (155, 420)], wire_style())
    d.line([(270, 460), (330, 460)], wire_style())

    d.box(330, 130, 820, 480, "", box_style(YEL, 16, "verticalAlign=top;"))
    d.text(350, 135, 500, 30, "<b>spr_soc</b>, at the pixel clock, 74.25 MHz", 18)
    d.box(360, 180, 300, 170, "<b>sprite_engine</b><br>part 4's: 32 sprites,<br>"
          "palettes, collisions", box_style(BLU, 15))
    d.box(360, 400, 300, 180, "<b>copper</b><br>a list of 256 writes:<br>"
          "{line, word, value}<br>block RAM; each frame<br>from entry 0, by the beam",
          box_style(YEL, 15))
    d.line([(510, 400), (510, 350)], wire_style(ORA[1], 3), "its writes, when the CPU's leave a clock")
    d.box(720, 180, 400, 220, "<b>spr6_csr</b>, from <b>spr6.rdl</b><br><br>"
          "part 4's eight<br>COP_CTRL, COP_STAT<br>BLT_GLYPHS: A, A', B, D<br>"
          "BLT_CTRL: shift, rows, minterm, start<br>BLT_STAT: busy", box_style(GRY, 14))
    d.box(720, 440, 400, 140, "<b>blitter</b><br>one glyph, 16 rows:<br>"
          "D = minterm(({A', A} >> shift), B)", box_style(YEL, 15))
    d.line([(920, 400), (920, 440)], wire_style())

    d.box(40, 660, 560, 180, "<b>video_blit</b>: eduSOC's video, one change<br><br>"
          "the glyph RAM, 256 glyphs of 8 × 16:<br>"
          "port A: the CPU, through the fabric<br>"
          "port B: the screen in the picture, <b>the blitter in the blanking</b>",
          box_style(BLU, 15))
    d.line([(920, 580), (920, 750), (600, 750)], wire_style(ORA[1], 3), "port B, when free")
    d.box(1230, 660, 230, 90, "<b>HDMI</b><br>1280 × 720, 60 Hz", box_style(GRN, 15))
    d.line([(600, 700), (1230, 700)], wire_style(), "x, y, tile pixel → sprites over it → pix")
    d.text(40, 850, 1420, 40, "<b>yellow</b>: new in this part · <b>blue</b>: eduSOC and parts "
           "1-4 · <b>orange</b>: the helpers' own ports. No new bus master: both live on the "
           "sprites' page", 15)
    d.save(OUT)


def copper6():
    """Part 6: the Copper's list and the beam."""
    d = Drawing("lab20-6-copper", 1500, 900)
    d.banner("The Copper: writes that wait for the beam",
             "8 sprites become 32 balls, and each band gets its colour, with the CPU asleep")

    # the list
    d.text(40, 115, 560, 30, "<b>The list</b>: one word an entry", 17)
    rows = [("0", "X of 0", "40"), ("0", "Y of 0", "20"), ("...", "...", "..."),
            ("0", "palette 0, 2", "red"), ("180", "X of 0", "70"), ("180", "Y of 0", "212"),
            ("...", "...", "..."), ("180", "palette 0, 2", "green"), ("...", "...", "..."),
            ("1023", "the end", "")]
    d.box(40, 150, 560, 40, "<b>line</b> · <b>word</b> · <b>value</b>",
          box_style(ORA, 15, "align=center;"))
    for k, (ln, w, v) in enumerate(rows):
        y0 = 195 + 38 * k
        d.box(40, y0, 110, 34, ln, box_style(YEL, 14))
        d.box(155, y0, 270, 34, w, box_style(YEL, 14))
        d.box(430, y0, 170, 34, v, box_style(YEL, 14))

    # the screen, 4 bands
    d.box(700, 150, 560, 400, "", "rounded=0;fillColor=#111122;strokeColor=#666666;")
    colours = ["#EE4444", "#44CC44", "#4488FF", "#FFCC22"]
    for b in range(4):
        y0 = 150 + b * 100
        d.box(700, y0, 560, 2, "", "rounded=0;fillColor=#666688;strokeColor=none;")
        d.text(1270, y0 + 30, 200, 40, f"line {180 * b}: band {b}", 14)
        for c in range(4):
            d.box(730 + c * 130 + 12 * b, y0 + 20 + ((c + b) % 3) * 14, 46, 46, "",
                  ball_style(colours[b]))
            d.text(730 + c * 130 + 12 * b, y0 + 28 + ((c + b) % 3) * 14, 46, 30, f"<b>{c}</b>",
                   13, "center", "#FFFFFF")
    d.line([(600, 365), (650, 365), (650, 252), (700, 252)], wire_style(ORA[1], 3))
    d.text(700, 555, 600, 30, "the numbers: the sprites; the same 8 in every band", 13)

    # a line's timing
    d.text(40, 610, 1400, 30, "<b>One line, 1650 pixel clocks</b>: the entries for line L run "
           "in the blanking before it, two clocks each", 16)
    d.box(40, 650, 1060, 60, "line L − 1: the picture, 1280 clocks", box_style(GRN, 15))
    d.box(1100, 650, 300, 60, "blanking, 370: <b>the Copper</b>", box_style(ORA, 15))
    d.box(40, 740, 650, 110, "<b>a palette entry</b> shows from line L on: the screen reads the "
          "palette at each pixel", box_style(GRY, 15, "align=left;spacingLeft=10;"))
    d.box(720, 740, 680, 110, "<b>a sprite's X, Y</b> show from line L + 1: the engine draws "
          "each line one line ahead. The blanking holds about 180 entries",
          box_style(GRY, 15, "align=left;spacingLeft=10;"))
    d.save(OUT)


def bob6():
    """Part 6: a bob in the glyphs: shift, rows, two blits, the colour clash."""
    d = Drawing("lab20-6-bob", 1500, 780)
    d.banner("A bob: a shape drawn into the text screen",
             "16 × 16 pixels at any position cover 3 × 2 cells: 6 glyphs to make, each frame")

    # the cells and the smiley
    smiley = []
    for y in range(16):
        row = ""
        for x in range(16):
            dx, dy = 2 * x - 15, 2 * y - 15
            r2 = dx * dx + dy * dy
            eye = y in (5, 6) and x in (5, 6, 9, 10)
            mouth = (y == 10 and x in (4, 11)) or (y == 11 and 5 <= x <= 10)
            row += "s" if (144 <= r2 < 225) or eye or mouth else ("m" if r2 < 225 else ".")
        smiley.append(row)
    px, ox, oy = 11, 60, 150  # pixel size, the cells' top left
    sx, sy = 5, 6  # the bob's offset in the cells: shift 5, 6 rows down
    for k in range(2):
        for c in range(3):
            d.box(ox + c * 8 * px, oy + k * 16 * px, 8 * px, 16 * px, "",
                  "rounded=0;fillColor=#2233AA;strokeColor=#FFFFFF;strokeWidth=2;")
    for y in range(16):
        for x in range(16):
            ch = smiley[y][x]
            if ch == ".":
                continue
            fill = "#FFEE22" if ch == "s" else "#2233AA"
            d.box(ox + (sx + x) * px, oy + (sy + y) * px, px, px, "",
                  f"rounded=0;fillColor={fill};strokeColor=none;")
    d.text(ox, oy + 32 * px + 8, 3 * 8 * px, 50, "3 × 2 cells, the smiley at shift 5, "
           "6 rows down", 14, "center")
    d.line([(ox, oy - 15), (ox + sx * px, oy - 15)], wire_style(ORA[1], 2), "")
    d.text(ox, oy - 45, 120, 30, "shift 5", 13)

    # the two blits a cell
    d.box(400, 140, 1060, 230, "<b>Each of the 6 glyphs, two blits</b><br><br>"
          "1. <b>cut</b>: D = B and not mask (minterm 0x2). The disc's pixels go to the "
          "background colour<br>"
          "2. <b>draw</b>: D = D or shape (minterm 0xE). The smiley's lines go to the "
          "foreground colour<br><br>"
          "A row of the mask or the shape spans two glyph columns: {A', A} >> shift gives this "
          "cell's 8 pixels. vofs says which shape row lands on each glyph row.<br><br>"
          "Then 6 cells point at the 6 new glyphs. Before that, last frame's 6 cells go back.",
          box_style(YEL, 15, "align=left;spacingLeft=12;verticalAlign=top;"))

    # the minterm truth table
    d.text(400, 390, 600, 30, "<b>The minterm</b>: a truth table, 4 bits", 16)
    tbl = [("A", "B", "OR 0xE", "CUT 0x2"), ("0", "0", "0", "0"), ("0", "1", "1", "1"),
           ("1", "0", "1", "0"), ("1", "1", "1", "0")]
    for r, row in enumerate(tbl):
        for c, v in enumerate(row):
            st = box_style(ORA if r == 0 else GRY, 14, "align=center;")
            d.box(400 + c * 130, 425 + r * 38, 126, 34, f"<b>{v}</b>" if r == 0 else v, st)
    d.text(940, 420, 520, 190, "The Amiga's blitter had 3 sources and an 8-bit table: any "
           "logic of A, B, C in one pass. Ours has 2 and 4 bits: enough to cut and to draw",
           14)

    # the colour clash
    d.box(40, 640, 1420, 110, "<b>The colour clash</b>: a cell has 2 colours, its foreground "
          "and its background. The bob's cells take yellow as their foreground, so the letters "
          "under the bob turn yellow too: the ZX Spectrum's attribute clash. A hardware sprite "
          "has 15 colours of its own and sits over the tiles, so nothing under it changes",
          box_style(GRY, 15, "align=left;spacingLeft=12;"))
    d.save(OUT)


def cost6():
    """Part 6: what each costs, in CPU clocks a frame and in hardware."""
    d = Drawing("lab20-6-cost", 1500, 700)
    d.banner("What each costs",
             "CPU clocks a frame (108 MHz, 1.8 million a frame), measured on the bench; "
             "one 16 × 16 smiley moved each frame")
    bars = [("soft bob, 12 blits in C", 25820, "#E06666"),
            ("blitter bob, 12 blits in hardware", 4748, "#F6B26B"),
            ("hardware sprite: X and Y", 41, "#93C47D"),
            ("the Copper's 32 balls, 4 colours", 0, "#6FA8DC")]
    scale = 760 / 25820
    for k, (name, v, col) in enumerate(bars):
        y0 = 140 + k * 90
        d.text(40, y0, 390, 60, f"<b>{name}</b>", 16, "right")
        w = max(v * scale, 4)
        d.box(450, y0 + 5, w, 50, "", f"rounded=0;fillColor={col};strokeColor=#333333;")
        d.text(460 + w, y0, 300, 60, f"{v:,}".replace(",", " "), 16)
    d.box(40, 520, 700, 150, "<b>The CPU</b><br><br>soft bob: every glyph row read and written "
          "through the fabric, 768 accesses<br>blitter bob: 12 × 2 register writes and a "
          "wait; the cells<br>sprite: 2 writes<br>Copper: the list once, then nothing",
          box_style(YEL, 15, "align=left;spacingLeft=12;verticalAlign=top;"))
    d.box(760, 520, 700, 150, "<b>What it can do</b><br><br>bob: as many as the CPU has time "
          "for; 2 colours a cell, the clash; only in the cells' grid of glyphs<br>"
          "sprite: 15 colours, any pixel, over or under; 32, 16 a line<br>"
          "Copper: any sprite or palette word at any line, 256 entries",
          box_style(BLU, 15, "align=left;spacingLeft=12;verticalAlign=top;"))
    d.save(OUT)


if __name__ == "__main__":
    blocks()
    pixel()
    frame()
    blocks2()
    linebuf2()
    priority2()
    blocks3()
    address3()
    behind3()
    blocks4()
    coll4()
    mux5()
    blocks6()
    copper6()
    bob6()
    cost6()
