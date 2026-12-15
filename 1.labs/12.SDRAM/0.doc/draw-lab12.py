#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 12, as draw.io files (lab12-*.drawio). One comes from
# the bench: a write and a read on the SDRAM pins (access.csv), from
# TRACE=1 bash 2.sim/run-sim.sh.
#
#   python3 0.doc/draw-lab12.py [trace_dir] [out_dir]
#
# trace_dir: default 2.sim/output; out_dir: default 0.doc. Then export
# each to PNG with draw.io (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import csv
import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TRACE = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "2.sim", "output")
OUT = sys.argv[2] if len(sys.argv) > 2 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # logic, the bus
BLU = ("#DAE8FC", "#6C8EBF")  # hardware, the SDRAM
GRN = ("#D5E8D4", "#82B366")  # outputs
LAV = ("#E1D5E7", "#9673A6")  # the controller
GRY = ("#F5F5F5", "#666666")  # spare
DARK = ("#2B2B2B", "#000000")  # not ours
PURPLE = "#9033D6"


def box_style(c, fs=16, extra=""):
    return (f"rounded=1;arcSize=10;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=2;shadow=1;fontSize={fs};{FONT}{extra}")


def cell_style(c, fs=15, extra=""):  # a cell of a byte strip: square corners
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

    def dot(self, x, y, r=5, color="#000000"):
        self.box(x - r, y - r, 2 * r, 2 * r, "",
                 f"ellipse;html=1;aspect=fixed;fillColor={color};strokeColor={color};")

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


#--------------------------------------------------------------------------
# The bench's traces: t_ns, scl, scl_m, scl_s, sda, sda_m, sda_s (the line,
# the master's pull, the device's pull)
#--------------------------------------------------------------------------
T, SCL, SCL_M, SCL_S, SDA, SDA_M, SDA_S = range(7)


def at(changes, t):
    v = changes[0][1]
    for tt, nv in changes:
        if tt <= t:
            v = nv
    return v


def wave(d, changes, t0, t1, xt, y_hi, y_lo, color="#000000", width=2):
    """a digital wave from its changes, between t0 and t1; xt: time to x"""
    v = at(changes, t0)
    pts = [(xt(t0), y_hi if v else y_lo)]
    for t, nv in changes:
        if t0 < t < t1 and nv != v:
            y = y_hi if v else y_lo
            pts.append((xt(t), y))
            pts.append((xt(t), y_hi if nv else y_lo))
            v = nv
    pts.append((xt(t1), y_hi if v else y_lo))
    d.line(pts, wire_style(color, width))


#--------------------------------------------------------------------------
# 1. Inside the chip: 4 banks of rows; the address split
#--------------------------------------------------------------------------
def draw_inside():
    d = Drawing("lab12-inside", 1500, 700)
    d.banner("Inside: four banks of rows",
             "8 MB = 4 banks × 2048 rows × 256 columns × 32 bits; each bank has one row open "
             "at a time")
    bw, bh, gap, x0, y0 = 300, 250, 50, 75, 130
    for b in range(4):
        x = x0 + b * (bw + gap)
        d.box(x, y0, bw, bh, "", box_style(BLU, extra="shadow=0;"))
        d.text(x, y0 + 6, bw, 26, f"<b>bank {b}</b>", 16, "center")
        for i in range(9):  # the rows, a few of them; row 5 of bank 1 open
            y = y0 + 42 + i * 18
            if b == 1 and i == 4:
                d.box(x + 20, y - 6, bw - 40, 24, "<b>row 5</b>: open", cell_style(GRN, 13))
            elif not (b == 1 and i in (3, 5)):
                d.box(x + 20, y, bw - 40, 12, "", cell_style(("#FFFFFF", "#6C8EBF")))
        d.text(x, y0 + 205, bw, 26, "2048 rows", 14, "center", "#444444")
        # the row buffer under each bank
        d.box(x + 20, y0 + bh + 30, bw - 40, 40, "row buffer: <b>256</b> words",
              box_style(LAV, 14, "shadow=0;"))
        d.line([(x + bw / 2, y0 + bh), (x + bw / 2, y0 + bh + 30)], wire_style("#6C8EBF", 2))
    # the open row in bank 1
    xb = x0 + bw + gap
    d.line([(xb + bw - 20, y0 + 42 + 4 * 18 + 6), (xb + bw + 25, y0 + 42 + 4 * 18 + 6),
            (xb + bw + 25, y0 + bh + 50), (xb + bw - 20, y0 + bh + 50)],
           wire_style(PURPLE, 3, True))
    # the steps
    y = y0 + bh + 95
    for i, (t, c) in enumerate(((
            "<b>ACTIVATE</b> bank, row: the row into the row buffer", PURPLE),
            ("<b>READ</b>, <b>WRITE</b> a column: in the row buffer, fast", PURPLE),
            ("<b>PRECHARGE</b>: the row back, the bank closed", PURPLE))):
        d.num(x0 + i * 460, y, i + 1)
        d.text(x0 + 40 + i * 460, y - 8, 400, 46, t, 15)
    # the address: 21 bits of a word address
    y = y0 + bh + 170
    d.text(x0, y - 2, 260, 40, "a word's address, 21 bits:", 16)
    fields = (("bank", 2, YEL), ("row", 11, BLU), ("column", 8, GRN))
    x = x0 + 270
    cw = 44
    for name, n, c in fields:
        d.box(x, y, n * cw, 36, f"<b>{name}</b>: {n} bits", cell_style(c, 15))
        x += n * cw
    d.text(x0, y + 44, 1340, 30, "eduSOC: the byte address' bits 22:2; the bank on top, so "
           "a run of words fills a row, then the next row", 14, color="#444444")
    d.save(OUT)


#--------------------------------------------------------------------------
# 2. One write and one read on the pins (from the bench)
#--------------------------------------------------------------------------
CMDS = {"000": "LOAD MODE", "001": "REFRESH", "010": "PRECHARGE", "011": "ACTIVATE",
        "100": "WRITE", "101": "READ", "110": "BURST END", "111": "NOP"}


def read_access():
    """access.csv: t_ns, clk, ce, sdram_clk, cmd, ba, a, dqm, dq, ctrl_drives,
    sdram_drives, vld, rdy; one dict a row"""
    with open(os.path.join(TRACE, "access.csv")) as f:
        rows = list(csv.DictReader(f))
    for r in rows:
        r["t"] = float(r["t_ns"])
    return rows


def changes(rows, key):
    out = []
    for r in rows:
        if not out or out[-1][1] != r[key]:
            out.append((r["t"], r[key]))
        elif out[-1][0] == r["t"]:  # the last word at a time counts
            out[-1] = (r["t"], r[key])
    return out


def segments(ch, t1):
    """(t_begin, t_end, value) from changes, the last one up to t1"""
    return [(t, ch[i + 1][0] if i + 1 < len(ch) else t1, v) for i, (t, v) in enumerate(ch)]


def draw_access():
    rows = read_access()
    t0, t1 = rows[0]["t"], rows[-1]["t"]
    d = Drawing("lab12-access", 1700, 720)
    d.banner("A write, then a read, on the SDRAM pins",
             "from the bench: 54 MHz, one SDRAM clock 18.5 ns; bank 1, row 5, column 9")
    x0, x1 = 170, 1670
    xt = lambda t: x0 + (t - t0) * (x1 - x0) / (t1 - t0)
    ys = {"clk": 130, "cmd": 205, "dq": 290, "vld": 375, "rdy": 435}
    names = {"clk": "<b>SDRAM clock</b>", "cmd": "<b>command</b>", "dq": "<b>DQ</b> (data)",
             "vld": "vld (bus)", "rdy": "rdy (bus)"}
    for k, y in ys.items():
        d.text(15, y, 150, 34, names[k], 15)
    # the clock, its rising edges: the SDRAM looks at the pins there
    clk = [(t, int(v)) for t, v in changes(rows, "sdram_clk")]
    wave(d, clk, t0, t1, xt, ys["clk"], ys["clk"] + 30)
    rises = [t for t, v in clk[1:] if v == 1]
    for t in rises:
        d.line([(xt(t), ys["clk"] + 34), (xt(t), ys["rdy"] + 40)],
               wire_style("#BBBBBB", 1, dashed=True))
    # the commands
    cmd = segments(changes(rows, "cmd"), t1)
    for ta, tb, v in cmd:
        name = CMDS[v]
        c = GRY if name == "NOP" else LAV
        label = "" if name == "NOP" else f"<b>{name}</b>"
        d.box(xt(ta), ys["cmd"], xt(tb) - xt(ta), 34, label, cell_style(c, 13))
    # DQ, coloured by who drives it
    dq = {}
    for r in rows:
        dq[r["t"]] = (r["dq"], r["ctrl_drives"], r["sdram_drives"])
    pts = sorted(dq.items())
    merged = []
    for t, v in pts:
        if not merged or merged[-1][1] != v:
            merged.append((t, v))
    for ta, tb, (v, ctrl, sd) in segments(merged, t1):
        if tb - ta < 0.5:
            continue
        if v == "z":
            d.line([(xt(ta), ys["dq"] + 17), (xt(tb), ys["dq"] + 17)], wire_style("#999999", 2))
        elif v == "x":
            d.box(xt(ta), ys["dq"], xt(tb) - xt(ta), 34, "", cell_style(
                GRY, 12, "fillStyle=hatch;fillColor=#BBBBBB;"))
        else:
            c = YEL if ctrl == "1" else BLU
            d.box(xt(ta), ys["dq"], xt(tb) - xt(ta), 34, f"<b>{v}</b>", cell_style(c, 13))
    for k in ("vld", "rdy"):
        wave(d, [(t, int(v)) for t, v in changes(rows, k)], t0, t1, xt, ys[k], ys[k] + 26)
    # the timing, from the edges the SDRAM saw
    def cmd_at(t):
        return CMDS[next(v for ta, tb, v in cmd if ta <= t < tb)]
    edge = {cmd_at(t): t for t in reversed(rises) if cmd_at(t) != "NOP"}
    act = [t for t in rises if cmd_at(t) == "ACTIVATE"]
    t_rd = edge["READ"]
    yb = ys["rdy"] + 70

    def span(ta, tb, y, label):
        d.line([(xt(ta), y), (xt(tb), y)], wire_style(PURPLE, 2, True, extra="startArrow=classic;"
                                                       "startFill=1;"))
        d.text(xt(ta) - 40, y + 4, xt(tb) - xt(ta) + 80, 26, label, 14, "center", PURPLE)

    span(act[0], edge["WRITE"], yb, "<b>tRCD</b> ≥ 18 ns")
    span(act[1], t_rd, yb, "<b>tRCD</b>")
    t_data = next(t for t in rises if t > t_rd + 30)  # CL 2: two edges on
    span(t_rd, t_data, yb, "<b>CL 2</b>: two clocks")
    d.dot(xt(t_data), ys["dq"] + 34, 7, PURPLE)
    d.text(xt(t_data) + 8, ys["dq"] - 30, 220, 26, "the FPGA takes it here", 13, color=PURPLE)
    # the legend
    yl = yb + 60
    for i, (c, t) in enumerate(((YEL, "the FPGA drives DQ (WRITE)"),
                                (BLU, "the SDRAM drives DQ (READ)"),
                                (("#BBBBBB", "#666666"), "the SDRAM's DQ, changing"),
                                (LAV, "a command, at a rising edge"))):
        d.box(40 + i * 410, yl, 40, 26, "",
              cell_style(c, 12, "fillStyle=hatch;" if i == 2 else ""))
        d.text(90 + i * 410, yl - 2, 320, 30, t, 15)
    d.text(40, yl + 45, 1620, 50,
           "The FPGA changes the pins when the SDRAM clock falls; the SDRAM reads them when it "
           "rises, half a clock later. Between the two: nobody drives DQ.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 3. The controller's state machine, and its refresh timer
#--------------------------------------------------------------------------
def draw_fsm():
    d = Drawing("lab12-fsm", 1600, 700)
    d.banner("sdram_ctrl: one command a state",
             "a state waits its datasheet time, counted in SDRAM clocks, then the next command")
    # power-up: a row
    y = 130
    d.text(40, y, 600, 30, "<b>once, after power-up</b>", 16)
    init = (("S_POWER_UP", "NOP, 200 µs", GRY), ("S_PRECHARGE_ALL", "all banks", LAV),
            ("S_INIT_REFRESH_1", "REFRESH", LAV), ("S_INIT_REFRESH_2", "REFRESH", LAV),
            ("S_LOAD_MODE", "CL 2, one word", LAV))
    w, gap, x = 230, 45, 40
    for i, (s, t, c) in enumerate(init):
        d.box(x, y + 40, w, 70, f"<b>{s}</b><br>{t}", box_style(c, 14))
        if i:
            d.line([(x - gap, y + 75), (x, y + 75)], wire_style(arrow=True))
        x += w + gap
    # the loop
    yi = 340
    xi = 640
    d.line([(40 + 4 * (w + gap) + w / 2, y + 110), (40 + 4 * (w + gap) + w / 2, yi - 30),
            (xi + 110, yi - 30), (xi + 110, yi)], wire_style(arrow=True))
    d.box(xi, yi, 220, 70, "<b>S_IDLE</b><br>all banks closed", box_style(YEL, 14))
    d.box(xi - 520, yi + 150, 230, 70, "<b>S_REFRESH</b><br>tRFC 60 ns", box_style(LAV, 14))
    d.box(xi + 330, yi, 220, 70, "<b>S_ACTIVATE</b><br>tRCD 18 ns", box_style(LAV, 14))
    d.box(xi + 330, yi + 150, 220, 70, "<b>S_READ</b> or <b>S_WRITE</b><br>tRAS 42 ns, tWR",
          box_style(LAV, 14))
    d.box(xi, yi + 150, 220, 70, "<b>S_PRECHARGE</b><br>tRP 18 ns", box_style(LAV, 14))
    d.line([(xi + 220, yi + 35), (xi + 330, yi + 35)], wire_style(arrow=True), "vld")
    d.line([(xi + 440, yi + 70), (xi + 440, yi + 150)], wire_style(arrow=True), "we?")
    d.line([(xi + 330, yi + 185), (xi + 220, yi + 185)], wire_style(arrow=True))
    d.line([(xi + 110, yi + 150), (xi + 110, yi + 70)], wire_style(arrow=True))
    d.line([(xi, yi + 20), (xi - 405, yi + 20), (xi - 405, yi + 150)],
           wire_style(PURPLE, 2, True), "refresh due: first")
    d.line([(xi - 290, yi + 185), (xi - 180, yi + 185), (xi - 180, yi + 50), (xi, yi + 50)],
           wire_style(arrow=True))
    # the refresh timer
    xr = 1260
    d.box(xr, yi - 10, 300, 110, "<b>refresh timer</b><br>counts 843 SDRAM clocks: "
          "15.6 µs, then <b>refresh due</b>", box_style(GRN, 14))
    d.text(xr, yi + 110, 300, 80, "4096 REFRESH in 64 ms. A REFRESH takes the flag back.",
           14, "center", "#444444")
    d.text(40, 610, 1520, 60, "Each access: ACTIVATE, READ or WRITE, PRECHARGE; then idle "
           "again. Four SDRAM clocks a word: 74 ns. A REFRESH goes first when due, "
           "between two accesses.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 4. It forgets: the refresh and what it costs, to scale
#--------------------------------------------------------------------------
def draw_refresh():
    d = Drawing("lab12-refresh", 1500, 560)
    d.banner("It forgets: refresh every row in 64 ms",
             "each bit is a tiny capacitor; its charge leaks away; a REFRESH reads a row and "
             "writes it back")
    # one capacitor that leaks
    x, y = 60, 140
    d.text(x, y, 300, 30, "<b>one bit</b>", 16)
    for i, (lvl, t) in enumerate(((1.0, "written: full"), (0.55, "leaking"),
                                  (1.0, "refreshed: full"))):
        xx = x + i * 150
        d.box(xx, y + 40, 60, 100, "", cell_style(GRY))
        d.box(xx, y + 40 + 100 * (1 - lvl), 60, 100 * lvl, "", cell_style(BLU))
        d.text(xx - 30, y + 145, 120, 40, t, 13, "center")
        if i:
            d.line([(xx - 85, y + 90), (xx - 5, y + 90)], wire_style(arrow=True))
    # the cost bar: 15.6 µs, one REFRESH in it, to scale
    x0, x1, yb = 560, 1440, 180
    d.text(x0, 130, 880, 30, "<b>15.6 µs</b> between two REFRESH commands, to scale", 16)
    d.box(x0, yb, x1 - x0, 50, "accesses: 210 words (74 ns each)", cell_style(YEL, 15))
    rw = (x1 - x0) * 74 / 15625
    d.box(x1 - rw, yb, rw, 50, "", cell_style(LAV))
    d.line([(x1 - rw / 2, yb + 50), (x1 - rw / 2, yb + 85)], wire_style(PURPLE, 2, True,
                                                                         extra="startArrow=classic;endArrow=none;"))
    d.text(x1 - 420, yb + 85, 420, 50, "one REFRESH: 74 ns, <b>0.5 %</b> of the time",
           15, "right", PURPLE)
    # the numbers
    d.text(60, 360, 1380, 120,
           "The datasheet: every row refreshed within <b>64 ms</b>, in <b>4096</b> REFRESH "
           "commands; the SDRAM counts the rows itself. 64 ms / 4096 = <b>15.6 µs</b>. "
           "Miss them and the data fades: the bench's SDRAM model turns a row that waited too "
           "long into x.", 16)
    d.save(OUT)


#--------------------------------------------------------------------------
# 5. The lab: blocks
#--------------------------------------------------------------------------
def draw_blocks():
    d = Drawing("lab12-blocks", 1600, 560)
    d.banner("lab_12: write 8 MB, read it back, count the errors",
             "no CPU; one clock, 108 MHz; the SDRAM at 54 MHz")
    d.box(170, 110, 1060, 330, "",
          "rounded=0;whiteSpace=wrap;html=1;fillColor=#FEFCEF;strokeColor=#000000;strokeWidth=2;")
    d.text(185, 405, 400, 30, "<b>GW2AR-18 FPGA</b>", 14, color="#555555")
    d.text(20, 160, 90, 40, "<b>S1</b>:<br>test again", 14)
    d.pin(110, 165, 88, h=34)
    d.box(200, 140, 260, 90, "<b>sdram_tester</b><br>a pattern into every word, then "
          "compare", box_style(YEL, 15))
    d.box(560, 140, 260, 90, "<b>sdram_ctrl</b> (eduSOC)<br>commands, refresh",
          box_style(LAV, 15))
    d.box(200, 300, 260, 90, "<b>sdram_printer</b><br>one line of text", box_style(YEL, 15))
    d.box(560, 300, 260, 90, "<b>uart_tx</b> (lab 7)<br>115200 baud", box_style(LAV, 15))
    d.line([(150, 182), (200, 182)], wire_style(arrow=True))
    d.line([(460, 170), (560, 170)], wire_style(arrow=True), "vld, addr, we")
    d.line([(560, 205), (460, 205)], wire_style(arrow=True), "rdy, rdat")
    d.line([(330, 230), (330, 300)], wire_style(arrow=True), "errors, ms")
    d.line([(460, 345), (560, 345)], wire_style(arrow=True), "text")
    # the SDRAM: inside the package
    d.box(1270, 115, 310, 140, "<b>SDRAM</b>, 8 MB<br>in the FPGA's package; its own pins",
          box_style(BLU, 15))
    d.line([(820, 165), (1270, 165)], wire_style("#000000", 3), "clock, command, address, DQM")
    d.line([(820, 215), (1270, 215)], wire_style("#000000", 3, True,
                                                 extra="startArrow=classic;startFill=1;"),
           "DQ: 32 bits, both ways")
    d.pin(1190, 328, 69, h=34)
    d.line([(820, 345), (1190, 345)], wire_style(arrow=True))
    d.box(1300, 300, 280, 90, "<b>PC</b><br>over the BL616, USB-C", box_style(BLU, 15))
    d.line([(1230, 345), (1300, 345)], wire_style(arrow=True))
    d.box(880, 280, 230, 60, "LED0 pass · LED1 fail", box_style(GRN, 13))
    d.line([(400, 230), (400, 260), (995, 260), (995, 280)], wire_style(arrow=True))
    d.text(40, 470, 1520, 60, "SDRAM: 8 MB, pattern 1: written, read back, 0 errors, "
           "350 ms", 16, "center", extra="fontFamily=Courier New;")
    d.save(OUT)


#--------------------------------------------------------------------------
# 6. Part 2: closed page vs open page, the same 3 reads on a time line, one
#    box an SDRAM clock (as sdram_ctrl sends them: the next request comes
#    after rdy, CL + 1 clocks after the READ)
#--------------------------------------------------------------------------
def draw_open_page():
    d = Drawing("lab12-open-page", 1700, 560)
    d.banner("Open page: keep the row, skip ACTIVATE and PRECHARGE",
             "3 reads, one SDRAM clock (18.5 ns) a box; the word comes 2 clocks after its READ")
    cw, x0 = 66, 330
    lanes = (
        ("<b>closed page</b><br>every access", ["ACT", "READ", "", "PRE", ""] * 3, LAV, 15),
        ("<b>open page, hit</b><br>the row is open", ["READ", "", "", ""] * 3, GRN, 12),
        ("<b>open page, miss</b><br>another row open", ["PRE", "ACT", "READ", "", "", ""] * 3,
         ("#F8CECC", "#B85450"), 18),
    )
    for i in range(18):  # the clock numbers
        d.text(x0 + i * cw, 105, cw, 24, str(i), 13, "center", "#666666")
    for k, (name, cmds, c, n) in enumerate(lanes):
        y = 140 + k * 110
        d.text(20, y, 300, 56, name, 16)
        for i, cmd in enumerate(cmds):
            fill = c if cmd else ("#FFFFFF", "#CCCCCC")
            if cmd == "READ":
                fill = YEL
            d.box(x0 + i * cw, y, cw, 46, f"<b>{cmd}</b>" if cmd else "", cell_style(fill, 13))
            if cmd == "READ":  # the word, CL = 2 clocks later
                d.box(x0 + (i + 2) * cw + 8, y + 50, cw - 16, 18, "word", cell_style(BLU, 11))
        d.text(x0 + n * cw + 10, y, 140, 46, f"<b>{n}</b> clocks", 16, color=c[1])
    d.text(40, 470, 1620, 70,
           "A <b>hit</b> is READ and CL only: 4 clocks a read, 2 a write (closed page: 5 and 4). "
           "A <b>miss</b> pays PRECHARGE and ACTIVATE first: 6 clocks a read, more than closed "
           "page. The row buffer is a cache: open page wins when most accesses hit.", 16)
    d.save(OUT)


#--------------------------------------------------------------------------
# 7. Part 2: where the bank bits sit in the address (BANK_INTERLEAVE)
#--------------------------------------------------------------------------
def draw_interleave():
    d = Drawing("lab12-interleave", 1600, 560)
    d.banner("Bank interleave: the next 1 KB row in the next bank",
             "two areas in turn: code at 0, data 65 KB on; each bank keeps one row open")
    rows = (("bank on top (default)", (("bank", 2, YEL), ("row", 11, BLU), ("column", 8, GRN)),
             "code and data: both in <b>bank 0</b>, rows 0 and 65: each access closes the "
             "other's row", ("#F8CECC", "#B85450"), (0, 0)),
            ("BANK_INTERLEAVE = 1", (("row", 11, BLU), ("bank", 2, YEL), ("column", 8, GRN)),
             "code in <b>bank 0</b>, data in <b>bank 1</b>: both rows stay open, the "
             "accesses hit", GRN, (0, 1)))
    for k, (name, fields, text, c, banks) in enumerate(rows):
        y = 120 + k * 200
        d.text(30, y, 260, 40, f"<b>{name}</b>", 16)
        x = 300
        for f, n, fc in fields:
            d.box(x, y, n * 30, 36, f"<b>{f}</b> {n}", cell_style(fc, 14))
            x += n * 30
        for b in range(4):  # the banks, the open rows in them
            xb = 300 + b * 160
            d.box(xb, y + 60, 140, 70, f"bank {b}", box_style(BLU, 14, "shadow=0;verticalAlign=top;"))
        for who, b, col in (("code", banks[0], PURPLE), ("data", banks[1], "#B85450")):
            xb = 300 + b * 160 + (10 if who == "code" or banks[0] != banks[1] else 75)
            d.box(xb, y + 90, 55, 30, who, cell_style(("#FFFFFF", col), 13))
        d.text(980, y + 55, 590, 80, text, 16, color=c[1])
    d.save(OUT)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    draw_inside()
    draw_access()
    draw_fsm()
    draw_refresh()
    draw_blocks()
    draw_open_page()
    draw_interleave()
