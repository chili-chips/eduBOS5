#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 18, part 5: the RTL's sines, tb_tricks' samples, checked twice:
#   - each value against the trick's formula, from floating point and lab
#     15's tricks.py (the dither's noise is the RTL's own: its value must
#     be the table's at this step or the next)
#   - each sine's spectrum: SINAD, SFDR, the largest error, against the
#     numbers of lab 18's README
# Python 3 with numpy.   usage: tricks_check.py tricks.txt

import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "../../../15.soundbeeps/2.sim"))
sys.dont_write_bytecode = True
import tricks

ph, rom, less, dith, sund, tayl = np.loadtxt(sys.argv[1], dtype=np.int64).T
n, i = len(ph), ph >> 22
bad = 0


def check(ok, what):
    global bad
    bad += not ok
    print(f"tricks_check: {'ok   ' if ok else 'ERROR'} {what}")


tab = np.array([tricks.tab(k) for k in range(1024)])
# tricks.py's sums reach 32771; 16 bits end at 32767
fine = np.array([tricks.sunderland(k << 18) for k in range(1 << 14)]).clip(-32767, 32767)
d = ((ph >> 12) & 1023) - 512
tay = tab[i] + np.floor(2 * np.pi / 2**20 * d * tab[(i + 256) % 1024] + 0.5).astype(int)
check((rom == tab[i]).all(), f"the table: {n} samples as tricks.py's")
check((less == rom).all(), "sin - x: the same numbers")
check(((dith == tab[i]) | (dith == tab[(i + 1) % 1024])).all() and (dith != tab[i]).any(),
      "dither: always this step or the next")
check((sund == fine[ph >> 18]).all(), "coarse and fine: as tricks.py's")
check(abs(tayl - tay).max() <= 1, f"Taylor: within {abs(tayl - tay).max()} of the formula")

ideal = 32767 * np.sin(2 * np.pi * ph / 2.0**32)
# README: SINAD, SFDR, largest error; the margins for the noise
want = {"the table": (rom, 55.0, 60.2, 101), "dithered": (dith, 52.0, 98.5, 300),
        "coarse and fine": (sund, 78.2, 84.3, 8.2), "Taylor": (tayl, 94.7, 113.8, 1.1)}
for name, (s, sinad, sfdr, emax) in want.items():
    p = abs(np.fft.rfft(s.astype(float))) ** 2
    k = int(p.argmax())
    sig, p[k], p[0] = p[k], 0, 0
    a, b, e = 10 * np.log10(sig / p.sum()), 10 * np.log10(sig / p.max()), abs(s - ideal).max()
    line = f"{name}: SINAD {a:.1f} dB, SFDR {b:.1f} dB, largest error {e:.1f}"
    if n == 1 << 20:
        check(abs(a - sinad) < 0.3 and b > sfdr - 2 and e < emax * 1.05 + 0.1, line)
    else:
        print(f"tricks_check:       {line} (a short run: not judged)")
sys.exit(bad != 0)
