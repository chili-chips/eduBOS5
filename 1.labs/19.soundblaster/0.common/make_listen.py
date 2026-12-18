#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19: hear a part against the golden model. Python 3, stdlib only.
#
#   usage: make_listen.py <csv> <part> <out_dir> [--lag L R] [--gain G] [--commit C]
#
# <csv>: a chip bench's trace, TRACE=1 (2.sim/output/lab19_<n>.csv: every
# sample of the RTL and of Nuked-OPL3). It writes three stereo WAVs at the
# chip's rate, 49 716 Hz, each with a short .txt beside it:
#   lab19_<n>-rtl.wav    the RTL, left and right
#   lab19_<n>-nuked.wav  Nuked-OPL3, A and B, at the bench's lags
#   lab19_<n>-diff.wav   RTL - Nuked, times G (default 256), clipped:
#                        silent where the two are bit-exact
# --lag L R: Nuked's sample k + L is the RTL's left k, k + R its right,
# as the bench compares them (default 1 0; parts 1 and 2: 0 -1).

import argparse
import csv
import os
import struct
import wave

RATE = 49716


def clip(v):
    return max(-32768, min(32767, v))


def write_wav(path, left, right):
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<hh", a, b) for a, b in zip(left, right)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("csv")
    ap.add_argument("part", type=int)
    ap.add_argument("out")
    ap.add_argument("--lag", type=int, nargs=2, default=[1, 0])
    ap.add_argument("--gain", type=int, default=256)
    ap.add_argument("--commit", default="?")
    a = ap.parse_args()

    rtl, ref = ([], []), ([], [])
    with open(a.csv) as f:
        for row in csv.DictReader(f):
            rtl[0].append(int(row["rtl_l"]))
            rtl[1].append(int(row["rtl_r"]))
            ref[0].append(int(row["a"]))
            ref[1].append(int(row["b"]))
    n = len(rtl[0])

    # Nuked moved by the lag, as the bench lines it up
    nuk = tuple([ref[ch][k + a.lag[ch]] if 0 <= k + a.lag[ch] < n else 0 for k in range(n)]
                for ch in (0, 1))
    diff = tuple([clip((x - y) * a.gain) for x, y in zip(rtl[ch], nuk[ch])] for ch in (0, 1))
    differ = sum(rtl[0][k] != nuk[0][k] or rtl[1][k] != nuk[1][k] for k in range(n))

    os.makedirs(a.out, exist_ok=True)
    what = {
        "rtl": "the RTL, left and right: what the board plays",
        "nuked": f"Nuked-OPL3 1.8, A and B, lags {a.lag[0]} {a.lag[1]} as the bench",
        "diff": f"RTL - Nuked, x {a.gain}, clipped: silent where bit-exact",
    }
    for kind, data in (("rtl", rtl), ("nuked", nuk), ("diff", diff)):
        name = f"lab19_{a.part}-{kind}.wav"
        write_wav(os.path.join(a.out, name), *data)
        with open(os.path.join(a.out, name + ".txt"), "w") as t:
            t.write(f"{name}: lab 19, part {a.part}; eduBOS5 commit {a.commit}\n"
                    f"{what[kind]}\n"
                    f"bench: tb_lab_19_{a.part} (Verilator, TRACE=1), the whole test tune\n"
                    f"{n} samples, stereo, 16 bits, {RATE} Hz; {differ} samples differ\n")
    print(f"make_listen.py: part {a.part}: {n} samples, {differ} differ -> {a.out}")


if __name__ == "__main__":
    main()
