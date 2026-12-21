#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 18, part 3: a tune for the board, as a .MOD file. Any one-voice .mid
# (4.sw/music) on this lab's string and drum (sounds.py), with a bass and
# an echo of our own. Python 3, stdlib only.
#
#   usage: make_tune.py [-o OUT.MOD] SONG.mid
#
#   channel 1  the tune, an octave down; a little vibrato on long notes
#   channel 2  the bass: each bar's first note, an octave lower
#   channel 3  the drum, on the quarters
#   channel 4  the tune again, 3 rows late and softer: an echo
#
# A row is a sixteenth. Play the file on the board (copy it to the card),
# or in any MOD player on a PC.

import argparse
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path += [os.path.join(HERE, "2.sim"), os.path.join(HERE, "../../../4.sw/music"),
             os.path.join(HERE, "../1.gowin/src")]
sys.dont_write_bytecode = True

import make_mod
import mid2c


def recordings():
    """The string and the drum of sounds.py, in 8 bits, the string's loop kept."""
    text = open(os.path.join(HERE, "../1.gowin/src/sounds_pkg.sv")).read()
    words = [int(w, 16) for w in re.findall(r"32'h([0-9a-f]{8})", text)]
    s = [((w >> k & 0xFFFF) ^ 0x8000) - 0x8000 for w in words for k in (0, 16)]
    string, drum = s[:3072], s[3072:]
    top = max(map(abs, string)), max(map(abs, drum))
    return (make_mod.pcm(v * 120 / top[0] for v in string),
            make_mod.pcm(v * 120 / top[1] for v in drum))


def period(key):
    """The period for MIDI note `key`, one of the format's 36: PC players
    move any other to the nearest. At C-2 (428) the string sounds 150.7 Hz,
    45 cents over D3 (key 50); its finetune, -4, takes 50 off."""
    return make_mod.PERIODS[key - 50 + 12]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-o")
    ap.add_argument("song")
    a = ap.parse_args()
    div, tracks = mid2c.read_midi(a.song)
    notes, tempos, sigs, title = mid2c.melody(div, tracks, a.song)
    row = div // 4  # ticks
    bpm = round(6 * 2.5 / (tempos[0][1] / 4e6))  # 6 ticks a row

    # the tune: a row's key; 0: the note ends here
    tune, t = {}, 0
    for key, ticks in notes:
        tune.setdefault(round(t / row), key)
        t += ticks
    rows = round(t / row)
    bars = {round(b / row) for b in mid2c.bar_starts(sigs, div, t)}

    string, drum = recordings()
    cell, out = make_mod.cell, []
    key = held = 0
    for r in range(rows + 8):
        line = [None] * 4
        if r in tune:
            key, held = tune[r], 0
            line[0] = cell(period(key - 12), 1) if key else cell(fx=0xC)
        elif key and held >= 3:
            line[0] = cell(fx=4, arg=0x52)
        held += 1
        if r in bars and r < rows and key:
            low = key - 24
            line[1] = cell(period(low if low >= 39 else low + 12), 1, *((0xF, bpm) if r == 0 else (0xC, 44)))
        if r % 4 == 0 and r < rows:
            line[2] = cell("G-3", 2, 0xC, 56 if r in bars else 24)
        if r - 3 in tune:
            k = tune[r - 3]
            line[3] = cell(period(k - 12), 1, 0xC, 18) if k else cell(fx=0xC)
        out.append(line)
    # the end: silence, and out of the pattern
    out[rows][0] = out[rows][1] = cell(fx=0xC)
    out[-1] = [cell(fx=0xC), cell(fx=0xC), cell(fx=0xD), cell(fx=0xC)]

    patterns = [out[i:i + 64] for i in range(0, len(out), 64)]
    data = make_mod.mod(title[:20], [("string", string, -4, 56, 2192, 880), ("drum", drum, 0, 64, 0, 2)],
                        list(range(len(patterns))), patterns)
    name = a.o or os.path.splitext(os.path.basename(a.song))[0][:8].upper() + ".MOD"
    with open(name, "wb") as f:
        f.write(data)
    print(f"make_tune: {name}: {title}, {len(out)} rows at {bpm} BPM, {len(data)} bytes")


if __name__ == "__main__":
    main()
