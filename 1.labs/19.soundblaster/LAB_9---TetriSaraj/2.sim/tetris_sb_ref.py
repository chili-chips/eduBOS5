#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19, part 9: the music's twin. The firmware (4.sw/examples/tetris_sb.h)
# plays a song of lab 8 on the OPL3; this lists the notes it must key on,
# from the .mid file and the bank, worked out another way: each note's
# frequency from 440 Hz, its F-number from the OPL3's formula, in floating
# point. Python 3, stdlib only.
#
#   usage: tetris_sb_ref.py --bank GENMIDI.OP2 --program P --rate HZ
#                           [--loops N] -o <out> <song.mid>
#
# <out>: a key-on a line, "us voice block fnum": the time from the song's
# start (music time), the voice (channel 0 or 1), B0's block, the F-number.
# A note's time is the sum of the lengths before it, in the song's units
# (mid2c.py's score, as the firmware's table); TIE lengthens the note
# before, REST keys nothing. Voices: 1, or 2 for a patch with flag 4; each
# adds its own note offset. fnum = f x 2^(20 - block) / rate, the smallest
# block that keeps it under 1024.

import argparse
import math
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "..", "..", "4.sw", "music"))
import mid2c  # noqa: E402


def fnum(note, rate):
    note = max(0, min(127, note))
    f = 440.0 * 2 ** ((note - 69) / 12)
    for b in range(8):
        n = int(f * 2 ** (20 - b) / rate)
        if n < 1024:
            return b, n
    return 7, 1023


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bank", required=True)
    ap.add_argument("--program", type=int, required=True)
    ap.add_argument("--rate", type=int, required=True)
    ap.add_argument("--loops", type=int, default=2)
    ap.add_argument("-o", required=True)
    ap.add_argument("mid")
    a = ap.parse_args()

    bank = open(a.bank, "rb").read()
    at = 8 + 36 * a.program
    voices = 2 if struct.unpack_from("<H", bank, at)[0] & 4 else 1
    offset = [struct.unpack_from("<h", bank, at + 4 + 16 * v + 14)[0] for v in range(2)]
    title, notes, unit_us, _, _, _ = mid2c.score(a.mid)

    lines, t, worst = [], 0, 0.0
    for _ in range(a.loops):
        i = 0
        while i < len(notes):
            key, n = notes[i][0], notes[i][1]
            i += 1
            while i < len(notes) and notes[i][0] == mid2c.TIE:
                n += notes[i][1]
                i += 1
            if key != 0:
                for v in range(voices):
                    b, f = fnum(key + offset[v], a.rate)
                    lines.append(f"{t} {v} {b} {f}")
                    want = 440.0 * 2 ** ((key + offset[v] - 69) / 12)
                    got = f * a.rate / 2 ** (20 - b)
                    worst = max(worst, abs(1200 * math.log2(got / want)))
            t += n * unit_us
    with open(a.o, "w") as out:
        out.write("\n".join(lines) + "\n")
    print(f"tetris_sb_ref: {title}: program {a.program}, {voices} voice(s), "
          f"{len(lines)} key-ons in {a.loops} loop(s) of {t // a.loops / 1e6:.2f} s; "
          f"pitch within {worst:.1f} cents")


if __name__ == "__main__":
    main()
