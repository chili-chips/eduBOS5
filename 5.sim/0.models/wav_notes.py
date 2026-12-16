#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Checks a .wav file from the bench (i2s_wav.sv) against a note table: the
# pitch of each note, by its zero crossings, in the middle of the note's
# time (from the first sound on, each note as long as the table says).
#
#   usage: wav_notes.py <file.wav> <program.c> [--max-cents C] [--midi]
#
# The table: the first array of {hz, ms} pairs in the C file (the melody
# example's melody[]; whole or decimal numbers); hz 0 is a rest, which must
# be silent. Only the notes the file holds whole are checked. Prints a line
# a note: the table's pitch, the one measured, the error in cents; exits 1
# if a note is off by more than C cents (default 5) or a rest is not silent.
# --midi: the pairs are {MIDI note, ms} (beeps.c's tune[]): 69 is A4,
# 440 Hz, each semitone 2^(1/12) above the last; 0 is a rest.

import math
import re
import struct
import sys
import wave


def notes_of(c_file, midi):
    text = open(c_file, encoding="utf-8").read()
    m = re.search(r"\[\]\s*=\s*\{(.*?)\};", text, re.S)
    if not m:
        sys.exit(f"wav_notes: no table in {c_file}")
    num = r"(\d+(?:\.\d+)?)"
    pairs = re.findall(r"\{\s*" + num + r"\s*,\s*" + num + r"\s*\}", m.group(1))
    if midi:
        return [(440 * 2 ** ((float(n) - 69) / 12) if float(n) else 0.0, float(ms))
                for n, ms in pairs]
    return [(float(h), float(ms)) for h, ms in pairs]


def main():
    args = sys.argv[1:]
    max_cents = 5.0
    if "--max-cents" in args:
        i = args.index("--max-cents")
        max_cents = float(args[i + 1])
        del args[i:i + 2]
    midi = "--midi" in args
    if midi:
        args.remove("--midi")
    if len(args) != 2:
        sys.exit("usage: wav_notes.py <file.wav> <program.c> [--max-cents C] [--midi]")
    wav_file, c_file = args

    with wave.open(wav_file, "rb") as w:
        rate, ch, n = w.getframerate(), w.getnchannels(), w.getnframes()
        raw = w.readframes(n)
    s = struct.unpack(f"<{n * ch}h", raw)[::ch]  # the left channel
    print(f"wav_notes: {wav_file}: {n} samples, {rate} Hz, {ch} channel(s), {n / rate:.3f} s")

    start = next((i for i, v in enumerate(s) if v != 0), None)
    if start is None:
        print("wav_notes: FAIL: silence only")
        return 1
    fails = checked = 0
    pos = float(start)
    for k, (hz, ms) in enumerate(notes_of(c_file, midi)):
        length = rate * ms / 1000
        if pos + length > n:
            break
        a, b = int(pos + length / 5), int(pos + length * 4 / 5)  # the middle 60%
        seg = s[a:b]
        if hz == 0:
            ok = all(v == 0 for v in seg)
            print(f"  note {k + 1:2}: rest, {ms:g} ms: {'silent' if ok else 'NOT silent'}")
        else:
            # each upward zero crossing, between its two samples by a straight line
            ups = [i - seg[i] / (seg[i] - seg[i - 1])
                   for i in range(1, len(seg)) if seg[i - 1] < 0 <= seg[i]]
            if len(ups) < 3:
                ok = False
                print(f"  note {k + 1:2}: {hz:g} Hz, {ms:g} ms: no tone")
            else:
                f = (len(ups) - 1) * rate / (ups[-1] - ups[0])
                cents = 1200 * math.log2(f / hz)
                ok = abs(cents) <= max_cents
                print(f"  note {k + 1:2}: {hz:7.2f} Hz, {ms:g} ms: {f:8.2f} Hz, {cents:+6.2f} cents"
                      f"{'' if ok else '  FAIL'}")
        fails += not ok
        checked += 1
        pos += length
    print(f"wav_notes: {checked} note(s) checked, {fails} off (more than {max_cents} cents)")
    return 1 if fails or checked == 0 else 0


if __name__ == "__main__":
    sys.exit(main())

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
