#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The timing-closure drawings of lab 4, as draw.io files: the slowest
# paths of part 1 and part 2 against the 108 MHz clock (the numbers from
# the Gowin EDA reports, impl/pnr/lab_4.tr and
# impl/lab_4_part2/impl/pnr/lab_4_part2.tr), and the one-clock shift of
# part 2.
#
#   python3 0.doc/draw-lab4.py [out_dir]
#
# out_dir: default 0.doc. Then export each to PNG with draw.io
# (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # the reader's states
BLU = ("#DAE8FC", "#6C8EBF")  # logic
GRN = ("#D5E8D4", "#82B366")  # what is fine
RED = ("#F8CECC", "#B85450")  # too slow, a fix
LAV = ("#E1D5E7", "#9673A6")  # the new state
GRY = ("#F5F5F5", "#666666")  # routing
DARK = ("#666666", "#333333")  # clock to Q
PURPLE = "#9033D6"
CLOCK_RED = "#D80000"

PERIOD = 9.259  # ns, 108 MHz


def box_style(c, fs=16, extra=""):
    return (f"rounded=1;arcSize=10;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=2;shadow=1;fontSize={fs};{FONT}{extra}")


def bar_style(c, fs=14, extra=""):  # a piece of a bar: square corners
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


#--------------------------------------------------------------------------
# The slowest paths against the clock. Each: clock to Q, logic (cells),
# routing, in ns, from the Gowin reports' "Arrival Data Path Delay"
#--------------------------------------------------------------------------
PATHS = [
    ("Part 1", [
        ("clock_reader, S_CHECK", "sec_q + 3600 or + 60, choose, set_sec", 0.232, 3.626, 4.905,
         RED),
        ("rtc", "seconds + 1, 64 bits: the worst", 0.232, 3.848, 4.944, BLU),
    ]),
    ("Part 2", [
        ("clock_reader, S_READ_SEC", "nsec_q + 9 ns, past 1 s? (the fix)", 0.232, 3.409, 3.536,
         GRN),
        ("clock_reader to rtc", "set_sec + 1, the RTC's load: now the worst", 0.232, 3.594,
         4.760, BLU),
    ]),
]


def draw_critical_path():
    d = Drawing("lab4-critical-path", 1300, 620)
    d.banner("The slowest paths against the clock",
             "Gowin EDA, 108 MHz: every path must arrive within 9.26 ns")
    x0, scale = 330, 85  # ns to pixels
    y = 130
    # the axis: 0 to 10 ns
    for t in range(0, 11):
        x = x0 + t * scale
        d.line([(x, y), (x, y + 8)], wire_style("#999999", 1))
        d.text(x - 20, y - 22, 40, 20, f"{t}", fs=13, align="center", color="#666666")
    d.text(x0 + 10 * scale + 8, y - 22, 40, 20, "ns", fs=13, color="#666666")
    y += 20
    top = y
    for part, rows in PATHS:
        d.text(30, y, 290, 30, f"<b>{part}</b>", fs=18)
        y += 34
        for name, what, c2q, cell, route, col in rows:
            total = c2q + cell + route
            slack = PERIOD - 0.035 - total  # less the flop's setup
            d.text(30, y, 295, 26, f"<b>{name}</b>", fs=15)
            d.text(30, y + 24, 295, 24, what, fs=13, color="#444444")
            x = x0
            for v, c, label in ((c2q, DARK, ""), (cell, col, "logic"), (route, GRY, "routing")):
                w = v * scale
                d.box(x, y + 4, w, 40, f"{label} {v:.1f}" if label else "", bar_style(c, 13))
                x += w
            xl = x0 + PERIOD * scale + 16  # right of the clock line
            d.text(xl, y + 4, 190, 40, f"{total:.2f} ns, slack <b>+{slack:.2f}</b>", fs=14)
            y += 62
        y += 14
    # the clock period
    xp = x0 + PERIOD * scale
    d.line([(xp, top - 6), (xp, y - 10)], wire_style(CLOCK_RED, 3, dashed=True))
    d.text(xp - 110, y - 6, 220, 26, "<b>9.26 ns: 108 MHz</b>", fs=15, align="center",
           color=CLOCK_RED)
    d.text(30, y + 26, 1240, 50,
           "Part 2 moves the add out of S_CHECK: the reader's slowest drops from 8.76 to 7.18 ns. "
           "The next path shows up: set_sec into the RTC, 8.59 ns.", fs=15)
    d.save(OUT)


#--------------------------------------------------------------------------
# The one-clock shift: the states from the read to the load, part 1 and
# part 2, and what had to follow
#--------------------------------------------------------------------------
def draw_shift():
    d = Drawing("lab4-shift", 1300, 680)
    d.banner("One clock more, and what had to follow",
             "from the RTC read to the load of a press: part 1 and part 2")
    x0, cw = 200, 190  # a clock
    y1, y2, h = 170, 310, 64
    for k in range(6):  # the clock edges, through the two rows of states
        x = x0 + k * cw
        for ya, yb in ((120, y1 + h + 4), (y2 - 6, y2 + h + 4)):
            d.line([(x, ya), (x, yb)], wire_style("#BBBBBB", 1, dashed=True))
    for k in range(5):
        d.text(x0 + k * cw, 120, cw, 24, f"clock {k + 1}", fs=13, align="center", color="#666666")
    d.text(30, y1, 160, h, "<b>Part 1</b>", fs=18)
    d.text(30, y2, 160, h, "<b>Part 2</b>", fs=18)
    p1 = [("S_READ", "read nsec", YEL), ("S_READ_SEC", "read seconds", YEL),
          ("S_CHECK", "add, compare, choose", RED), ("S_SET", "load", YEL)]
    p2 = [("S_READ", "read nsec", YEL), ("S_READ_SEC", "read seconds; nsec + 9", YEL),
          ("S_CALC", "add, compare", LAV), ("S_CHECK", "choose", YEL), ("S_SET", "load", YEL)]
    for y, row in ((y1, p1), (y2, p2)):
        for k, (s, what, c) in enumerate(row):
            d.box(x0 + k * cw + 6, y, cw - 12, h, f"<b>{s}</b><br>{what}", box_style(c, 14))
    # the time a press costs: read to load
    for y, n, txt in ((y1 + h + 6, 4, "a press costs 4 clocks: 37 ns"),
                      (y2 + h + 6, 5, "5 clocks, less the 9 ns added: still 37 ns")):
        d.line([(x0 + 8, y + 10), (x0 + n * cw - 8, y + 10)],
               wire_style("#B85450", 2, arrow=True, extra="startArrow=classic;startFill=1;"))
        d.text(x0, y + 16, n * cw, 24, txt, fs=14, align="center", color="#B85450")
    # what moved, and its fix
    notes = [
        (1, "<b>A new state</b>, S_CALC: 9 states, so a 4-bit state."),
        (2, "<b>The load is a clock later</b>: its nsec gets 9 ns more, and past 1 s, "
            "a second more. Else a press costs 46 ns."),
        (3, "<b>The press flags</b>: still read and cleared in S_CHECK, the same clock. "
            "Read them in S_CALC, clear them in S_CHECK: a press in between is lost."),
        (4, "<b>Nothing to fix</b>: S_CHECK still sets conv_start and shown; sec_q holds "
            "until the next read; the poll tick runs on its own, every 1 ms."),
    ]
    y = y2 + h + 66
    for n, txt in notes:
        d.num(40, y + 2, n)
        d.text(84, y, 1180, 34, txt, fs=15)
        y += 44
    d.save(OUT)


if __name__ == "__main__":
    draw_critical_path()
    draw_shift()
