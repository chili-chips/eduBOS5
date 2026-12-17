#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 15, part 3: tricks of the trade, each as a few lines of arithmetic, and
# what it buys against the lab's own sines (sine_spectrum.py's metrics):
#   - phase dithering: noise on the phase before the table drops its bits
#   - coarse and fine tables (Sunderland): sin(a + b + c) from two small ones
#   - a Taylor step: sin(t + d) = sin t + d cos t, the cosine from the same
#     table
#   - sin - x: what is left after a straight line, in fewer bits
#   - CORDIC, half the steps and one multiply: sin z = z for a small z
#
#   python3 2.sim/tricks.py

import math
import random

import numpy as np

from sine_spectrum import coherent, cordic, table

Q = 256  # the lab's table: 256 entries a quarter, 1024 a period
U = 2 * math.pi / 1024  # one entry, in radians


def tab(i):
    """the lab's table, any of the 1024 entries: mirrored and negated"""
    idx = i % Q
    if (i // Q) % 2:
        idx = Q - 1 - idx
    v = round(32767 * math.sin(U * (idx + 0.5)))
    return -v if (i % 1024) >= 512 else v


rng = random.Random(1)


def dither(p):
    """the table, with noise of up to one entry added to the phase first"""
    return table((p + rng.getrandbits(22)) & 0xFFFFFFFF, 10)


# Sunderland: a 4096-entry quarter (14-bit phase) from two tables of 256.
# Address k = A B C, 4 bits each; the angle is (k + 1/2) quarter-steps u.
# sin(a + b + c) = sin(a + b + cm) + cos(a + b + cm) sin(c - cm), and in the
# second term b is replaced by its middle: it is small, so that costs little.
UQ = (math.pi / 2) / 4096
T1 = [[round(32767 * math.sin(UQ * (a * 256 + b * 16 + 8))) for b in range(16)]
      for a in range(16)]
T2 = [[round(32767 * math.cos(UQ * (a * 256 + 136)) * math.sin(UQ * (c + 0.5 - 8)))
       for c in range(16)] for a in range(16)]


def sunderland(p):
    i = p >> 18  # 14 bits: 4096 a quarter
    k = i & 4095
    if (i >> 12) & 1:
        k = 4095 - k
    v = T1[k >> 8][(k >> 4) & 15] + T2[k >> 8][k & 15]
    return -v if (i >> 13) & 1 else v


def full4096(p):
    return table(p, 14)


def taylor(p):
    """the lab's table and its cosine (the same table, a quarter on), d: the
    phase's next 10 bits, from the entry's middle; one multiply"""
    i = p >> 22
    d = ((p >> 12) & 1023) - 511.5  # in 1024ths of an entry
    return tab(i) + round(U * d / 1024 * tab(i + 256))


def half_cordic(p, n):
    """n CORDIC steps, then the last bit of angle z by one multiply each for
    x and y: sin z = z, cos z = 1 for a small z"""
    gain = 1.0
    for i in range(n):
        gain /= math.sqrt(1 + 2.0 ** (-2 * i))
    x, y = round(gain * 32767 * 8), 0
    atan = [round(math.atan(2.0 ** -i) / (2 * math.pi) * (1 << 20)) for i in range(n)]
    p20 = p >> 12
    a = p20 - (1 << 20) if p20 >= (1 << 19) else p20
    z = (1 << 19) - a if a >= (1 << 18) else (-(1 << 19) - a if a < -(1 << 18) else a)
    for i in range(n):
        if z >= 0:
            x, y, z = x - (y >> i), y + (x >> i), z - atan[i]
        else:
            x, y, z = x + (y >> i), y - (x >> i), z + atan[i]
    r = z * 2 * math.pi / (1 << 20)  # what is left, in radians: below 2**-n
    y = y + round(x * r)
    return max(-32767, min(32767, (y + 4) >> 3))


def bits(lo, hi):
    return math.ceil(math.log2(hi - lo + 1))


if __name__ == "__main__":
    print(f"{'sine':44s} {'memory':>12s} {'SINAD dB':>9s} {'SFDR dB':>8s} {'largest':>8s}")
    for name, mem, fun in (
            ("the table (sine_rom)", "256 x 15", lambda p: table(p, 10)),
            ("the table, phase dithered", "256 x 15", dither),
            ("a table of 4096 a quarter", "4096 x 15", full4096),
            ("Sunderland: 4096 a quarter from two tables", "2 x 256", sunderland),
            ("the table + a Taylor step (one multiply)", "256 x 15", taylor),
            ("CORDIC, 16 steps", "", lambda p: cordic(p >> 12, 16)),
            ("CORDIC, 8 steps", "", lambda p: cordic(p >> 12, 8)),
            ("CORDIC, 8 steps + one multiply", "", lambda p: half_cordic(p, 8)),
            ("CORDIC, 9 steps + one multiply", "", lambda p: half_cordic(p, 9))):
        sinad, sfdr, emax = coherent(fun)
        print(f"{name:44s} {mem:>12s} {sinad:9.1f} {sfdr:8.1f} {emax:8.1f}")

    # sin - x: the quarter's 256 entries less a straight line from 0 to
    # 32767, 128 an entry: x is the address shifted, no table, no multiply
    s = [round(32767 * math.sin(U * (i + 0.5))) for i in range(Q)]
    x = [128 * i + 64 for i in range(Q)]
    d = [a - b for a, b in zip(s, x)]
    print(f"\nsin - x: sin {min(s)} to {max(s)}, {bits(min(s), max(s))} bits; "
          f"sin - x {min(d)} to {max(d)}, {bits(min(d), max(d))} bits; the same "
          f"numbers back, exactly")
    print(f"Sunderland's second table: {min(min(r) for r in T2)} to "
          f"{max(max(r) for r in T2)}, {bits(min(min(r) for r in T2), max(max(r) for r in T2))}"
          f" bits")
