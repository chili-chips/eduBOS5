#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 1: what the voice learns from. Each recording of an
# instrument (0.data/<folder>/*.flac, 24 kHz) cut in frames of 4 ms (96
# samples, as the synth's frame); for each frame where a note sounds:
#   the pitch (f0, by YIN: de Cheveigne and Kawahara, 2002),
#   the loudness (dB of the frame's RMS),
#   the levels of its first 32 harmonics, lab 17's partials (dB).
#
#   harmonics.py <folder> [-o file.npz]   default: <folder>.npz here
#
# NumPy and soundfile only.

import glob
import os
import sys

import numpy as np
import soundfile as sf

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "..", "0.data")
RATE = 24000
HOP = 96  # 4 ms
WIN = 1024  # 43 ms: 2.5 periods of the lowest note
PARTIALS = 32
F_LO, F_HI = 60.0, 2000.0  # the pitches looked for
YIN_LIMIT = 0.15  # a frame with less periodicity has no pitch
QUIET = -60.0  # dB under full scale: no note
# a folder's recordings the voice learns from, by a part of their name:
# accordion/ also holds the player's sample notes (Miles_Thompson)
ONLY = {"accordion": "__phonosupf__"}


def yin(frames):
    """f0 of each frame (0: none), by YIN's cumulative mean difference"""
    lo, hi = int(RATE / F_HI), int(RATE / F_LO)
    w = WIN // 2
    x = frames - frames.mean(1, keepdims=True)
    # d(tau) = sum (x[t] - x[t + tau])^2 over w samples, by FFT correlation
    n = 1 << (2 * WIN - 1).bit_length()
    fx = np.fft.rfft(x, n)
    corr = np.fft.irfft(fx * np.conj(np.fft.rfft(x[:, :w], n)), n)[:, :hi + 1]
    sq = np.cumsum(np.pad(x * x, ((0, 0), (1, 0))), 1)
    energy = sq[:, w:w + hi + 1] - sq[:, :hi + 1]  # sum of x[t + tau]^2
    d = (sq[:, w:w + 1] + energy - 2 * corr)
    d[:, 0] = 0
    cmn = d[:, 1:] * np.arange(1, hi + 1) / np.maximum(np.cumsum(d[:, 1:], 1), 1e-12)
    f0 = np.zeros(len(x))
    for i, c in enumerate(cmn):
        below = np.nonzero(c[lo - 1:] < YIN_LIMIT)[0]
        if not len(below):
            continue
        t = below[0] + lo - 1
        while t + 1 < len(c) and c[t + 1] < c[t]:  # down to the dip's bottom
            t += 1
        if 0 < t < len(c) - 1:  # between samples: a parabola through three
            a, b, e = c[t - 1], c[t], c[t + 1]
            t = t + 0.5 * (a - e) / (a - 2 * b + e) if a - 2 * b + e else t
        f0[i] = RATE / (t + 1)
    return f0


def levels(frames, f0):
    """dB of each harmonic k f0, k = 1 to 32, by one DFT bin at exactly that
    frequency (as lab 17's bench measures); 0 above half the rate"""
    win = np.hanning(WIN)
    t = np.arange(WIN) / RATE
    out = np.full((len(frames), PARTIALS), -120.0)
    for i in np.nonzero(f0)[0]:
        k = np.arange(1, PARTIALS + 1)
        f = k * f0[i]
        ok = f < RATE / 2
        e = np.exp(-2j * np.pi * np.outer(f[ok], t))
        a = np.abs(e @ (frames[i] * win)) * 2 / win.sum()
        out[i, ok] = 20 * np.log10(np.maximum(a, 1e-6))
    return out


def octave_fix(frames, f0):
    """YIN's octave error: two detuned reeds beat, so the dip at the true
    period is shallow, and YIN takes one at 2, 4 or 8 periods. If nearly all
    the power sits on every k-th harmonic, the pitch is k times higher"""
    amp = levels(frames, f0)
    p = np.where(amp > -119, 10 ** (amp / 10), 0.0)
    total = p.sum(1)
    for k in (8, 7, 6, 5, 4, 3, 2):  # the largest k that holds first
        share = p[:, k - 1::k].sum(1) / np.maximum(total, 1e-30)
        fix = (share > 0.9) & (f0 * k < F_HI) & (f0 > 0)
        f0 = np.where(fix, f0 * k, f0)
        if fix.any():
            amp = levels(frames, f0)
            p = np.where(amp > -119, 10 ** (amp / 10), 0.0)
            total = p.sum(1)
    return f0, amp


def analyse(path):
    x, rate = sf.read(path, dtype="float64")
    assert rate == RATE, f"{path}: {rate} Hz, not {RATE}"
    if x.ndim > 1:
        x = x.mean(1)
    n = (len(x) - WIN) // HOP
    frames = np.lib.stride_tricks.sliding_window_view(x, WIN)[::HOP][:n]
    loud = 10 * np.log10(np.maximum((frames ** 2).mean(1), 1e-12))
    f0 = yin(frames)
    f0[loud < QUIET] = 0
    f0, amp = octave_fix(frames, f0)
    return f0, loud, amp


def main():
    if len(sys.argv) < 2:
        sys.exit("harmonics.py <folder> [-o file.npz]")
    folder = sys.argv[1]
    out = sys.argv[sys.argv.index("-o") + 1] if "-o" in sys.argv else os.path.join(HERE, folder + ".npz")
    files, f0s, louds, amps, which = [], [], [], [], []
    for path in sorted(glob.glob(os.path.join(DATA, folder, "*.flac"))):
        if ONLY.get(folder, "") not in os.path.basename(path):
            continue
        f0, loud, amp = analyse(path)
        keep = f0 > 0
        files.append(os.path.basename(path))
        f0s.append(f0[keep])
        louds.append(loud[keep])
        amps.append(amp[keep])
        which.append(np.full(int(keep.sum()), len(files) - 1))
        midi = 69 + 12 * np.log2(f0[keep] / 440) if keep.any() else np.array([0.0])
        print(f"{files[-1][:48]:48} {keep.sum():6d} of {len(f0):6d} frames, "
              f"MIDI {midi.min():5.1f} to {midi.max():5.1f}", flush=True)
    np.savez_compressed(out, files=np.array(files), f0=np.concatenate(f0s),
                        loud=np.concatenate(louds), amp=np.concatenate(amps),
                        rec=np.concatenate(which))
    print(f"{out}: {sum(len(f) for f in f0s)} frames with a note, {len(files)} recordings")


if __name__ == "__main__":
    main()
