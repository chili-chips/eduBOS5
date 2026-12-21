#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 21: the files of the game's microSD card, into a folder (the card):
#
#   make_card.py <folder>
#
#   SONG0.SEQ to SONG5.SEQ   the music, from 4.sw/music, by mid2seq.py
#   START.RAW ... LEVEL.RAW  the effects, by lab 19 part 9's make_fx.py
#
# Another song: mid2seq.py on any .mid; name it SONG6.SEQ or SONG7.SEQ.

import os
import subprocess
import sys

import mid2seq

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.join(HERE, "..", "..", "..")
MUSIC = os.path.join(REPO, "4.sw", "music")
SB = os.path.join(REPO, "1.labs", "19.soundblaster")

# the song, its General MIDI program: accordion 21, clarinet 71, violin 40,
# nylon guitar 24, oboe 68
SONGS = [("sto-cu-majko", 21), ("banjaluka", 71), ("ja-posetah", 40),
         ("library/kuhac-1-0178-sinoc-se-je-al-efendi", 24),
         ("library/kuhac-2-0764-sarajevo-rano-zatvoreno", 21),
         ("library/kuhac-3-0820-kolika-je-jahorina-planina", 68)]

if len(sys.argv) != 2:
    sys.exit("make_card.py <folder>")
out = sys.argv[1]
os.makedirs(out, exist_ok=True)
with open(os.path.join(SB, "LAB_8---eduSOC", "4.sdcard", "GENMIDI.OP2"), "rb") as f:
    bank = f.read()
for i, (name, program) in enumerate(SONGS):
    mid2seq.make(os.path.join(MUSIC, name + ".mid"), os.path.join(out, f"SONG{i}.SEQ"), bank, program)
subprocess.run([sys.executable, os.path.join(SB, "LAB_9---TetriSaraj", "4.sdcard", "make_fx.py"), out],
               check=True)
