#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 13, as draw.io files (lab13-*.drawio):
#
#   python3 0.doc/draw-lab13.py [out_dir]
#
# out_dir: default 0.doc. Then export each to PNG with draw.io
# (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import html
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else HERE

FONT = "fontFamily=Helvetica;"
YEL = ("#FFF2CC", "#D6B656")  # logic, our blocks
BLU = ("#DAE8FC", "#6C8EBF")  # hardware: the flash, the card
GRN = ("#D5E8D4", "#82B366")  # outputs, good
LAV = ("#E1D5E7", "#9673A6")  # the controllers
GRY = ("#F5F5F5", "#666666")  # spare
RED = ("#F8CECC", "#B85450")  # not allowed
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


def wire_style(color="#000000", width=2, arrow=True, dashed=False, extra=""):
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


def strip(d, x, y, cells, cw=70, h=40, fs=15):
    """a row of bytes: (text, color) each"""
    for i, (t, c) in enumerate(cells):
        d.box(x + i * cw, y, cw, h, t, cell_style(c, fs))
    return x + len(cells) * cw


#--------------------------------------------------------------------------
# 1. The two chips, block by block
#--------------------------------------------------------------------------
def draw_blocks():
    d = Drawing("lab13-blocks", 1500, 560)
    d.banner("Two chips, no CPU", "the same plan as labs 10 to 12: a state machine talks to "
             "the storage, a printer tells the PC")
    for k, (title, fsm, fsm_txt, eng, eng_txt, dev, dev_txt, leds) in enumerate((
            ("part 1: lab_13_1", "flash_store", "read, erase, program,<br>read back",
             "spi_master", "13.5 MHz", "SPI flash", "8 MB, on the board", "the count"),
            ("part 2: lab_13_2", "sd_reader", "start the card,<br>read block 0",
             "sd_spi", "360 kHz, then 18 MHz", "microSD card", "in the slot", "pass, fail"))):
        y = 120 + k * 210
        d.text(30, y, 200, 30, f"<b>{title}</b>", 18)
        d.box(30, y + 40, 180, 110, "<b>S1</b> or<br>power-up", box_style(GRY, 15))
        d.box(270, y + 40, 220, 110, f"<b>{fsm}</b><br><span style=\"font-size:14px\">"
              f"{fsm_txt}</span>", box_style(LAV))
        d.box(550, y + 40, 200, 110, f"<b>{eng}</b><br><span style=\"font-size:14px\">"
              f"{eng_txt}</span>", box_style(YEL))
        d.box(810, y + 40, 200, 110, f"<b>{dev}</b><br><span style=\"font-size:14px\">"
              f"{dev_txt}</span>", box_style(BLU))
        d.box(1080, y + 15, 180, 70, "<b>text_printer</b><br><span style=\"font-size:14px\">"
              "bytes to hex text</span>", box_style(YEL, 15))
        d.box(1300, y + 15, 170, 70, "<b>uart_tx</b> &#8594; PC", box_style(GRN, 15))
        d.box(1080, y + 105, 390, 50, f"<b>LEDs</b>: {leds}", box_style(GRN, 15))
        d.line([(210, y + 95), (270, y + 95)], wire_style())
        d.line([(490, y + 95), (550, y + 95)], wire_style(), "a byte")
        d.line([(750, y + 95), (810, y + 95)], wire_style("#6C8EBF", 3, False))
        d.line([(490, y + 60), (520, y + 60), (520, y), (1170, y), (1170, y + 15)],
               wire_style(), "the bytes it got")
        d.line([(1260, y + 50), (1300, y + 50)], wire_style())
        d.line([(380, y + 150), (380, y + 175), (1060, y + 175), (1060, y + 130),
                (1080, y + 130)], wire_style())
    d.save(OUT)


#--------------------------------------------------------------------------
# 2. Flash: erase to 1s, program to 0s; the map of the 8 MB
#--------------------------------------------------------------------------
def draw_flash_rules():
    d = Drawing("lab13-flash-rules", 1500, 700)
    d.banner("Flash: erase to 1s, program only to 0s",
             "a count of 1 becomes 2: the sector is erased first, then programmed")
    rows = (
        ("erased", ["ff", "ff", "ff", "ff"], GRY, "all bits 1: <b>11111111</b>"),
        ("program 1", ["00", "00", "00", "01"], GRN, "1s become 0s: <b>OK</b>"),
        ("program 2", ["00", "00", "00", "02"], RED,
         "02 over 01 asks bit 1 to go from 0 to 1: <b>the chip cannot</b>"),
        ("erase, program 2", ["00", "00", "00", "02"], GRN,
         "erase the sector (4 KB, 50 ms), then program: <b>OK</b>"),
    )
    for i, (label, b, c, note) in enumerate(rows):
        y = 125 + i * 62
        d.num(30, y + 5, i + 1)
        d.text(70, y, 180, 40, f"<b>{label}</b>", 16)
        x = strip(d, 250, y, [(v, c) for v in b])
        d.text(x + 20, y, 800, 40, note, 15)
    # the map
    y0 = 400
    d.text(30, y0, 1400, 30, "<b>The 8 MB on the board</b>: 2048 sectors of 4 KB; a sector "
           "holds 16 pages of 256 bytes", 17)
    x0, x1, yb = 30, 1470, y0 + 50
    xa = lambda a: x0 + (x1 - x0) * a / 0x800000
    d.box(xa(0), yb, xa(0x0DD89A) - x0, 70, "<b>the FPGA's bitstream</b><br>eduSOC: 907 KB",
          cell_style(RED, 14))
    d.box(xa(0x0DD89A), yb, xa(0x100000) - xa(0x0DD89A), 70, "", cell_style(GRY))
    d.box(xa(0x100000), yb, xa(0x7FF000) - xa(0x100000) - 30, 70,
          "<b>free</b>: from 0x100000, 7 MB", cell_style(GRN, 15))
    d.box(x1 - 30, yb, 30, 70, "", cell_style(YEL))
    d.text(x1 - 330, yb + 80, 330, 50, "the count: the <b>last sector</b>, 0x7ff000",
           14, "right")
    d.line([(x1 - 15, yb + 80), (x1 - 15, yb + 72)], wire_style())
    d.text(x0, yb + 80, 420, 50, "below 0x100000: <b>refused</b>, a wrong erase there and "
           "the board does not start", 14)
    d.text(x0, yb + 150, 1440, 40, "Each erase wears the sector: 100 000 erases, then it may "
           "fail. Write only when the data changes; spread the writes (wear leveling).", 15,
           color="#444444")
    d.save(OUT)


#--------------------------------------------------------------------------
# 3. Flash: one count, 8 commands
#--------------------------------------------------------------------------
def draw_flash_steps():
    d = Drawing("lab13-flash-steps", 1500, 520)
    d.banner("One count: 8 commands",
             "each a CS_n-low frame; the chip works on its own after an erase or a program")
    steps = (
        ("03", "read", "4 bytes: the count", BLU),
        ("06", "write enable", "before every erase", YEL),
        ("20", "erase the sector", "4 KB to ff", RED),
        ("05", "status, again and again", "until WIP is 0<br>50 ms typ., 2 s max", LAV),
        ("06", "write enable", "before every program", YEL),
        ("02", "program", "4 bytes: count + 1", GRN),
        ("05", "status, again and again", "until WIP is 0<br>0.4 ms typ., 2 ms max", LAV),
        ("03", "read back", "the same as written?", BLU),
    )
    w, gap, x0, y = 165, 18, 30, 140
    for i, (cmd, what, note, c) in enumerate(steps):
        x = x0 + i * (w + gap)
        d.num(x + w / 2 - 15, y, i + 1)
        d.box(x, y + 45, w, 70, f"<b style=\"font-size:22px\">{cmd}</b><br>{what}",
              box_style(c, 14))
        d.text(x, y + 125, w, 60, note, 14, "center", "#444444")
        if i:
            d.line([(x - gap, y + 80), (x, y + 80)], wire_style())
    d.text(30, y + 210, 1440, 30, "<b>Status</b> (05): bit 0 WIP, \"write in progress\"; bit 1 "
           "WEL, \"write enabled\". The erase and the program clear WEL: so a new 06 each "
           "time.", 15)
    d.text(30, y + 250, 1440, 30, "<b>A page</b> is 256 bytes: a program that runs past "
           "its end wraps to the page's start. Ours is 4 bytes at a sector's start: no "
           "wrap.", 15)
    d.text(30, y + 290, 1440, 30, "The text: <code>sector 0x7ff000: count 00000002</code> "
           "and <code>erased in ... us, programmed in ... us, read back 00000002</code>", 15)
    d.save(OUT)


#--------------------------------------------------------------------------
# 4. The microSD card's start-up in SPI mode, and a command's 6 bytes
#--------------------------------------------------------------------------
def draw_sd_init():
    d = Drawing("lab13-sd-init", 1500, 640)
    d.banner("Waking a microSD card in SPI mode",
             "5 commands at 360 kHz, then the fast clock for the block")
    steps = (
        ("80 clocks", "CS high: the card<br>powers up", "", GRY),
        ("CMD0", "go idle; CS low:<br>SPI mode", "R1 <b>01</b>", LAV),
        ("CMD8", "2.7-3.6 V?<br>pattern aa", "R1 01, <b>1aa</b>", LAV),
        ("CMD55 + ACMD41", "start up; HCS:<br>we know SDHC", "R1 01 busy,<br><b>00</b> ready",
         YEL),
        ("CMD58", "the OCR:<br>CCS = SDHC", "R1 00, <b>c0ff8000</b>", LAV),
        ("CMD17", "read block 0<br>at 18 MHz", "R1 00, <b>fe</b>,<br>512 bytes, CRC16", GRN),
    )
    w, gap, x0, y = 215, 30, 30, 130
    for i, (name, what, ans, c) in enumerate(steps):
        x = x0 + i * (w + gap)
        d.num(x + w / 2 - 15, y, i + 1)
        d.box(x, y + 45, w, 100, f"<b>{name}</b><br><span style=\"font-size:14px\">{what}"
              "</span>", box_style(c, 16))
        if ans:
            d.text(x + 0.15 * w, y + 150, 0.7 * w, 50, ans, 14, "center")
        if i:
            d.line([(x - gap, y + 95), (x, y + 95)], wire_style())
    # the ACMD41 loop
    xl = x0 + 3 * (w + gap)
    d.line([(xl + w * 0.92, y + 145), (xl + w * 0.92, y + 220), (xl + w * 0.08, y + 220),
            (xl + w * 0.08, y + 145)], wire_style(PURPLE, 2),
           "busy: again, 1 s at most")
    # a command's 6 bytes
    y2 = y + 260
    d.text(30, y2, 1440, 30, "<b>Every command is 6 bytes</b>, and the answer R1 comes 1 to "
           "8 bytes later (the host sends ff to clock it in)", 17)
    cells = (("<b>01</b> + index", LAV, 2), ("argument, 4 bytes", YEL, 4),
             ("<b>CRC7</b> + 1", GRN, 1))
    x = 30
    for t, c, n in cells:
        d.box(x, y2 + 45, n * 130, 44, t, cell_style(c, 15))
        x += n * 130
    d.box(x + 30, y2 + 45, 250, 44, "ff ... ff, then R1", cell_style(GRY, 15))
    d.text(30, y2 + 100, 1440, 30, "CMD17 for block 0: <code>51 00 00 00 00 55</code>. In "
           "SPI mode only CMD0 and CMD8 must carry a good CRC7; we send it always.", 15,
           color="#444444")
    d.save(OUT)


#--------------------------------------------------------------------------
# 5. Block 0: the MBR; layers from blocks to files
#--------------------------------------------------------------------------
def draw_sd_mbr():
    d = Drawing("lab13-sd-mbr", 1500, 560)
    d.banner("Block 0: the card's table of contents",
             "the MBR: boot code, 4 partition entries, the signature 55 aa")
    x0, x1, y = 30, 1470, 130
    # not to scale: the 66 bytes at the end would be too thin
    xs = {0: x0, 446: 900, 510: 1330, 512: x1}
    ew = (xs[510] - xs[446]) / 4
    d.box(xs[0], y, xs[446] - x0, 60, "boot code (a card does not use it)", cell_style(GRY, 15))
    for p in range(4):
        c = GRN if p == 0 else ("#FFFFFF", "#82B366")
        d.box(xs[446] + p * ew, y, ew, 60, f"<b>partition {p + 1}</b>", cell_style(c, 14))
    d.box(xs[510], y, x1 - xs[510], 60, "<b>55 aa</b>", cell_style(YEL, 15))
    d.text(xs[0], y + 62, 60, 24, "0", 13)
    d.text(xs[446], y + 62, 60, 24, "446", 13)
    d.text(xs[510], y + 62, 60, 24, "510", 13)
    d.text(x1 - 120, y - 30, 120, 26, "not to scale", 13, "right", "#888888")
    # partition 1's entry, zoomed
    y2 = y + 120
    cells = [("status", GRY), ("CHS", GRY), ("CHS", GRY), ("CHS", GRY),
             ("<b>type</b>", GRN), ("CHS", GRY), ("CHS", GRY), ("CHS", GRY),
             ("<b>start LBA</b>, 4 bytes, LSB first", BLU), ("", BLU), ("", BLU), ("", BLU),
             ("size, 4 bytes", GRY), ("", GRY), ("", GRY), ("", GRY)]
    cw = 88
    for i, (t, c) in enumerate(cells):
        if t == "" and i in (9, 10, 11, 13, 14, 15):
            continue
        n = 4 if i in (8, 12) else 1
        d.box(30 + i * cw, y2 + 40, n * cw, 44, t, cell_style(c, 14))
    d.line([(xs[446], y + 60), (30, y2 + 40)], wire_style("#82B366", 1, False, True))
    d.line([(xs[446] + ew, y + 60), (30 + 16 * cw, y2 + 40)],
           wire_style("#82B366", 1, False, True))
    d.text(30, y2 + 95, 1440, 30, "<b>Partition 1</b>, 16 bytes. type: <b>0b</b>, <b>0c</b> FAT32, <b>0e</b> FAT16, "
           "<b>07</b> exFAT. The start: the block where the file system begins.", 15)
    # the layers
    y3 = y2 + 150
    layers = (("blocks of 512 bytes", BLU), ("block 0: the MBR", YEL),
              ("the partition: FAT", LAV), ("files: HELLO.TXT", GRN))
    w = 330
    for i, (t, c) in enumerate(layers):
        x = 30 + i * (w + 40)
        d.box(x, y3, w, 50, f"<b>{t}</b>", box_style(c, 15))
        if i:
            d.line([(x - 40, y3 + 25), (x, y3 + 25)], wire_style())
    d.save(OUT)


if __name__ == "__main__":
    draw_blocks()
    draw_flash_rules()
    draw_flash_steps()
    draw_sd_init()
    draw_sd_mbr()

# -----------------------------------------------------------------------------
# Project:     eduBOS5 labs
# Description: lab 13: solid storage
# -----------------------------------------------------------------------------
