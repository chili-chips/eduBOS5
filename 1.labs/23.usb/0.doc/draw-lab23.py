#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 23, as draw.io files (lab23-*.drawio): the external
# circuits between the Tang Nano 20K's header and the USB connector.
#   lab23-part1-host:   part 1, a low- and full-speed host port
#   lab23-part2-hsphy:  part 2, the high-speed soft PHY (a design to verify)
#
#   python3 0.doc/draw-lab23.py [out_dir]
#
# out_dir: default 0.doc. Then export each to PNG with draw.io
# (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # notes
BLU = ("#DAE8FC", "#6C8EBF")  # the board
GRN = ("#D5E8D4", "#82B366")  # the connector
LAV = ("#E1D5E7", "#9673A6")  # chips on the add-on
RED = ("#F8CECC", "#B85450")  # to verify
GRY = ("#F5F5F5", "#666666")  # not fitted
PURPLE = "#9033D6"
DP_COL = "#1F5FAD"  # D+
DM_COL = "#B85450"  # D-
PWR_COL = "#C55A11"  # VBUS, 5 V


def box_style(c, fs=16, extra=""):
    return (f"rounded=1;arcSize=6;whiteSpace=wrap;html=1;fillColor={c[0]};strokeColor={c[1]};"
            f"strokeWidth=2;fontSize={fs};{FONT}{extra}")


def text_style(fs=16, align="left", color="#000000", extra=""):
    return (f"text;html=1;whiteSpace=wrap;strokeColor=none;fillColor=none;{FONT}"
            f"fontSize={fs};align={align};verticalAlign=middle;fontColor={color};{extra}")


def wire_style(color="#000000", width=2, dashed=False):
    d = "dashed=1;" if dashed else ""
    return (f"endArrow=none;html=1;rounded=0;strokeWidth={width};strokeColor={color};{d}"
            f"fontSize=14;{FONT}")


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

    def line(self, pts, color="#000000", width=2, dashed=False):
        i = self._id()
        mid = "".join(f'<mxPoint x="{x:.1f}" y="{y:.1f}" />' for x, y in pts[1:-1])
        arr = f'<Array as="points">{mid}</Array>' if mid else ""
        self.cells.append(
            f'<mxCell id="{i}" value="" style="{wire_style(color, width, dashed)}" '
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

    def dot(self, x, y, r=5, color="#000000"):
        self.box(x - r, y - r, 2 * r, 2 * r, "",
                 f"ellipse;html=1;aspect=fixed;fillColor={color};strokeColor={color};")

    def pin(self, x, y, n, w=46, h=36, fill="#0050EF", stroke="#001DBC", fc="#FFFFFF"):
        # an FPGA pin, or a supply pin, at (x, y) top left
        self.box(x, y, w, h, f"<b>{n}</b>",
                 f"rounded=0;whiteSpace=wrap;html=1;fillColor={fill};strokeColor={stroke};"
                 f"fontColor={fc};fontSize=15;{FONT}")

    # IEC resistor: a rectangle; ends at (x +- 30, y) or (x, y +- 30)
    def res_h(self, x, y, name, value, color="#000000", dnp=False, star=False):
        fill = GRY[0] if dnp else "#FFFFFF"
        dash = "dashed=1;" if dnp else ""
        self.box(x - 30, y - 9, 60, 18, "",
                 f"rounded=0;html=1;fillColor={fill};strokeColor={color};strokeWidth=2;{dash}")
        mark = " ★" if star else ""
        self.text(x - 70, y - 40, 140, 26, f"<b>{name}</b> {value}{mark}", fs=14, align="center")

    def res_v(self, x, y, name, value, color="#000000", dnp=False, star=False, left=False):
        fill = GRY[0] if dnp else "#FFFFFF"
        dash = "dashed=1;" if dnp else ""
        self.box(x - 9, y - 30, 18, 60, "",
                 f"rounded=0;html=1;fillColor={fill};strokeColor={color};strokeWidth=2;{dash}")
        mark = " ★" if star else ""
        tx = x - 150 if left else x + 14
        self.text(tx, y - 22, 136, 44, f"<b>{name}</b><br>{value}{mark}", fs=14,
                  align="right" if left else "left")

    def cap_v(self, x, y, name, value):  # plates at y -+ 5; leads to y -+ 25
        self.line([(x, y - 25), (x, y - 5)])
        self.line([(x - 18, y - 5), (x + 18, y - 5)], width=3)
        self.line([(x - 18, y + 5), (x + 18, y + 5)], width=3)
        self.line([(x, y + 5), (x, y + 25)])
        self.text(x + 22, y - 22, 120, 44, f"<b>{name}</b><br>{value}", fs=14)

    def gnd(self, x, y):  # from (x, y) down
        self.line([(x, y), (x, y + 12)])
        self.line([(x - 14, y + 12), (x + 14, y + 12)], width=2)
        self.line([(x - 9, y + 18), (x + 9, y + 18)], width=2)
        self.line([(x - 4, y + 24), (x + 4, y + 24)], width=2)

    def flag(self, x, y, name, color="#000000", left=False):  # a net name at a wire end
        w = 12 + 9 * len(name)
        bx = x - w if left else x
        self.box(bx, y - 13, w, 26, f"<b>{name}</b>",
                 f"shape=hexagon;perimeter=hexagonPerimeter2;size=0.15;whiteSpace=wrap;html=1;"
                 f"fillColor=#FFFFFF;strokeColor={color};fontColor={color};fontSize=13;{FONT}")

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


def board(d, x, y, w, h, title, rows):
    # the Tang Nano 20K's header: rows of (y, pin, signal, io and bank, kind)
    d.box(x, y, w, h, "", box_style(BLU))
    d.text(x + 10, y + 8, w - 20, 50, title, fs=15, align="center")
    px = x + w - 46
    for ry, p, sig, io, kind in rows:
        if kind == "pwr":
            d.pin(px, ry - 18, p, fill="#E51400", stroke="#B20000")
        elif kind == "gnd":
            d.pin(px, ry - 18, p, fill="#000000", stroke="#000000")
        else:
            d.pin(px, ry - 18, p)
        d.text(x + 10, ry - 20, w - 66, 40,
               f"<b>{sig}</b><br><span style=\"font-size:12px\">{io}</span>", fs=14, align="right")
    return x + w


#--------------------------------------------------------------------------
# Part 1: a low- and full-speed host port
#--------------------------------------------------------------------------
def part1():
    d = Drawing("lab23-part1-host", 1600, 1150)
    d.banner("Part 1: a USB host port for keyboards and gamepads",
             "Low speed (1.5 Mb/s) and full speed (12 Mb/s): two plain 3.3 V pins, "
             "a few resistors, a power switch")
    rows = [
        (190, "3V3", "+3.3 V", "the board's regulator", "pwr"),
        (430, "41", "usb_dp", "IOB43A, bank 4, LVCMOS33", "io"),
        (610, "42", "usb_dm", "IOB42B, bank 4, LVCMOS33", "io"),
        (730, "31", "vbus_en", "IOB18A, bank 5: 1 = power on", "io"),
        (820, "77", "vbus_flt_n", "IOT30A, bank 1: 0 = overcurrent", "io"),
        (920, "5V", "+5 V", "from the board's USB-C", "pwr"),
        (1010, "GND", "ground", "", "gnd"),
    ]
    bx = board(d, 40, 120, 320, 940,
               "<b>Tang Nano 20K header</b><br><span style=\"font-size:12px\">"
               "HDMI build: the LCD pins are free (unplug the LCD)</span>", rows)
    d.gnd(bx + 20, 1010)
    d.line([(bx, 1010), (bx + 20, 1010)])

    # D+ and D-: a series resistor, a 15 k pull-down, the ESD array, the socket
    jx = 1320
    for y, c, n, rs, rpd in ((430, DP_COL, "D+", "RS1", "RPD1"), (610, DM_COL, "D−", "RS2", "RPD2")):
        d.line([(bx, y), (450, y)], c, 3)
        d.res_h(480, y, rs, "22 Ω", c)
        d.line([(510, y), (jx, y)], c, 3)
        d.dot(620, y, color=c)
        d.res_v(620, y + 60, rpd, "15 kΩ", c)
        d.line([(620, y + 30), (620, y + 90)], c)
        d.gnd(620, y + 90)
    d.text(380, 380, 220, 26, "usb_dp", fs=14, color=DP_COL)
    d.text(380, 560, 220, 26, "usb_dm", fs=14, color=DM_COL)

    # ESD: USBLC6-2SC6 between the lines
    d.box(820, 485, 180, 70, "<b>U2 USBLC6-2SC6</b><br><span style=\"font-size:12px\">"
          "ESD array</span>", box_style(LAV, 15))
    d.line([(860, 430), (860, 485)], DP_COL)
    d.dot(860, 430, color=DP_COL)
    d.line([(860, 555), (860, 610)], DM_COL)
    d.dot(860, 610, color=DM_COL)
    d.line([(1000, 505), (1040, 505)], PWR_COL)
    d.flag(1040, 505, "VBUS", PWR_COL)
    d.line([(1000, 535), (1120, 535)])
    d.gnd(1120, 535)

    # the socket
    d.box(jx, 250, 170, 530, "", box_style(GRN))
    d.text(jx + 8, 258, 154, 50, "<b>J1 USB-A</b><br><span style=\"font-size:12px\">"
           "receptacle, host side</span>", fs=15, align="center")
    for y, t, c in ((340, "1 VBUS", PWR_COL), (430, "3 D+", DP_COL), (610, "2 D−", DM_COL),
                    (700, "4 GND", "#000000")):
        d.text(jx + 10, y - 13, 150, 26, f"<b>{t}</b>", fs=14, color=c)
    d.line([(jx, 340), (jx - 60, 340)], PWR_COL, 3)
    d.flag(jx - 60, 340, "VBUS", PWR_COL, left=True)
    d.line([(jx, 700), (jx - 40, 700)])
    d.gnd(jx - 40, 700)

    # power: 5 V, the switch, VBUS and its caps
    d.line([(bx, 920), (660, 920)], PWR_COL, 3)
    d.dot(520, 920, color=PWR_COL)
    d.cap_v(520, 965, "C1", "10 µF")
    d.gnd(520, 990)
    d.line([(bx, 730), (600, 730), (600, 860), (660, 860)])
    d.box(660, 830, 220, 160, "", box_style(LAV, 15))
    d.text(670, 838, 200, 44, "<b>U1 TPS2553</b><br><span style=\"font-size:12px\">"
           "power switch, current limit</span>", fs=15, align="center")
    for y, t in ((860, "EN"), (920, "IN")):
        d.text(668, y - 12, 60, 24, t, fs=13)
    for y, t in ((880, "OUT"), (950, "FAULT")):
        d.text(800, y - 12, 74, 24, t, fs=13, align="right")
    d.text(690, 965, 70, 22, "ILIM", fs=13)
    d.text(790, 965, 70, 22, "GND", fs=13)
    d.line([(720, 990), (720, 1010)])
    d.res_v(720, 1040, "RILIM", "for 0.5 A", left=True)
    d.gnd(720, 1070)
    d.line([(820, 990), (820, 1010)])
    d.gnd(820, 1010)
    d.line([(880, 880), (1180, 880)], PWR_COL, 3)
    d.flag(1180, 880, "VBUS", PWR_COL)
    for x, n, v in ((1020, "C2", "120 µF"), (1110, "C3", "100 nF")):
        d.dot(x, 880, color=PWR_COL)
        d.line([(x, 880), (x, 900)], PWR_COL)
        d.cap_v(x, 925, n, v)
        d.gnd(x, 950)
    d.line([(880, 950), (960, 950), (960, 1030)])
    d.res_v(960, 1060, "R1", "10 kΩ")
    d.line([(960, 1090), (960, 1110)])
    d.text(935, 1108, 120, 24, "+3.3 V", fs=13, color="#B20000")
    d.dot(960, 950)
    d.line([(960, 1000), (980, 1000)])
    d.line([(bx, 820), (420, 820)])
    d.flag(420, 820, "FAULT", "#000000")
    d.flag(980, 1000, "FAULT", "#000000")

    # notes
    d.box(1250, 800, 330, 300,
          "<b>Values</b><br>"
          "• <b>RS 22 Ω</b>: with the pin's own 15-20 Ω, the 28-44 Ω a full-speed "
          "driver needs<br>"
          "• <b>RPD 15 kΩ</b>: the host's pull-downs; the device's 1.5 kΩ pull-up "
          "beats one: D+ high = full speed, D− high = low speed<br>"
          "• <b>VBUS</b> 5 V, 0.5 A at most: what is left of the PC's port<br>"
          "• <b>C2 120 µF</b>: a host port's bulk capacitor<br>"
          "• <b>FAULT</b> is open drain: R1 pulls it up<br>"
          "• all TN20K banks are 3.3 V",
          box_style(YEL, 14, "align=left;verticalAlign=top;spacingLeft=10;spacingTop=6;"))
    d.save(OUT)


#--------------------------------------------------------------------------
# Part 2: the high-speed soft PHY on LVDS pins
#--------------------------------------------------------------------------
def part2():
    d = Drawing("lab23-part2-hsphy", 1800, 1540)
    d.banner("Part 2: a high-speed USB soft PHY on the FPGA's pins",
             "480 Mb/s with no PHY chip: two resistor legs per line, two LVDS receivers; "
             "full speed on the same wires")
    d.box(1000, 110, 760, 170,
          "<b>⚠ A design to verify, not a tested board.</b><br>"
          "★ = set by experiment 0 (a 480 Mb/s loopback on this network): the pins' own "
          "resistance, the drive strength, the receivers' offset. The values here are first "
          "guesses from the arithmetic below.",
          box_style(RED, 15, "align=left;spacingLeft=12;"))

    rows = [
        (250, "49", "tx_dp", "IOR49A, bank 3, LVCMOS33 + OSER", "io"),
        (330, "41", "fs_dp", "IOB43A, bank 4, LVCMOS33", "io"),
        (410, "31", "pu", "IOB18A, bank 5: 1 = pull-up on", "io"),
        (490, "27", "rxa_p", "IOB8A, bank 5, LVDS in (TLVDS_IBUF)", "io"),
        (570, "29", "rxb_p", "IOB14A, bank 5, LVDS in, offset", "io"),
        (710, "30", "rxb_n", "IOB14B, bank 5", "io"),
        (790, "28", "rxa_n", "IOB8B, bank 5", "io"),
        (870, "42", "fs_dm", "IOB42B, bank 4, LVCMOS33", "io"),
        (950, "48", "tx_dm", "IOR49B, bank 3, LVCMOS33 + OSER", "io"),
        (1050, "77", "vbus_sense", "IOT30A, bank 1", "io"),
    ]
    bx = board(d, 40, 130, 340, 970,
               "<b>Tang Nano 20K header</b><br><span style=\"font-size:12px\">"
               "this lab's own build: no video; the LCD pins carry USB</span>", rows)

    busp, busm = 800, 860
    legs = [
        (250, DP_COL, busp, ("RTX1", "150 Ω", True)),
        (330, DP_COL, busp, ("RT1", "39 Ω", True)),
        (410, DP_COL, busp, ("RPU", "1.5 kΩ", False)),
        (490, DP_COL, busp, None),
        (570, DP_COL, busp, ("RB1", "1 kΩ", False)),
        (710, DM_COL, busm, ("RB2", "1 kΩ", False)),
        (790, DM_COL, busm, None),
        (870, DM_COL, busm, ("RT2", "39 Ω", True)),
        (950, DM_COL, busm, ("RTX2", "150 Ω", True)),
    ]
    for y, c, bus, r in legs:
        if r:
            d.line([(bx, y), (570, y)], c)
            d.res_h(600, y, r[0], r[1], c, star=r[2])
            d.line([(630, y), (bus, y)], c)
        else:
            d.line([(bx, y), (bus, y)], c)
            d.text(560, y - 34, 140, 26, "short stub", fs=13, align="center", color="#666666")
        d.dot(bus, y, color=c)
    d.line([(busp, 250), (busp, 570)], DP_COL, 3)
    d.line([(busm, 710), (busm, 950)], DM_COL, 3)

    # the receiver B offset: a weak pull-up on rxb_n lifts N about 100 mV
    d.dot(440, 710, color=DM_COL)
    d.line([(440, 710), (440, 690)], DM_COL)
    d.res_v(440, 660, "RB3", "33 kΩ", DM_COL, star=True)
    d.line([(440, 630), (440, 612)], DM_COL)
    d.text(415, 594, 90, 20, "+3.3 V", fs=13, color="#B20000")

    # vbus_sense: 10 k over 15 k
    d.line([(bx, 1050), (520, 1050)])
    d.dot(520, 1050)
    d.line([(520, 1050), (570, 1050)])
    d.res_h(600, 1050, "RV1", "10 kΩ")
    d.line([(630, 1050), (680, 1050)], PWR_COL)
    d.flag(680, 1050, "VBUS", PWR_COL)
    d.line([(520, 1050), (520, 1070)])
    d.res_v(520, 1100, "RV2", "15 kΩ", left=True)
    d.gnd(520, 1130)

    # D+ and D- to the connector
    jx = 1440
    yp, ym = 410, 830
    d.line([(busp, yp), (jx, yp)], DP_COL, 3)
    d.line([(busm, ym), (jx, ym)], DM_COL, 3)
    d.text(1180, yp - 34, 120, 26, "<b>D+</b>", fs=16, color=DP_COL)
    d.text(1180, ym - 34, 120, 26, "<b>D−</b>", fs=16, color=DM_COL)
    # the host option: 15 k pull-downs, not fitted on a device
    for y, c, n in ((yp, DP_COL, "RPD1"), (ym, DM_COL, "RPD2")):
        d.dot(980, y, color=c)
        d.line([(980, y), (980, y + 30)], c, dashed=True)
        d.res_v(980, y + 60, n, "15 kΩ, host only", c, dnp=True)
        d.line([(980, y + 90), (980, y + 104)], c, dashed=True)
        d.gnd(980, y + 104)
    # ESD
    d.box(1120, 560, 190, 110, "<b>U1 USBLC6-2SC6</b><br><span style=\"font-size:12px\">"
          "ESD array, rated for USB 2.0 high speed</span>", box_style(LAV, 14))
    d.line([(1160, yp), (1160, 560)], DP_COL)
    d.dot(1160, yp, color=DP_COL)
    d.line([(1160, 670), (1160, ym)], DM_COL)
    d.dot(1160, ym, color=DM_COL)
    d.line([(1310, 590), (1350, 590)], PWR_COL)
    d.flag(1350, 590, "VBUS", PWR_COL)
    d.line([(1310, 640), (1370, 640), (1370, 650)])
    d.gnd(1370, 650)

    # the connector: USB-C, a device (UFP)
    d.box(jx, 330, 200, 760, "", box_style(GRN))
    d.text(jx + 8, 338, 184, 50, "<b>J1 USB-C</b><br><span style=\"font-size:12px\">"
           "receptacle, USB 2.0 only, device side</span>", fs=15, align="center")
    for y, t, c in ((yp, "A6, B6: D+", DP_COL), (ym, "A7, B7: D−", DM_COL),
                    (900, "A5: CC1", "#000000"), (960, "B5: CC2", "#000000"),
                    (1020, "VBUS", PWR_COL), (1070, "GND", "#000000")):
        d.text(jx + 12, y - 13, 180, 26, f"<b>{t}</b>", fs=14, color=c)
    for y, n in ((900, "RCC1"), (960, "RCC2")):
        d.line([(jx, y), (jx - 30, y)])
        d.res_h(jx - 60, y, n, "5.1 kΩ")
        gx = 1300 if n == "RCC1" else 1200
        d.line([(jx - 90, y), (gx, y), (gx, y + 4)])
        d.gnd(gx, y + 4)
    d.line([(jx, 1020), (1230, 1020)], PWR_COL, 3)
    d.flag(1230, 1020, "VBUS", PWR_COL, left=True)
    d.dot(1270, 1020, color=PWR_COL)
    d.cap_v(1270, 1045, "C1", "1 µF")
    d.gnd(1270, 1070)
    d.line([(jx, 1070), (1400, 1070)])
    d.gnd(1400, 1070)

    # the pins in each line state
    tbl = (
        "<b>What the pins do</b> (Z = off, 1 = 3.3 V, 0 = ground)"
        "<table border=\"1\" cellpadding=\"4\" style=\"border-collapse:collapse;font-size:13px;"
        "margin-top:6px\">"
        "<tr><th>state</th><th>tx_dp, tx_dm</th><th>fs_dp, fs_dm</th><th>pu</th>"
        "<th>on the wire</th></tr>"
        "<tr><td>no VBUS</td><td>Z, Z</td><td>Z, Z</td><td>Z</td><td>nothing: never pull "
        "D+ up without VBUS</td></tr>"
        "<tr><td>full speed, idle</td><td>Z, Z</td><td>in, in</td><td>1</td><td>J: D+ "
        "high through 1.5 kΩ</td></tr>"
        "<tr><td>full speed, send</td><td>Z, Z</td><td>J/K/SE0</td><td>1</td><td>3.3 V "
        "levels through RT</td></tr>"
        "<tr><td>chirp K (reset)</td><td>0, 1</td><td>Z, Z</td><td>1</td><td>D− about "
        "0.7 V into the host's 45 Ω</td></tr>"
        "<tr><td>high speed, idle</td><td>0, 0</td><td>0, 0</td><td>Z</td><td>45 Ω to "
        "ground on each line</td></tr>"
        "<tr><td>high speed, J or K</td><td>1, 0 or 0, 1</td><td>0, 0</td><td>Z</td>"
        "<td>400 mV on the high line, 0 on the other</td></tr>"
        "</table>"
        "<br><b>Receivers:</b> rxa (no offset) reads the data; rxb (offset by RB3) tells "
        "a packet from noise: the squelch. Or count rxa's edges in the IDES samples. "
        "Disconnect detection (625 mV) is the host's job: not on this board."
    )
    d.box(40, 1160, 860, 350, tbl,
          box_style(YEL, 14, "align=left;verticalAlign=top;spacingLeft=10;spacingTop=8;"))

    calc = (
        "<b>The arithmetic</b> (R' = the resistor + the pin's own ~15 Ω ★)<br>"
        "Each line's two legs make a divider from 3.3 V: "
        "V = 3.3 · RT' / (RTX' + RT'), source R = RTX' ∥ RT'.<br>"
        "<b>Three targets:</b> source 45 Ω ±10 %; 400 mV ±10 % into the far end's 45 Ω; "
        "chirp K of 700 mV or more from the TX leg alone into the host's 45 Ω.<br>"
        "• HS alone: RTX' = 3.3 · 45 / 0.8 = 186 Ω, RT' = 59 Ω. Chirp: 3.3 · 45 / 231 = "
        "0.64 V: too low.<br>"
        "• All three: <b>RTX' = 165 Ω, RT' = 56 Ω</b>: source 41.8 Ω, HS 433 mV, chirp "
        "707 mV. Inside, with no margin ★.<br>"
        "• Parts: minus ~15 Ω each: <b>RTX 150 Ω, RT 39 Ω</b> ★.<br>"
        "• The host's 17.78 mA into 41.8 ∥ 45 Ω: 385 mV at our receivers.<br>"
        "• TX pin: (3.3 − 0.43) / 165 = 17 mA: DRIVE=24 ★.<br>"
        "• Full speed through RT': 56 Ω; the spec wants 28-44 Ω ★.<br>"
        "• RB3: 3.3 · 1 / (1 + 33) = 97 mV offset; the LVDS input's own threshold is up to "
        "±100 mV (DS226): calibrate ★.<br>"
        "• LVDS input: 0 to 2.4 V, common mode 0.05 to 2.35 V (DS226): HS fits, "
        "full speed (3.3 V) does not: full speed is read on fs_dp, fs_dm.<br>"
        "• RPU 1.5 kΩ to 3.3 V: a full-speed device. RCC 5.1 kΩ: the PC sees a device. "
        "VBUS sense: 5 · 15 / 25 = 3.0 V."
    )
    d.box(930, 1160, 830, 350, calc,
          box_style(YEL, 14, "align=left;verticalAlign=top;spacingLeft=10;spacingTop=8;"))
    d.save(OUT)


part1()
part2()
