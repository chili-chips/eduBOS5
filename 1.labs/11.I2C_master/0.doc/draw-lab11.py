#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 11, as draw.io files (lab11-*.drawio). Two of them
# come from the bench: one EDID read on the wire (edid_read.csv) and clock
# stretching (stretch.csv), from TRACE=1 bash 2.sim/run-sim.sh.
#
#   python3 0.doc/draw-lab11.py [trace_dir] [out_dir]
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
YEL = ("#FFF2CC", "#D6B656")  # the master: logic, bus activity
BLU = ("#DAE8FC", "#6C8EBF")  # hardware, the device
GRN = ("#D5E8D4", "#82B366")  # outputs
LAV = ("#E1D5E7", "#9673A6")  # START, STOP; the engine
GRY = ("#F5F5F5", "#666666")  # spare
DARK = ("#2B2B2B", "#000000")  # chips that are not ours
PURPLE = "#9033D6"
M_COL = "#B85450"  # the master's pull
S_COL = "#3D6FB6"  # the device's pull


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


def read_trace(name):
    rows = []
    with open(os.path.join(TRACE, name)) as f:
        for r in csv.reader(f):
            if r and not r[0].startswith("t_ns"):
                rows.append((float(r[0]), *[int(c == "1") for c in r[1:7]]))
    return rows


def signal(rows, k):
    """the changes of column k: [(t, value)]"""
    out = []
    for r in rows:
        if not out or out[-1][1] != r[k]:
            out.append((r[T], r[k]))
    return out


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


def decode(rows):
    """the bus as slots: (kind, t_begin, t_end, value): kind S, P (START,
    STOP) or bit; t_begin, t_end: the bit's SCL rise and fall"""
    scl, sda = signal(rows, SCL), signal(rows, SDA)
    rises = [t for t, v in scl[1:] if v == 1]  # [0] is the start value, no edge
    falls = [t for t, v in scl[1:] if v == 0]
    if scl[0][1] == 1:
        rises = [rows[0][T]] + rises
    slots = []
    for r in rises:
        f = next((t for t in falls if t > r), rows[-1][T] + 1)
        moves = [(t, v) for t, v in sda[1:] if r < t < f]
        if moves:
            slots.append(("S" if moves[0][1] == 0 else "P", moves[0][0], moves[0][0], None))
        else:
            slots.append(("bit", r, f, at(sda, r + 1)))
    return slots


#--------------------------------------------------------------------------
# 1. The bus: two wires, pull-ups, devices that only pull low
#--------------------------------------------------------------------------
def draw_bus():
    d = Drawing("lab11-bus", 1400, 600)
    d.banner("Pull low, or let go",
             "two wires, many devices; a resistor lifts each line, any device can pull it down")
    ys, yd = 250, 310  # SCL, SDA
    # 3.3 V and the two pull-ups
    d.line([(80, 125), (330, 125)], wire_style("#000000", 3))
    d.text(340, 110, 90, 30, "<b>3.3 V</b>", 15)
    for x, y in ((170, ys), (120, yd)):
        d.line([(x, 125), (x, 150)], wire_style())
        d.box(x - 12, 150, 24, 60, "", cell_style(GRY))
        d.line([(x, 210), (x, y)], wire_style())
        d.dot(x, y)
    d.text(196, 160, 160, 40, "2.2k each: the pull-ups", 14)
    d.line([(170, ys), (1080, ys)], wire_style("#000000", 3))
    d.line([(120, yd), (1080, yd)], wire_style("#000000", 3))
    d.text(1090, ys - 15, 80, 30, "<b>SCL</b>", 17)
    d.text(1090, yd - 15, 80, 30, "<b>SDA</b>", 17)
    # the devices
    devs = ((360, "<b>FPGA</b><br>the master: makes SCL", YEL),
            (600, "<b>monitor</b><br>its EDID at <b>0x50</b>", BLU),
            (840, "another device<br>at its own address", GRY))
    for x, t, c in devs:
        d.box(x, 400, 200, 90, t, box_style(c, 16, "dashed=1;" if c == GRY else ""))
        for xx, y in ((x + 60, ys), (x + 140, yd)):
            d.line([(xx, 400), (xx, y)], wire_style("#000000", 2))
            d.dot(xx, y)
    # inside a pin: a switch to ground
    px = 1190
    d.box(px - 10, 150, 200, 330, "", box_style(GRY, extra="shadow=0;"))
    d.text(px, 158, 180, 30, "<b>inside each pin</b>", 15, "center")
    d.line([(px + 90, 200), (px + 90, 280)], wire_style("#000000", 2))
    d.dot(px + 90, 280)
    d.line([(px + 90, 280), (px + 125, 320)], wire_style("#000000", 3))
    d.line([(px + 90, 330), (px + 90, 360)], wire_style("#000000", 2))
    for i, w in enumerate((40, 26, 12)):
        d.line([(px + 90 - w / 2, 360 + i * 8), (px + 90 + w / 2, 360 + i * 8)],
               wire_style("#000000", 2))
    d.text(px, 196, 80, 24, "the line", 13, "center")
    d.text(px, 395, 180, 70, "closed: <b>low</b><br>open: let go, the resistor makes it "
           "<b>high</b>", 14, "center")
    # wired-AND
    d.text(20, 520, 1360, 60,
           "Anyone pulls: the line is <b>0</b>. Everyone lets go: <b>1</b>. Nobody drives "
           "high, so two devices never fight (a <b>wired-AND</b>). The address picks who answers.",
           17, "center")
    d.save(OUT)


#--------------------------------------------------------------------------
# 2. One EDID read on the wire (from the bench)
#--------------------------------------------------------------------------
def draw_transaction():
    rows = read_trace("edid_read.csv")
    t_first = rows[0][T]
    rows = [(t_first - 6000, 1, 0, 0, 1, 0, 0)] + rows  # before the START: idle
    slots = decode(rows)
    t0, t1 = t_first - 5000, rows[-1][T] + 5000
    d = Drawing("lab11-transaction", 1700, 560)
    d.banner("Read the EDID: write where, then read",
             f"from the bench, 100 kHz: one SCL clock a bit, 10 µs; the whole read takes "
             f"{(rows[-1][T] - t_first) / 1000:.0f} µs")
    x0, x1 = 90, 1680
    xt = lambda t: x0 + (t - t0) * (x1 - x0) / (t1 - t0)
    ys, yd = 130, 200
    d.text(15, ys, 70, 30, "<b>SCL</b>", 16)
    d.text(15, yd, 70, 30, "<b>SDA</b>", 16)
    wave(d, signal(rows, SCL), t0, t1, xt, ys, ys + 30)
    wave(d, signal(rows, SDA), t0, t1, xt, yd, yd + 30)
    # the strip: what each part is, and who drives SDA
    y = 270
    bits, n_byte, reading = [], 0, False
    labels = {0: ("<b>a0</b>: 0x50 + W", YEL), 1: ("<b>00</b>: from byte 0", YEL),
              2: ("<b>a1</b>: 0x50 + R", YEL), 3: ("<b>00</b>: byte 0", BLU),
              4: ("<b>ff</b>: byte 1", BLU)}
    for kind, ta, tb, v in slots:
        if kind in ("S", "P"):
            name = "P" if kind == "P" else ("S" if n_byte == 0 else "Sr")
            d.box(xt(ta) - 14, y, 28, 34, f"<b>{name}</b>", cell_style(LAV, 14))
            bits = []
            continue
        bits.append((ta, tb, v))
        d.text(xt((ta + tb) / 2) - 10, yd + 34, 20, 18, str(v), 11, "center", "#444444")
        if len(bits) == 8:
            label, c = labels[n_byte]
            half = (bits[1][0] - bits[0][0]) / 2
            d.box(xt(bits[0][0] - half * 0.9), y, xt(bits[7][1]) - xt(bits[0][0] - half * 0.9) +
                  half * 0.1 * (x1 - x0) / (t1 - t0), 34, label, cell_style(c, 14))
            reading = (n_byte >= 2)
        if len(bits) == 9:
            ack = "A" if v == 0 else "N"
            c = YEL if (n_byte >= 3) else BLU  # the receiver answers
            half = (bits[1][0] - bits[0][0]) / 2
            d.box(xt(ta - half * 0.9), y, xt(tb) - xt(ta - half * 0.9), 34, f"<b>{ack}</b>",
                  cell_style(c, 14))
            bits = []
            n_byte += 1
    # the two steps
    s_r = [ta for kind, ta, tb, v in slots if kind == "S"][1]
    d.line([(xt(t_first), 330), (xt(s_r) - 20, 330)], wire_style(PURPLE, 2, True))
    d.num(xt(t_first) - 15, 340, 1)
    d.text(xt(t_first) + 20, 338, 520, 36, "<b>write</b>: the offset, where to read from", 15)
    d.line([(xt(s_r), 330), (xt(rows[-1][T]), 330)], wire_style(PURPLE, 2, True))
    d.num(xt(s_r) - 15, 340, 2)
    d.text(xt(s_r) + 20, 338, 640, 36, "<b>read</b>: a repeated START keeps the bus; "
           "a NACK says enough", 15)
    # the legend
    yl = 420
    for i, (c, t) in enumerate(((YEL, "the master (FPGA) drives SDA"),
                                (BLU, "the monitor drives SDA"),
                                (LAV, "START, repeated START, STOP"))):
        d.box(40 + i * 420, yl, 40, 26, "", cell_style(c))
        d.text(90 + i * 420, yl - 2, 320, 30, t, 15)
    d.text(40, 470, 1620, 60,
           "Every byte is 9 clocks: 8 bits, then the receiver's answer, <b>A</b> (ACK, SDA "
           "low) or <b>N</b> (NACK, let go). The bench reads 2 bytes here; the lab "
           "reads all 128 the same way.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 3. The rules on the wire: START, STOP; clock stretching (from the bench)
#--------------------------------------------------------------------------
def draw_rules():
    d = Drawing("lab11-rules", 1600, 600)
    d.banner("SDA changes while SCL is low", "two exceptions mark a transfer; a slow device may "
             "hold SCL low")
    rows = read_trace("edid_read.csv")
    rows = [(rows[0][T] - 6000, 1, 0, 0, 1, 0, 0)] + rows
    scl, sda = signal(rows, SCL), signal(rows, SDA)
    t_s = rows[1][T]  # the START
    t_p = rows[-1][T]  # the STOP

    def window(px, pw, ta, tb, title):
        xt = lambda t: px + 70 + (t - ta) * (pw - 90) / (tb - ta)
        d.text(px, 118, pw, 28, title, 16, "center")
        # SCL high: SDA steady (shaded)
        rises = [t for t, v in scl if v == 1]
        for r in [ta] + rises:
            if at(scl, r) != 1:
                continue
            f = next((t for t, v in scl if v == 0 and t > r), tb)
            a, b = max(r, ta), min(f, tb)
            if b > a:
                d.box(xt(a), 150, xt(b) - xt(a), 160, "",
                      "rounded=0;html=1;fillColor=#E8F5E9;strokeColor=none;")
        d.text(px, 170, 60, 30, "<b>SCL</b>", 15)
        d.text(px, 250, 60, 30, "<b>SDA</b>", 15)
        wave(d, scl, ta, tb, xt, 170, 200)
        wave(d, sda, ta, tb, xt, 250, 280)
        return xt

    # panel 1: a START and a STOP
    d.box(20, 105, 1000, 355, "", box_style(GRY, extra="shadow=0;"))
    xt = window(30, 470, t_s - 6000, t_s + 26000, "a <b>START</b>, then data bits")
    d.dot(xt(t_s), 265, 7, PURPLE)
    d.text(xt(t_s) - 60, 320, 200, 50, "<b>START</b>: SDA falls,<br>SCL high", 15, "center",
           PURPLE)
    xt2 = window(530, 470, t_p - 26000, t_p + 6000, "data bits, then a <b>STOP</b>")
    d.dot(xt2(t_p), 265, 7, PURPLE)
    d.text(xt2(t_p) - 140, 320, 200, 50, "<b>STOP</b>: SDA rises,<br>SCL high", 15, "center",
           PURPLE)
    d.box(40, 404, 30, 22, "", "rounded=0;html=1;fillColor=#E8F5E9;strokeColor=#82B366;")
    d.text(80, 380, 920, 70, "SCL high: SDA holds still, the receiver reads it. "
           "SCL low: SDA may change, to the next bit.", 15)
    # panel 2: clock stretching
    rows = read_trace("stretch.csv")
    s_ch = signal(rows, SCL_S)
    t_h0 = next(t for t, v in s_ch[1:] if v == 1)  # the device starts to hold SCL
    t_h1 = next(t for t, v in s_ch if t > t_h0 and v == 0)  # and lets go
    t_go = next(r[T] for r in rows if r[T] > t_h0 and r[SCL_M] == 0)  # the master lets go
    ta, tb = t_h0 - 8000, t_h1 + 14000
    px, pw = 1040, 540
    d.box(px - 10, 105, pw + 10, 355, "", box_style(GRY, extra="shadow=0;"))
    d.text(px, 118, pw, 28, "<b>clock stretching</b>: after an ACK", 16, "center")
    xt = lambda t: px + 130 + (t - ta) * (pw - 150) / (tb - ta)
    d.box(xt(t_go), 150, xt(t_h1) - xt(t_go), 230, "",
          "rounded=0;html=1;fillColor=#DAE8FC;strokeColor=none;opacity=70;")
    d.text(px, 170, 120, 30, "<b>SCL</b>", 15)
    wave(d, signal(rows, SCL), ta, tb, xt, 170, 200)

    def pulls(k, y, color, label):  # a bar while k pulls SCL low
        d.text(px, y - 4, 125, 30, label, 13, color=color)
        ch = signal(rows, k)
        edges = [ta] + [t for t, v in ch if ta < t < tb] + [tb]
        for a, b in zip(edges, edges[1:]):
            if at(ch, (a + b) / 2) == 1:
                d.box(xt(a), y, xt(b) - xt(a), 22, "", cell_style((color, color)))

    pulls(SCL_M, 250, M_COL, "master pulls low")
    pulls(SCL_S, 310, S_COL, "device pulls low")
    d.text(xt(t_go) - 30, 385, xt(t_h1) - xt(t_go) + 60, 60,
           "the master let go;<br>the device still holds:<br><b>the master waits</b>", 13,
           "center")
    d.text(30, 480, 1540, 90,
           "From the bench, 100 kHz: after the ACK bit, the bench's device holds SCL low for "
           f"{(t_h1 - t_h0) / 1000:.0f} µs. The master counts SCL high only once it sees the "
           "line high, so the high phase keeps its full length.", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 4. The EDID's 128 bytes, to scale
#--------------------------------------------------------------------------
def draw_edid():
    d = Drawing("lab11-edid", 1500, 600)
    d.banner("The EDID: 128 bytes", "the lab uses the coloured ones, and adds up all 128")
    name = "eduSOC-MON"
    cells = {}
    hdr = ["00", "ff", "ff", "ff", "ff", "ff", "ff", "00"]
    for i in range(8):
        cells[i] = (hdr[i], GRN)
    cells[8], cells[9] = ("14", LAV), ("95", LAV)
    nd = 72  # the bench's name descriptor: the second
    for i, b in enumerate(("00", "00", "00", "fc", "00")):
        cells[nd + i] = (f"<b>{b}</b>" if b == "fc" else b, YEL)
    for i in range(13):
        ch = name[i] if i < len(name) else ("0a" if i == len(name) else "20")
        cells[nd + 5 + i] = (ch, YEL)
    cells[127] = ("<b>sum</b>", BLU)
    cw, ch, gx, gy = 52, 44, 60, 140
    for i in range(128):
        r, c = divmod(i, 16)
        t, col = cells.get(i, ("", GRY))
        in_desc = 54 <= i < 126 and i not in cells
        d.box(gx + c * cw, gy + r * ch, cw, ch, t,
              cell_style(col, 14, "dashed=1;" if in_desc else ""))
    for r in range(8):
        d.text(gx - 50, gy + r * ch, 44, ch, f"{16 * r}", 12, "right", "#888888")
    # the four descriptors: a bracket each
    for k in range(4):
        a, b = 54 + 18 * k, 54 + 18 * k + 17
        ra, ca = divmod(a, 16)
        d.text(gx + ca * cw, gy + ra * ch - 2, 30, 14, f"<b>{k + 1}</b>", 10, "left", "#666666")
    # the callouts
    lx = gx + 16 * cw + 40
    items = ((GRN, "<b>header</b>, bytes 0-7: every EDID starts so"),
             (LAV, "<b>maker</b>, bytes 8-9: three letters, 5 bits each: <b>EDU</b>"),
             (GRY, "<b>4 descriptors</b> of 18 bytes, 54-125 (dashed)"),
             (YEL, "<b>the name</b>: the descriptor that starts <b>00 00 00 fc</b>; "
                   "13 characters, ended by 0a"),
             (BLU, "<b>checksum</b>, byte 127: all 128 bytes add up to <b>00</b>"))
    for i, (c, t) in enumerate(items):
        d.box(lx, gy + 10 + i * 70, 34, 34, "", cell_style(c, extra="dashed=1;" if c == GRY else ""))
        d.text(lx + 46, gy + i * 70, 1500 - lx - 70, 56, t, 15)
    d.text(gx, gy + 8 * ch + 14, 1400, 40,
           "The bench's EDID (eduSOC's): its name is in descriptor 2. A real monitor's may sit "
           "in another: the lab looks at all four.", 14, color="#555555")
    d.save(OUT)


#--------------------------------------------------------------------------
# 5. The chip and its state machine
#--------------------------------------------------------------------------
def draw_blocks():
    d = Drawing("lab11-blocks", 1600, 760)
    d.banner("lab_11: ask the monitor, print the answer",
             "no CPU; one clock, 108 MHz; the engine makes SCL by counting")
    d.box(170, 110, 1060, 330, "",
          "rounded=0;whiteSpace=wrap;html=1;fillColor=#FEFCEF;strokeColor=#000000;strokeWidth=2;")
    d.text(185, 405, 400, 30, "<b>GW2AR-18 FPGA</b>", 14, color="#555555")
    d.text(20, 160, 90, 40, "<b>S1</b>:<br>read again", 14)
    d.pin(110, 165, 88, h=34)
    d.box(200, 140, 260, 90, "<b>edid_reader</b><br>the state machine; sums, finds the name",
          box_style(YEL, 15))
    d.box(560, 140, 260, 90, "<b>i2c_engine</b><br>START, a byte, ACK, STOP", box_style(LAV, 15))
    d.box(200, 300, 260, 90, "<b>edid_printer</b><br>one line of text", box_style(YEL, 15))
    d.box(560, 300, 260, 90, "<b>uart_tx</b> (lab 7)<br>115200 baud", box_style(LAV, 15))
    d.line([(150, 182), (200, 182)], wire_style(arrow=True))
    d.line([(460, 170), (560, 170)], wire_style(arrow=True), "go, op")
    d.line([(560, 205), (460, 205)], wire_style(arrow=True), "done, byte")
    d.line([(330, 230), (330, 300)], wire_style(arrow=True), "edid")
    d.line([(460, 345), (560, 345)], wire_style(arrow=True), "text")
    # the pins and the world
    d.pin(1190, 145, 53, h=34)
    d.pin(1190, 195, 52, h=34)
    d.text(1100, 136, 80, 22, "SCL", 13, "center")
    d.text(1100, 186, 80, 22, "SDA", 13, "center")
    d.line([(820, 162), (1190, 162)], wire_style("#000000", 2))
    d.line([(820, 212), (1190, 212)], wire_style("#000000", 2))
    d.box(1300, 130, 280, 120, "<b>monitor</b><br>HDMI cable, DDC pins 15 and 16; EDID at 0x50",
          box_style(DARK, 15, "fontColor=#FFFFFF;"))
    d.line([(1230, 162), (1300, 162)], wire_style("#000000", 2))
    d.line([(1230, 212), (1300, 212)], wire_style("#000000", 2))
    d.pin(1190, 328, 69, h=34)
    d.line([(820, 345), (1190, 345)], wire_style(arrow=True))
    d.box(1300, 300, 280, 90, "<b>PC</b><br>over the BL616, USB-C", box_style(BLU, 15))
    d.line([(1230, 345), (1300, 345)], wire_style(arrow=True))
    d.box(880, 280, 230, 60, "LED0 answer · LED1 checksum<br>LED5 bus busy", box_style(GRN, 13))
    d.line([(400, 230), (400, 260), (995, 260), (995, 280)], wire_style(arrow=True))
    # the state machine, as a row
    y = 490
    d.text(20, y - 30, 900, 30, "<b>edid_reader</b>: one engine op a state", 17)
    states = (("S_START", "START", LAV), ("S_ADDR_W", "a0", YEL), ("S_OFFSET", "00", YEL),
              ("S_RESTART", "START", LAV), ("S_ADDR_R", "a1", YEL), ("S_READ", "a byte in", BLU),
              ("S_ANSWER", "ACK / NACK", YEL), ("S_STOP", "STOP", LAV))
    w, gap, x = 160, 30, 40
    xs = []
    for i, (s, t, c) in enumerate(states):
        d.box(x, y, w, 70, f"<b>{s}</b><br>{t}", box_style(c, 14))
        xs.append(x)
        if i:
            d.line([(x - gap, y + 35), (x, y + 35)], wire_style(arrow=True))
        x += w + gap
    # the loop: 128 bytes
    xr, xa = xs[5], xs[6]
    d.line([(xa + w / 2, y + 70), (xa + w / 2, y + 110), (xr + w / 2, y + 110), (xr + w / 2, y + 70)],
           wire_style(arrow=True), "ACK: bytes 0-126")
    # no ACK: from each of the three writes to the STOP
    for k in (1, 2, 4):
        d.line([(xs[k] + w / 2, y), (xs[k] + w / 2, y - 25)], wire_style("#B85450", 2, dashed=True))
    d.line([(xs[1] + w / 2, y - 25), (xs[7] + w / 2, y - 25), (xs[7] + w / 2, y)],
           wire_style("#B85450", 2, True, True), "no ACK to a0, 00 or a1: no monitor")
    d.text(40, y + 130, 1520, 60,
           "Each state: pulse go with its op, wait for done. The device answers ACK; we answer "
           "ACK to bytes 0-126, NACK to byte 127.", 15)
    d.save(OUT)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    draw_bus()
    draw_transaction()
    draw_rules()
    draw_edid()
    draw_blocks()
