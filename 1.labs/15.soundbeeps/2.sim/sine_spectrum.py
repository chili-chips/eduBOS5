#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 15: how clean is each sine? A model of the RTL's arithmetic, number
# for number (it gives tb_sine's largest errors: the table 101, CORDIC 2),
# and the spectrum of a tone from each:
#   - CORDIC with 6 to 16 steps (cordic_sine, _rolled, _serial: the same
#     numbers)
#   - the table, 256 entries a quarter (sine_rom), and bigger ones: brute
#     force, 1024 to 65 536 a quarter
#   - the table with a straight line between two points (sine_interp)
# SINAD: the tone against everything else (noise and spurs); SFDR: the tone
# against the largest spur. Then the SFDR across notes, table and CORDIC.
#
#   python3 2.sim/sine_spectrum.py

import math

import numpy as np

RATE = 108e6 / 4480  # 24 107.14 Hz
NS = 1 << 20  # samples: the tone's phases on a grid of 2**20 a turn, finer
#                than every table (a tone on a table's own grid would hide its
#                errors: they would be a mere shift of the phase)
K = 65343  # the tone exactly on bin K, odd: every sample a different phase
STEP = K * (1 << 32) // NS  # 1502 Hz


def cordic(p20, n):
    """cordic_sine's arithmetic, n steps: the phase's top 20 bits to Q15"""
    gain = 1.0
    for i in range(n):
        gain /= math.sqrt(1 + 2.0 ** (-2 * i))
    x0 = round(gain * 32767 * 8)
    atan = [round(math.atan(2.0 ** -i) / (2 * math.pi) * (1 << 20)) for i in range(n)]
    a = p20 - (1 << 20) if p20 >= (1 << 19) else p20  # -180 to +180 degrees
    if a >= (1 << 18):
        z = (1 << 19) - a
    elif a < -(1 << 18):
        z = -(1 << 19) - a
    else:
        z = a
    x, y = x0, 0
    for i in range(n):
        if z >= 0:
            x, y, z = x - (y >> i), y + (x >> i), z - atan[i]
        else:
            x, y, z = x + (y >> i), y - (x >> i), z + atan[i]
    return max(-32767, min(32767, (y + 4) >> 3))


def table(p, bits):
    """sine_rom's way: a quarter of 2**bits entries, mirrored and negated"""
    n = 1 << bits
    q = n // 4
    i = p >> (32 - bits)
    idx = i % q
    if (i // q) % 2:
        idx = q - 1 - idx
    v = round(32767 * math.sin(2 * math.pi * (idx + 0.5) / n))
    return -v if i >= n // 2 else v


def point(j):
    return round(32767 * math.sin(2 * math.pi * j / 1024))


def interp(p):
    """sine_interp's way: the point j, the slope to j + 1, f in 1024ths"""
    p20 = p >> 12
    j = (p20 >> 10) & 255
    f = p20 & 1023
    if (p20 >> 18) & 1:  # going down: read backwards
        j, f = 255 - j, 1024 - f
    s = point(j) + (((point(j + 1) - point(j)) * f + 512) >> 10)
    return -s if (p20 >> 19) & 1 else s


def ideal(p):
    return round(32767 * math.sin(2 * math.pi * p / 2 ** 32))


SINES = ([("ideal 16-bit (rounding only)", ideal)]
         + [(f"CORDIC, {n} steps", (lambda n: lambda p: cordic(p >> 12, n))(n))
            for n in (6, 8, 10, 12, 14, 16)]
         + [(f"table, {1 << (b - 2)} a quarter", (lambda b: lambda p: table(p, b))(b))
            for b in (10, 12, 14, 16, 18)]
         + [("table, 256 + a line", interp)])


def coherent(fun):
    """SINAD, SFDR (dB), largest error: a tone on a bin, no window needed"""
    ph = [(k * STEP) & 0xFFFFFFFF for k in range(NS)]
    s = np.array([fun(p) for p in ph], float)
    spec = np.abs(np.fft.rfft(s)) ** 2
    sig = spec[K]
    spec[K] = 0
    spec[0] = 0
    err = s - 32767 * np.sin(2 * np.pi * np.array(ph, float) / 2 ** 32)
    return (10 * math.log10(sig / spec.sum()), 10 * math.log10(sig / spec.max()),
            float(np.abs(err).max()))


def sfdr_note(fun, f, n=65536):
    """SFDR (dB) of a note: off the bins, so a Blackman-Harris window"""
    step = round(f * 2 ** 32 / RATE)
    t = np.arange(n) / n
    w = (0.35875 - 0.48829 * np.cos(2 * np.pi * t) + 0.14128 * np.cos(4 * np.pi * t)
         - 0.01168 * np.cos(6 * np.pi * t))
    s = np.array([fun((k * step) & 0xFFFFFFFF) for k in range(n)], float) * w
    spec = np.abs(np.fft.rfft(s)) ** 2
    k = int(np.argmax(spec))
    rest = spec.copy()
    rest[max(0, k - 12):k + 13] = 0
    rest[:12] = 0
    return 10 * math.log10(spec[k] / rest.max())


if __name__ == "__main__":
    print(f"a tone of {STEP * RATE / 2 ** 32:.1f} Hz, {NS} samples")
    print(f"{'sine':30s} {'SINAD dB':>9s} {'SFDR dB':>8s} {'largest error':>14s}")
    for name, fun in SINES:
        sinad, sfdr, emax = coherent(fun)
        print(f"{name:30s} {sinad:9.1f} {sfdr:8.1f} {emax:14.1f}")
    print(f"\n{'note':6s} {'Hz':>8s} {'table SFDR':>11s} {'CORDIC SFDR':>12s}")
    for name, f in (("A3", 220.0), ("E4", 329.63), ("A4", 440.0), ("A5", 880.0),
                    ("C7", 2093.0)):
        print(f"{name:6s} {f:8.2f} {sfdr_note(lambda p: table(p, 10), f):11.1f} "
              f"{sfdr_note(lambda p: cordic(p >> 12, 16), f):12.1f}")
