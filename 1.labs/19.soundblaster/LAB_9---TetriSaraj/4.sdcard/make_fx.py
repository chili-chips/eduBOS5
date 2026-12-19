#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19, part 9: TetriSaraj's sound effects, as the DSP plays them: 8-bit
# unsigned PCM, mono, 22050 Hz, no header (.RAW). Python 3, stdlib only.
# Made here, from sines and noise, so they are ours: no license to track.
#
#   usage: make_fx.py <out dir> [--wav]
#
# Into <out dir>, for the microSD card (with part 8's GENMIDI.OP2):
#   START.RAW  a game starts: E5, then A5, two bells
#   LOCK.RAW   a piece lands: a thud, a falling low tone and a click
#   LINE.RAW   a column clears: a rising whoosh, three bells A5 D6 A6
#   OVER.RAW   a life is lost: A4 E4 A3, a reedy tone that falls and wobbles
#   LEVEL.RAW  a new level: A4 C#5 E5 A5, bells that rise
# --wav: also a .wav of each, to listen on the PC.

import math
import os
import sys
import wave

RATE = 22050
PEAK = 110  # of 127: about -1 dB


def hz(note):
    return 440.0 * 2 ** ((note - 69) / 12)


class Noise:
    """xorshift32: the same noise every run, -1..1."""

    def __init__(self, seed):
        self.s = seed

    def next(self):
        s = self.s
        s ^= (s << 13) & 0xFFFFFFFF
        s ^= s >> 17
        s ^= (s << 5) & 0xFFFFFFFF
        self.s = s
        return s / 2147483648.0 - 1.0


def bell(buf, t0, f, dur, amp, decay):
    """A bell at t0 s: a sine and an inharmonic partial (2.76 f), each
    falling exponentially."""
    for i in range(int(dur * RATE)):
        t = i / RATE
        e = amp * math.exp(-t / decay) * min(1.0, t / 0.002)
        v = math.sin(2 * math.pi * f * t) + 0.35 * math.exp(-t / (decay / 3)) * math.sin(
            2 * math.pi * 2.76 * f * t)
        k = int(t0 * RATE) + i
        if k < len(buf):
            buf[k] += e * v


def start():
    buf = [0.0] * int(0.40 * RATE)
    bell(buf, 0.00, hz(76), 0.40, 0.55, 0.10)
    bell(buf, 0.09, hz(81), 0.31, 0.65, 0.12)
    return buf


def lock():
    buf = [0.0] * int(0.09 * RATE)
    n, lp, ph = Noise(0x1234567), 0.0, 0.0
    for i in range(len(buf)):
        t = i / RATE
        ph += 2 * math.pi * (170.0 - 900.0 * t) / RATE  # 170 Hz falling
        lp += 0.25 * (n.next() - lp)  # the click: noise, low-passed
        buf[i] = 0.9 * math.exp(-t / 0.025) * math.sin(ph) + 0.6 * math.exp(-t / 0.004) * lp
    return buf


def line():
    buf = [0.0] * int(0.50 * RATE)
    n, lp = Noise(0x2026EDB5), 0.0
    for i in range(int(0.22 * RATE)):  # the whoosh: noise, its filter opening
        t = i / RATE
        a = 0.05 + 0.6 * t / 0.22
        lp += a * (n.next() - lp)
        buf[i] = 0.45 * math.sin(math.pi * t / 0.22) * lp
    for k, note in enumerate((81, 86, 93)):
        bell(buf, 0.06 + 0.07 * k, hz(note), 0.30, 0.45, 0.09)
    return buf


def over():
    buf = [0.0] * int(1.00 * RATE)
    ph = 0.0
    for k, (note, t0, dur) in enumerate(((69, 0.0, 0.28), (64, 0.28, 0.28), (57, 0.56, 0.44))):
        f0 = hz(note)
        for i in range(int(dur * RATE)):
            t = i / RATE
            f = f0 * (1 - 0.03 * t / dur) * (1 + 0.012 * math.sin(2 * math.pi * 6 * t))
            ph += 2 * math.pi * f / RATE
            v = sum(math.sin(h * ph) / h for h in (1, 2, 3, 4, 5))  # a reed: harmonics
            e = min(1.0, t / 0.01) * (1 - t / dur) ** 0.7
            buf[int(t0 * RATE) + i] += 0.45 * e * v
    return buf


def level():
    buf = [0.0] * int(0.65 * RATE)
    for k, note in enumerate((69, 73, 76, 81)):
        bell(buf, 0.07 * k, hz(note), 0.65 - 0.07 * k, 0.40, 0.12)
    return buf


def to_u8(buf):
    peak = max(abs(v) for v in buf) or 1.0
    return bytes(max(0, min(255, int(round(128 + PEAK * v / peak)))) for v in buf)


FX = {"START.RAW": start, "LOCK.RAW": lock, "LINE.RAW": line, "OVER.RAW": over,
      "LEVEL.RAW": level}


def main():
    args = [a for a in sys.argv[1:] if a != "--wav"]
    if len(args) != 1:
        sys.exit("usage: make_fx.py <out dir> [--wav]")
    d = args[0]
    os.makedirs(d, exist_ok=True)
    for name, make in FX.items():
        data = to_u8(make())
        with open(os.path.join(d, name), "wb") as f:
            f.write(data)
        if "--wav" in sys.argv:
            with wave.open(os.path.join(d, name[:-4] + ".wav"), "wb") as w:
                w.setnchannels(1)
                w.setsampwidth(1)
                w.setframerate(RATE)
                w.writeframes(data)
        print(f"make_fx: {name}, {len(data)} bytes, {len(data) / RATE:.2f} s")


if __name__ == "__main__":
    main()
