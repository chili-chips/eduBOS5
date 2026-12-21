#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Checks the spectrum of a bench's sound (lab 17, additive synthesis): the
# level of each partial, the partials that must be absent, the peaks of a
# bell, how fast each partial dies. wav_notes.py checks a note's pitch; this
# one looks inside the note.
#
#   usage: wav_partials.py <sound> <checks> [--wav out.wav]
#
# <sound>: a .wav from the pins (i2s_wav.sv; the left channel), or a .txt of
# samples, one a line (a bench with no I2S). --wav: also write the samples
# as a .wav, to listen to.
# <checks>: one a line, written by the bench; sample numbers count the
# bench's samples (the synth's), the first 0:
#   rate R                          the sample rate (Hz)
#   align S v0 v1 ...               the bench's samples S, S+1 ...: where
#                                   they are in the .wav (the FIFO's delay)
#   level NAME FIRST N HZ AMP DB    the partial at HZ has amplitude AMP,
#                                   within DB dB
#   absent NAME FIRST N HZ MAX      no partial at HZ: amplitude below MAX
#   max NAME FIRST N PEAK PCT       the largest |sample| is PEAK, within PCT %
#   peak NAME FIRST N LO HI         a peak of the spectrum within LO - 1 Hz
#                                   to HI + 1 Hz (LO = HI for one partial; a
#                                   pair that beats: its two frequencies)
#   end NAME FIRST N HZ T PCT       the partial at HZ, falling in a straight
#                                   line, reaches 0 T samples after FIRST,
#                                   within PCT %: the line through where it
#                                   crosses 3/4 and 1/4 of its peak
#   alias NAME FIRST N HZ MAXDB     the largest peak that is not a harmonic
#                                   of HZ, against the first harmonic: at
#                                   most MAXDB dB ("-": printed only)
# A level is the amplitude of the sine at exactly HZ: one bin of a Fourier
# transform (a Hann window over the N samples), computed at that frequency.
# Prints a line a check; exits 1 if one fails. Standard library only.

import cmath
import math
import struct
import sys
import wave


def read_sound(path):
    if path.endswith(".txt"):
        return [int(v) for v in open(path, encoding="utf-8").read().split()]
    with wave.open(path, "rb") as w:
        ch, n = w.getnchannels(), w.getnframes()
        raw = w.readframes(n)
    return list(struct.unpack(f"<{n * ch}h", raw)[::ch])  # the left channel


def write_wav(path, s, rate):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(int(round(rate)))
        w.writeframes(struct.pack(f"<{len(s)}h", *s))


def hann(n):
    return [0.5 - 0.5 * math.cos(2 * math.pi * (i + 0.5) / n) for i in range(n)]


def amplitude(seg, win, hz, rate):
    """the amplitude of the sine at hz: one bin of the windowed transform"""
    w = cmath.exp(-2j * math.pi * hz / rate)
    acc, z = 0j, 1 + 0j
    for x, h in zip(seg, win):
        acc += x * h * z
        z *= w
    return 2 * abs(acc) / sum(win)


def fft(x):
    """radix 2, in place of numpy: len(x) a power of 2"""
    n = len(x)
    if n == 1:
        return x
    even, odd = fft(x[0::2]), fft(x[1::2])
    t = [cmath.exp(-2j * math.pi * k / n) * odd[k] for k in range(n // 2)]
    return [even[k] + t[k] for k in range(n // 2)] + [even[k] - t[k] for k in range(n // 2)]


def blackman_harris(n):
    a = (0.35875, 0.48829, 0.14128, 0.01168)
    return [a[0] - a[1] * math.cos(2 * math.pi * i / n) + a[2] * math.cos(4 * math.pi * i / n)
            - a[3] * math.cos(6 * math.pi * i / n) for i in range(n)]


def db(a, b):
    return 20 * math.log10(max(a, 1e-9) / max(b, 1e-9))


def main():
    args = sys.argv[1:]
    out = None
    if "--wav" in args:
        i = args.index("--wav")
        out = args[i + 1]
        del args[i:i + 2]
    if len(args) != 2:
        sys.exit("usage: wav_partials.py <sound.wav|.txt> <checks> [--wav out.wav]")
    s = read_sound(args[0])
    rate, offset, fails, checked = 24107.142857, 0, 0, 0
    lines = [ln.split() for ln in open(args[1], encoding="utf-8")
             if ln.strip() and not ln.startswith("#")]
    for w in lines:  # first the rate and where the bench's samples are
        if w[0] == "rate":
            rate = float(w[1])
    for w in lines:
        if w[0] != "align":
            continue
        first, want = int(w[1]), [int(v) for v in w[2:]]
        hits = [i for i in range(len(s) - len(want)) if s[i:i + len(want)] == want]
        if not hits:
            print("wav_partials: FAIL: the bench's samples are not in the sound")
            return 1
        offset = hits[0] - first
    if out:
        write_wav(out, s, rate)
    print(f"wav_partials: {args[0]}: {len(s)} samples, {len(s) / rate:.3f} s")
    for w in lines:
        kind = w[0]
        if kind == "rate":
            continue
        if kind == "align":
            print(f"  align: the bench's sample 0 is the sound's {offset}")
            continue
        name, first, n = w[1], int(w[2]) + offset, int(w[3])
        if first < 0 or first + n > len(s):
            print(f"  {name}: samples {first} to {first + n} not in the sound  FAIL")
            fails += 1
            continue
        seg = s[first:first + n]
        ok = True
        if kind == "level":
            hz, want, tol = float(w[4]), float(w[5]), float(w[6])
            a = amplitude(seg, hann(n), hz, rate)
            e = db(a, want)
            ok = abs(e) <= tol
            print(f"  {name}: {hz:8.2f} Hz: {a:8.1f}, want {want:8.1f}: {e:+.3f} dB"
                  f"{'' if ok else '  FAIL'}")
        elif kind == "absent":
            hz, top = float(w[4]), float(w[5])
            a = amplitude(seg, hann(n), hz, rate)
            ok = a <= top
            print(f"  {name}: {hz:8.2f} Hz: {a:8.1f}, at most {top:.1f}: absent"
                  f"{'' if ok else '  FAIL'}")
        elif kind == "max":
            want, pct = float(w[4]), float(w[5])
            a = max(abs(v) for v in seg)
            e = 100 * (a / want - 1)
            ok = abs(e) <= pct
            print(f"  {name}: peak {a}, want {want:.0f}: {e:+.2f} %{'' if ok else '  FAIL'}")
        elif kind == "peak":
            lo, hi = float(w[4]), float(w[5])
            win = hann(n)
            grid = [lo * 0.97 + i * (hi * 1.03 - lo * 0.97) / 600 for i in range(601)]
            amps = [amplitude(seg, win, f, rate) for f in grid]
            k = max(range(len(grid)), key=lambda i: amps[i])
            f = grid[k]
            ok = lo - 1 <= f <= hi + 1 and 0 < k < len(grid) - 1
            span = f"{lo:.2f} Hz" if lo == hi else f"{lo:.2f} to {hi:.2f} Hz"
            print(f"  {name}: a peak at {f:8.2f} Hz, want {span}{'' if ok else '  FAIL'}")
        elif kind == "end":
            hz, want, pct = float(w[4]), float(w[5]), float(w[6])
            frame, hop = 1024, 128
            win = hann(frame)
            pts = [(i + frame / 2, amplitude(seg[i:i + frame], win, hz, rate))
                   for i in range(0, n - frame, hop)]
            m = max(range(len(pts)), key=lambda i: pts[i][1])

            def cross(x):  # when it falls through x times the peak
                lvl = pts[m][1] * x
                for (t0, a0), (t1, a1) in zip(pts[m:], pts[m + 1:]):
                    if a1 < lvl <= a0:
                        return t0 + (a0 - lvl) / (a0 - a1) * (t1 - t0)
                return None

            hi, lo = cross(0.75), cross(0.25)
            t = None if hi is None or lo is None else lo + (lo - hi) / 2
            ok = t is not None and abs(t / want - 1) * 100 <= pct
            got = "never" if t is None else f"{t:.0f} ({t / rate * 1000:.1f} ms)"
            print(f"  {name}: {hz:8.2f} Hz: gone after {got}, want {want:.0f}"
                  f" ({want / rate * 1000:.1f} ms){'' if ok else '  FAIL'}")
        elif kind == "alias":
            hz, limit = float(w[4]), w[5]
            size = 1 << max(12, (n - 1).bit_length())
            win = blackman_harris(n)
            spec = fft([v * h for v, h in zip(seg, win)] + [0] * (size - n))
            mag = [abs(x) for x in spec[:size // 2]]
            bw = 4.5 * rate / n  # the window's main lobe, each side
            near = lambda f: abs(f - hz * round(f / hz)) <= bw and round(f / hz) >= 1
            k1 = round(hz * size / rate)
            fund = max(mag[max(k1 - 3, 0):k1 + 4])
            spur = max(m for i, m in enumerate(mag) if not near(i * rate / size) and
                       i * rate / size > bw)
            e = db(spur, fund)
            ok = limit == "-" or e <= float(limit)
            print(f"  {name}: the largest peak off the harmonics: {e:6.1f} dB against the first"
                  f"{'' if limit == '-' else f', want {limit} dB or less'}"
                  f"{'' if ok else '  FAIL'}")
        else:
            sys.exit(f"wav_partials: unknown check {kind}")
        fails += not ok
        checked += 1
    print(f"wav_partials: {checked} check(s), {fails} failed")
    return 1 if fails or checked == 0 else 0


if __name__ == "__main__":
    sys.exit(main())

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
