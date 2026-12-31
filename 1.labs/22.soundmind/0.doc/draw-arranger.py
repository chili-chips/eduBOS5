#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The drawings of lab 22, step 9 (the arranger), as draw.io files, with
# draw-bonus.py's figure class:
#
#   python3 0.doc/draw-arranger.py     lab22-arranger, lab22-perceptron
#
# Written into 0.doc. Then export each to PNG with draw.io
# (draw.io -x -f png -s 1.5 -o x.png x.drawio).

import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
_spec = importlib.util.spec_from_file_location("draw_bonus", os.path.join(HERE, "draw-bonus.py"))
db = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(db)
Fig, YEL, BLU, GRN, ORA, LAV, RED, GRY, WHT = (db.Fig, db.YEL, db.BLU, db.GRN, db.ORA, db.LAV,
                                               db.RED, db.GRY, db.WHT)


#--------------------------------------
# The arranger: from the card to the speaker
#--------------------------------------
def arranger():
    f = Fig("lab22-arranger", 1600, 900, "The arranger: one chip, from songs to sound",
            "learned on the board, composed by the network, arranged by rules, played on 32 voices")
    # the card
    f.box(60, 150, 220, 150, "microSD card\n\nSONGS.BIN: 165 songs\nBANK.BIN: 7 instruments,\n"
          "74 recordings, 5.84 MB", GRY)
    # 1. learn
    f.head(340, 110, 400, "<b>1. Learn</b>: once, at start")
    f.box(340, 150, 300, 150, "the downbeat perceptron\n20 facts x 36 guesses a song,\n"
          "40 rounds over the songs:\nnudge the weights on each miss", BLU)
    f.arrow(280, 225, 340, 225)
    # 2. compose
    f.head(700, 110, 400, "<b>2. Compose</b>: step 7")
    f.box(700, 150, 260, 150, "the network on the MAC array,\nits draw in the MAC:\n"
          "a tune, note by note", LAV)
    # 3. arrange
    f.head(1020, 110, 500, "<b>3. Arrange</b>: rules, a bar ahead")
    f.box(1020, 150, 240, 70, "the parts: lead, saz, clarinet,\nud, cello drone, two def", YEL)
    f.box(1020, 230, 240, 70, "the meter and bar 1:\nthe perceptron's guess", BLU)
    f.arrow(960, 225, 1020, 225)
    f.arrow(640, 225, 700, 225, db.INK)
    f.line([(490, 300), (490, 340), (1140, 340), (1140, 300)], db.INK, 2, arrow=True, dashed=True)
    f.text(560, 345, 520, 24, "the weights: 20 numbers in DMEM", fs=14, align="center")
    f.box(1320, 150, 220, 150, "the notes, in time order\n(a queue in the SDRAM):\n"
          "when, which part, pitch,\nloudness, swell, vibrato", YEL)
    f.arrow(1260, 185, 1320, 225)
    # 4. play
    f.head(340, 420, 600, "<b>4. Play</b>: the firmware")
    f.box(340, 460, 300, 170, "a voice for each note:\na free one, else an open fifth,\n"
          "else the oldest key up or note;\nan open course: its own\n\nswell and vibrato:\nloudness and pitch, each ms", YEL)
    f.line([(1430, 300), (1430, 400), (300, 400), (300, 545), (340, 545)], db.INK, 2, arrow=True)
    f.head(700, 420, 600, "<b>The chip</b>: lab_22_9")
    f.box(700, 460, 300, 170, "32 voices (wave table, lab 18)\neach: a recording, its loop,\n"
          "a step for the pitch,\na gain for the loudness\nat most 2,502 clocks a sample", ORA)
    f.arrow(640, 545, 700, 545)
    f.box(1320, 460, 220, 75, "SDRAM: the\nrecordings", GRY)
    f.box(1060, 555, 200, 75, "I2S: 24,107\nsamples a second", GRN)
    f.arrow(1000, 497, 1320, 497)
    f.arrow(1000, 590, 1060, 592)
    f.box(1320, 555, 220, 75, "the speaker", GRN)
    f.arrow(1260, 592, 1320, 592)
    f.line([(170, 300), (170, 700), (1570, 700), (1570, 497), (1540, 497)], db.INK, 2, arrow=True, dashed=True)
    f.text(500, 705, 700, 24, "BANK.BIN into the SDRAM, once", fs=14, align="center")
    f.text(60, 760, 1480, 90, "Chip: 11,952 of 20,736 logic cells, 35 of 46 block RAMs, 8 of 24 "
           "DSPs, 108 MHz met. Firmware: 28.2 of 32 KB IMEM, 2 of 4 KB DMEM (the rest: stack).",
           fs=16, align="left")
    f.save()


#--------------------------------------
# The perceptron: one neuron
#--------------------------------------
FACTS = ("time on the first beats", "... on the middle beats", "... on the other beats",
         "... on eighths between", "... on sixteenths", "long notes on the first beats",
         "... on the middle beats", "... on the other beats", "... on eighths between",
         "... on sixteenths", "the first note on a first beat", "the last note on a first beat",
         "the tune ends on a bar line", "the guess is 2/4", "the guess is 3/4", "the guess is 4/4",
         "first-beat notes longer than the one before", "... after two short notes",
         "... a leap up", "a pickup that leads in")


def perceptron():
    f = Fig("lab22-perceptron", 1600, 980, "Perceptron: one neuron finds the downbeat",
            "each guess (2/4, 3/4 or 4/4; where bar 1 starts) gets a score: the highest wins")
    f.head(60, 110, 500, "<b>Inputs</b>: 20 facts of one guess")
    for i, t in enumerate(FACTS):
        f.box(60, 150 + i * 38, 400, 32, t, WHT, fs=14, extra="align=left;")
        f.box(500, 150 + i * 38, 90, 32, f"x w{i + 1}", BLU, fs=14)
        f.arrow(460, 166 + i * 38, 500, 166 + i * 38)
        f.line([(590, 166 + i * 38), (680, 530)], db.INK, 1)
    f.head(500, 110, 200, "<b>Weights</b>")
    f.box(680, 470, 160, 120, "sum\n=\nthe guess's\nscore", LAV, fs=16)
    f.head(900, 370, 640, "<b>Decision</b>: the best of 36 guesses (an example)")
    rows = (("2/4, bar 1 at the first note", "1,840", WHT), ("2/4, bar 1 at the second note",
                                                              "2,310", GRN),
            ("3/4, bar 1 at the first note", "1,120", WHT), ("... 33 more guesses", "...", GRY))
    for k, (g, sc, c) in enumerate(rows):
        f.box(900, 410 + k * 50, 360, 40, g, c, fs=14)
        f.box(1270, 410 + k * 50, 100, 40, sc, c, fs=14)
    f.arrow(840, 530, 900, 530)
    f.box(1410, 460, 130, 60, "the\ndownbeat", GRN, fs=15)
    f.arrow(1370, 480, 1410, 490)
    f.head(900, 680, 640, "<b>Learning</b>: from the songs' bar lines")
    f.box(900, 720, 640, 160, "the best guess is wrong?\nw = w + (facts of the right guess - facts of the wrong one)\n"
          "40 rounds over the songs; then the average of all\nthe weights it had: steadier than the last ones", YEL, fs=15, extra="align=left;spacingLeft=14;")
    f.save()


if __name__ == "__main__":
    arranger()
    perceptron()
