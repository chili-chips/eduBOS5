#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 21: what song_seq must write to the OPL3 for a .SEQ, worked out the
# plain way: the pitch from its formula, no table.
#
#   seq_ref.py <song.SEQ> <song.hex> <song.ref> [loops]
#
# song.hex: the events, a word a line, for the bench's memory. song.ref: a
# write a line: ms, register, data, both hex. A note's F-number may differ by
# the last bit from the table's rounding: the bench allows none, so the table
# must be right.

import struct
import sys

RATE = 49632


def pitch(note):
    """The block and F-number nearest the note, at the finest step that fits."""
    f = 440.0 * 2 ** ((note - 69) / 12)
    for block in range(8):
        n = round(f * 2 ** (20 - block) / RATE)
        if n < 1000:  # as the table: up to F#
            return block << 10 | n
    raise ValueError(note)


seq = open(sys.argv[1], "rb").read()[32:]
loops = int(sys.argv[4]) if len(sys.argv) > 4 else 1
words = struct.unpack(f"<{len(seq) // 4}I", seq)
with open(sys.argv[2], "w") as f:
    f.write("\n".join(f"{w:08x}" for w in words) + "\n")
t, held, out = 0, [0] * 9, []
for _ in range(loops):
    for w in words:
        t += w >> 20
        kind, num, dat = (w >> 18) & 3, (w >> 8) & 0x1FF, w & 0xFF
        if kind == 1:
            held[num] = pitch(dat)
            out.append((t, 0xA0 + num, held[num] & 0xFF))
            out.append((t, 0xB0 + num, 0x20 | held[num] >> 8))
        elif kind == 0:
            out.append((t, 0xB0 + num, held[num] >> 8))
        elif kind == 2:
            out.append((t, num, dat))
with open(sys.argv[3], "w") as f:
    f.write("\n".join(f"{t} {r:x} {d:x}" for t, r, d in out) + "\n")
print(f"seq_ref: {len(words)} events, {len(out)} writes, {t} ms")
