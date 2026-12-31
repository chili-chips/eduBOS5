#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of CPU123 lab 18 (the instruction cache), as draw.io files,
# with lab 22's figure class (22.soundmind/0.doc/draw-bonus.py):
#
#   python3 0.doc/draw-icache.py     lab18-icache, lab18-sweep
#
# Written into 0.doc. Then export each to PNG with draw.io
# (draw.io -x -f png -s 1.5 -o x.png x.drawio). The sweep's numbers are
# 2.sim/run-sweep.sh's (output/sweep.txt).

import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
_path = os.path.join(HERE, "..", "..", "..", "22.soundmind", "0.doc", "draw-bonus.py")
_spec = importlib.util.spec_from_file_location("draw_bonus", _path)
db = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(db)
db.HERE = HERE  # save() writes here
Fig, YEL, BLU, GRN, ORA, LAV, RED, GRY, WHT = (db.Fig, db.YEL, db.BLU, db.GRN, db.ORA, db.LAV,
                                               db.RED, db.GRY, db.WHT)


#--------------------------------------
# The cache in eduSOC: a hit, a miss
#--------------------------------------
def icache():
    f = Fig("lab18-icache", 1600, 860, "An instruction cache: big code, fast fetch",
            "the code in the SDRAM; the lines in use in a small copy on the chip")
    # the core
    f.box(60, 200, 220, 170, "eduBOS5\n(3-state)\n\nWAIT4REGS holds\nwhile imem_rdy is low", YEL)
    # IMEM and the cache, side by side
    f.box(420, 130, 300, 110, "IMEM, 32 KB (page 0)\nstart-up code, trap handlers,\n"
          ".text.hot, the constants", GRY)
    f.box(420, 300, 300, 200, "", LAV)
    f.text(430, 305, 280, 30, "<b>icache</b>: 4 KB, direct-mapped", fs=17, raw=True,
           align="center")
    f.box(440, 345, 120, 135, "tags\n(block RAM)\nport A: h's set\nport B: the next", WHT,
          fs=14)
    f.box(580, 345, 120, 135, "data\n(block RAM)\nhalfwords:\nh and h + 1", WHT, fs=14)
    f.arrow(280, 250, 420, 185)
    f.arrow(280, 300, 420, 400)
    f.text(296, 258, 120, 44, "the fetch\naddress, every\nclock", fs=13)
    # the pick
    f.box(800, 230, 170, 110, "which page?\n(the address of\nthe clock before)", WHT)
    f.arrow(720, 185, 800, 260)
    f.arrow(720, 400, 800, 310)
    f.line([(885, 340), (885, 560), (170, 560), (170, 370)], db.INK, 2, arrow=True)
    f.text(330, 565, 520, 24, "the word, and imem_rdy: 1 from IMEM or a hit, 0 on a miss",
           fs=14, align="center")
    # the fill
    f.box(1060, 380, 220, 120, "the fabric\n(the CPU's own port:\nthe core waits, so\nit has no request)",
          GRY)
    f.box(1340, 380, 200, 120, "SDRAM, 8 MB\ncode at 0x4070_0000\none word an access", BLU)
    f.line([(720, 480), (1060, 480)], RED[1], 3, arrow=True)
    f.text(895, 486, 165, 44, "a miss: the line,\nword by word", fs=14, color=RED[1])
    f.arrow(1280, 440, 1340, 440)
    # the three cases
    f.head(60, 640, 1500, "<b>Each fetch</b>")
    f.box(60, 680, 460, 120, "<b>IMEM</b>: the word a clock later, as always", GRY, raw=True)
    f.box(560, 680, 460, 120, "<b>a hit</b>: the tag matches: the word a clock later,\n"
          "as from IMEM".replace("\n", "<br>"), GRN, raw=True)
    f.box(1060, 680, 480, 120, "<b>a miss</b>: the core waits; the cache reads the line\n"
          "(2 words: 23 clocks), writes its tag, reads again".replace("\n", "<br>"), RED,
          raw=True)
    f.save()


#--------------------------------------
# The sweep: what a miss adds to each instruction
#--------------------------------------
# added clocks per instruction at 1, 2, 4, 8 KB (run-sweep.sh)
TFLM = [("direct-mapped, 8-byte lines", [2.793, 1.603, 0.860, 0.411], RED[1]),
        ("direct-mapped, 16-byte lines", [3.173, 1.836, 0.987, 0.473], ORA[1]),
        ("direct-mapped, 32-byte lines", [3.987, 2.329, 1.217, 0.588], GRY[1]),
        ("2-way, 8-byte lines", [2.079, 1.451, 0.605, 0.284], BLU[1])]


def sweep():
    f = Fig("lab18-sweep", 1600, 820, "Where more cache stops paying",
            "voice_tflm (TFLite Micro, 51 KB): the clocks a miss adds to each "
            "instruction, on top of about 3.7")
    db.chart(f, 180, 140, 760, 520, [1, 2, 4, 8], [(v, c, n) for n, v, c in TFLM], 0, 5,
             [0, 1, 2, 3, 4, 5], ["1 KB", "2 KB", "4 KB", "8 KB"], "")
    f.box(1020, 140, 520, 250, "TetriSaraj: its 8 KB of code fits\n4 KB of cache: 99.97 % hits,\n"
          "0.007 clocks more an instruction\n\ncomposer (our int8 C): 99.99 %\n\n"
          "voice_tflm at 4 KB: 96.3 % hits,\n0.86 clocks more an instruction\n\n"
          "(direct-mapped, 8-byte lines)", GRN)
    f.box(1020, 420, 520, 240, "A miss costs 2.2 clocks + 10.4 a word:\n"
          "the SDRAM reads one word an access.\nSo short lines win: 8 bytes beat 16.\n\n"
          "2-way saves a quarter of the misses;\nit costs a second tag and a mux\n"
          "in the hit's one clock", YEL)
    f.save()


if __name__ == "__main__":
    icache()
    sweep()
