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
            "the code in the SDRAM; the lines in use in IMEM's top 4 KB")
    # the core
    f.box(60, 200, 220, 170, "eduBOS5\n(3-state)\n\nWAIT4REGS holds\nwhile imem_rdy is low", YEL)
    # IMEM: the code below, the cache's lines on top
    f.box(420, 150, 300, 290, "", GRY)
    f.text(430, 155, 280, 30, "<b>IMEM</b>, 32 KB (page 0)", fs=17, raw=True, align="center")
    f.box(440, 195, 260, 90, "top 4 KB: the cache's lines,\na slot per set (512 x 8 bytes)", LAV,
          fs=14)
    f.box(440, 300, 260, 120, "28 KB: start-up code,\ntrap handlers, .text.hot,\n"
          "the constants", WHT, fs=14)
    f.arrow(280, 250, 420, 250)
    f.text(292, 200, 125, 44, "the fetch\naddress, every\nclock", fs=13)
    # the tags, on the same address
    f.box(1060, 150, 220, 150, "icache: the tags\n(block RAM, 512)\nport A: the set\n"
          "port B: the next", LAV, fs=14)
    f.line([(350, 250), (350, 133), (1000, 133), (1000, 200), (1060, 200)], db.INK, 2,
           arrow=True)
    f.text(740, 138, 250, 66, "from SDRAM: IMEM reads\nthe line's slot, the\ncache its tag",
           fs=13)
    # one fetch source; imem_rdy from the tags
    f.line([(570, 440), (570, 560), (170, 560), (170, 370)], db.INK, 2, arrow=True)
    f.text(190, 565, 380, 24, "the word: IMEM's read port, no mux", fs=14)
    f.line([(1170, 150), (1170, 112), (30, 112), (30, 285), (60, 285)], GRN[1], 2, arrow=True)
    f.text(1185, 84, 380, 24, "imem_rdy: a hit, or a fetch from IMEM", fs=14, color=GRN[1])
    # the fill
    f.box(1060, 380, 220, 120, "the fabric\n(the CPU's own port:\nthe core waits, so\nit has no request)",
          GRY)
    f.box(1340, 380, 200, 120, "SDRAM, 8 MB\ncode at 0x4070_0000\none word an access", BLU)
    f.arrow(1280, 440, 1340, 440)
    f.line([(1060, 440), (780, 440), (780, 240), (720, 240)], RED[1], 3, arrow=True)
    f.text(795, 330, 260, 66, "a miss: the line, word\nby word, into its slot\n(IMEM's write port)",
           fs=14, color=RED[1])
    # the three cases
    f.head(60, 640, 1500, "<b>Each fetch</b>")
    f.box(60, 680, 460, 120, "<b>IMEM</b>: the word a clock later, as always", GRY, raw=True)
    f.box(560, 680, 460, 120, "<b>a hit</b>: the tag matches: the word a clock later,\n"
          "as from IMEM".replace("\n", "<br>"), GRN, raw=True)
    f.box(1060, 680, 480, 120, "<b>a miss</b>: the core waits; the cache reads the line\n"
          "(2 words: 24 clocks), writes it and its tag, reads again".replace("\n", "<br>"), RED,
          raw=True)
    f.save()


#--------------------------------------
# The sweep: what a miss adds to each instruction
#--------------------------------------
# added clocks per instruction at 1, 2, 4, 8 KB (run-sweep.sh)
TFLM = [("direct-mapped, 8-byte lines", [2.953, 1.695, 0.909, 0.435], RED[1]),
        ("direct-mapped, 16-byte lines", [3.292, 1.904, 1.024, 0.491], ORA[1]),
        ("direct-mapped, 32-byte lines", [4.094, 2.391, 1.249, 0.604], GRY[1]),
        ("2-way, 8-byte lines", [2.199, 1.534, 0.640, 0.300], BLU[1])]


def sweep():
    f = Fig("lab18-sweep", 1600, 820, "Where more cache stops paying",
            "voice_tflm (TFLite Micro, 51 KB): the clocks a miss adds to each "
            "instruction, on top of about 3.7")
    db.chart(f, 180, 140, 760, 520, [1, 2, 4, 8], [(v, c, n) for n, v, c in TFLM], 0, 5,
             [0, 1, 2, 3, 4, 5], ["1 KB", "2 KB", "4 KB", "8 KB"], "")
    f.box(1020, 140, 520, 250, "TetriSaraj: its 8 KB of code fits\n4 KB of cache: 99.97 % hits,\n"
          "0.007 clocks more an instruction\n\ncomposer (our int8 C): 99.99 %\n\n"
          "voice_tflm at 4 KB: 96.3 % hits,\n0.91 clocks more an instruction\n\n"
          "(direct-mapped, 8-byte lines)", GRN)
    f.box(1020, 420, 520, 240, "A miss costs 3.2 clocks + 10.6 a word:\n"
          "the SDRAM reads one word an access.\nSo short lines win: 8 bytes beat 16.\n\n"
          "2-way saves a quarter of the misses;\nit costs a second tag and a mux\n"
          "in the hit's one clock", YEL)
    f.save()


if __name__ == "__main__":
    icache()
    sweep()
