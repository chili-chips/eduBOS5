#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 18, part 3: the bench's song. Python 3, stdlib only.
#
#   usage: make_mod.py <out dir>
#
# TEST.MOD, ours: 0.6 s that use every effect mod_player.c knows, on four
# small recordings: a square wave, a saw a little out of tune, a string
# with an attack and a loop, a drum. Also files.lst and the hex file, for
# sd_card_model.

import math
import os
import random
import sys


# the periods of the Amiga's three octaves, from C-1 (856) to B-3 (113)
NOTES = "C- C# D- D# E- F- F# G- G# A- A# B-".split()
PERIODS = [856, 808, 762, 720, 678, 640, 604, 570, 538, 508, 480, 453,
           428, 404, 381, 360, 339, 320, 302, 285, 269, 254, 240, 226,
           214, 202, 190, 180, 170, 160, 151, 143, 135, 127, 120, 113]


def period(note):
    """C-2 -> 428"""
    return PERIODS[12 * (int(note[2]) - 1) + NOTES.index(note[:2])]


def cell(note=None, sample=0, fx=0, arg=0):
    """note: a name, or a period."""
    p = period(note) if isinstance(note, str) else note or 0
    return bytes([(sample & 0xF0) | (p >> 8), p & 0xFF, ((sample & 15) << 4) | fx, arg])


def pcm(values):
    return bytes(max(-128, min(127, int(round(v)))) & 0xFF for v in values)


def mod(title, samples, order, patterns):
    """samples: (name, data, finetune, volume, loop start, loop length), in bytes.
    patterns: lists of rows, a row four cells, filled up to 64."""
    out = title.encode().ljust(20, b"\0")
    for i in range(31):
        name, data, fine, vol, loop, llen = samples[i] if i < len(samples) else ("", b"", 0, 0, 0, 2)
        out += name.encode().ljust(22, b"\0") + (len(data) // 2).to_bytes(2, "big")
        out += bytes([fine & 15, vol]) + (loop // 2).to_bytes(2, "big") + (llen // 2).to_bytes(2, "big")
    out += bytes([len(order), 127]) + bytes(order).ljust(128, b"\0") + b"M.K."
    for rows in patterns:
        for r in range(64):
            row = rows[r] if r < len(rows) else []
            out += b"".join(row[c] if c < len(row) and row[c] else cell() for c in range(4))
    for s in samples:
        out += s[1]
    return out


def sounds():
    rnd = random.Random(18)
    square = pcm([90 if i < 16 else -90 for i in range(32)])
    saw = pcm([100 - 200 * i / 63 for i in range(64)])
    string = pcm([80 * math.sin(2 * math.pi * i / 32) + 40 * math.sin(6 * math.pi * i / 32)
                  * max(0.2, 1 - i / 300) for i in range(640)])
    drum = pcm([(110 * math.sin(2 * math.pi * 6 * math.sqrt(i / 40)) + rnd.uniform(-25, 25))
                * (1 - i / 1200) for i in range(1200)])
    return [("square", square, 0, 48, 0, 32), ("saw, flat", saw, -3, 40, 0, 64),
            ("string", string, 2, 64, 512, 128), ("drum", drum, 0, 64, 0, 2)]


def test_mod():
    c = cell
    a = [  # speed 2, 250 bpm: a row is 20 ms
        [c("C-2", 1, 0xF, 2), c("C-3", 3), c("C-1", 2), c("C-2", 4, 0xF, 250)],
        [c(fx=0, arg=0x47), c(fx=1, arg=5), c(fx=2, arg=9), None],
        [c(fx=0, arg=0x37), c("G-2", 3, 3, 40), c(fx=0xA, arg=0x05), c("C-2", 4, 9, 2)],
        [c(fx=0xC, arg=0), c(fx=3), c(fx=0xA, arg=0x40), None],
        [c(fx=0xC, arg=64), c(fx=5, arg=0x03), c("E-2", 2, 4, 0x8F), c("A-2", 4, 0xE, 0xC1)],
        [c("G-3", 1), c(fx=3), c(fx=4), None],
        [c(fx=0xE, arg=0x13), c("B-3", 3, 1, 40), c(fx=6, arg=0x20), c("C-3", 4, 9, 0)],
        [c(fx=0xE, arg=0x25), c("C-1", 3, 2, 200), c(fx=6, arg=0x04), None],
        [c(fx=0xE, arg=0xA7), c(sample=3), c("D-2", 0), c("C-2", 4, 9, 9)],
        [c(fx=0xE, arg=0xB9), c(fx=0xC, arg=80), None, None],
        [c("A-1", 1, 0xD, 0x54), None, c(fx=0xF, arg=3), None],
    ]
    b = [[]] * 54 + [
        [c("F-2", 1), c("A-2", 3), c("C-1", 2), c("C-2", 4)],
        [c(fx=0, arg=0x59), c(fx=0, arg=0xFF), None, c("E-2", 4, 3, 60)],
        [None, c("A-3", 3, 4, 0xF7), None, None],
        [None, c(fx=4), c(fx=0xF, arg=125), None],
        [None, None, c(fx=0xB, arg=2), None],
    ]
    d = [[c("C-2", 1), c("E-2", 1), c("G-2", 1), c("C-3", 1)],
         [c(fx=0xB, arg=0), None, None, None]]
    return mod("lab 18 part 3 test", sounds(), [0, 1, 2], [a, b, d])


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: make_mod.py <out dir>")
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    data = test_mod()
    with open(os.path.join(out, "TEST.MOD"), "wb") as f:
        f.write(data)
    hexf = os.path.join(out, "TEST.MOD.hex")
    with open(hexf, "w") as f:
        f.write("".join(f"{b:02x}\n" for b in data))
    with open(os.path.join(out, "files.lst"), "w") as f:
        f.write(f"TEST.MOD {hexf} {len(data)}\n")
    print(f"make_mod: TEST.MOD, {len(data)} bytes")


if __name__ == "__main__":
    main()
