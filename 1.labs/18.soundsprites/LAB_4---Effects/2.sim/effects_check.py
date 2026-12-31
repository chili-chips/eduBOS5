#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 18, part 4: what the effects do, measured from tb_effects' samples.
#   echo    the click comes back every 300 ms, half as loud each time
#   chorus  the copy's pitch swings: its largest shift, in cents
#   reverb  the time to fall 60 dB (Schroeder's backward sum)
# Python 3 with numpy.   usage: effects_check.py effects.txt

import sys

import numpy as np

RATE = 108e6 / (64 * 70)
CLICK, TONE = 48000, 48300  # tb_effects' parts

x, echo, chorus, reverb = np.loadtxt(sys.argv[1]).T
bad = 0


def check(ok, what):
    global bad
    bad += not ok
    print(f"effects_check: {'ok   ' if ok else 'ERROR'} {what}")


hits = np.flatnonzero(echo[:CLICK])
check(list(hits) == [7232 * k for k in range(7)], f"echo: at {', '.join(f'{h / RATE * 1000:.0f}' for h in hits)} ms")
check(list(echo[hits]) == [32000 // 2**k for k in range(7)], f"echo: {', '.join(f'{v:.0f}' for v in echo[hits])}")

# the copy alone: twice the chorus less the tone; its pitch from its phase
a, b = CLICK + 1000, CLICK + TONE
late = 2 * chorus[a:b] - x[a:b]
n = np.arange(a, b)
z = late * np.exp(-2j * np.pi * 441 / RATE * n)
w = np.hanning(1200)
z = np.convolve(z, w / w.sum(), "valid")[::200]
hz = np.diff(np.unwrap(np.angle(z))) / (2 * np.pi) * RATE / 200
cents = 1200 * np.log2(1 + hz / 441)
check(13 < cents.max() < 15 and -15 < cents.min() < -13,
      f"chorus: the copy goes {cents.max():+.1f} to {cents.min():+.1f} cents")

wet = reverb[1:CLICK]  # after the click itself
e = np.cumsum(wet[::-1] ** 2)[::-1]
db = 10 * np.log10(e / e[0] + 1e-20)
t5, t35 = np.argmax(db < -5), np.argmax(db < -35)
rt = 2 * (t35 - t5) / RATE
check(0.9 < rt < 1.1, f"reverb: 60 dB down in {rt:.2f} s")
dens = np.count_nonzero(np.abs(wet[int(0.1 * RATE):int(0.2 * RATE)]) > 0)
check(dens > 500, f"reverb: {dens} echoes between 100 and 200 ms")
t = slice(CLICK + 24000, CLICK + TONE)
print(f"effects_check: a tone of 12000: echo {abs(echo[t]).max():.0f}, chorus {abs(chorus[t]).max():.0f}, "
      f"reverb {abs(reverb[t]).max():.0f}")
sys.exit(bad != 0)
