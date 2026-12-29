#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, bonus 2: a spectrogram on the MAC. Each note's samples, int8,
# cut in frames of 64 (2.7 ms), a frame every 32; each frame windowed
# (Hann), then its spectrum, 32 bins of 375 Hz. A note's feature: each
# bin's level, averaged over its frames. Two ways to the spectrum, each
# with its integer twin here, bit for bit:
#   the MAC   a DFT as one dense layer: 64 rows (cos and sin of each bin),
#             the window folded into the weights; X as step 6's ring
#   the CPU   a radix-2 FFT in C: the ring read in bit-reversed order, the
#             window on the way in, 6 stages of butterflies
# Then the level: re^2 + im^2, its log2 in 1/8 steps (no logarithm: the
# leading one and the 3 bits after it).
#
#   spectrogram.py eval [--rect]  bonus 1's models on these features, raw
#                                 samples and the harmonic envelope
#   spectrogram.py leak           a tone between two bins: Hann and no window
#   spectrogram.py table [--check] the C tables: 4.sw/examples/spectrum_table.h
#   spectrogram.py expect         what the firmware prints for its notes
#
# The notes are bonus 1's (BONUS_1---Correlator/notes.npz), the same split.

import math
import os
import sys

import numpy as np
import torch

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.join(HERE, "..", "..", "..")
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(HERE, "..", "BONUS_1---Correlator"))
import correlator as c  # noqa: E402

TABLE = os.path.join(REPO, "4.sw", "examples", "spectrum_table.h")
FFT = 64  # samples a frame
LOG2 = 6
HOP = 32
BINS = FFT // 2
LEN = 768  # a note's samples here: 32 ms, 23 frames
FRAMES = (LEN - FFT) // HOP + 1
SH = 5  # the DFT's sums to int16: re and im each within +-32767
CHIP = 1  # notes a instrument on the chip: their samples must fit IMEM
Q14 = 1 << 14  # the FFT's twiddles


def hann(rect=False):
    """The window, int8 0..127: a periodic Hann (it repeats every 64)"""
    n = np.arange(FFT)
    w = np.ones(FFT) if rect else 0.5 - 0.5 * np.cos(2 * np.pi * n / FFT)
    return np.round(127 * w).astype(np.int64)


def dft_weights(rect=False):
    """64 rows of 64: cos of bins 0 to 31, then -sin; the window folded in,
    rounded to int8"""
    n = np.arange(FFT)
    w = np.ones(FFT) if rect else 0.5 - 0.5 * np.cos(2 * np.pi * n / FFT)
    k = np.arange(BINS)[:, None]
    rows = np.concatenate([np.cos(2 * np.pi * k * n / FFT), -np.sin(2 * np.pi * k * n / FFT)])
    return np.clip(np.round(127 * w * rows), -127, 127).astype(np.int64)


def samples(audio):
    """A note's middle LEN samples, int8: the loudest at 127, rounded"""
    mid = (audio.shape[-1] - LEN) // 2
    a = audio[..., mid:mid + LEN].astype(np.float64)
    peak = np.maximum(np.abs(a).max(-1, keepdims=True), 1e-9)
    return np.round(a * 127 / peak).astype(np.int64)


def frames(s):
    idx = np.arange(FRAMES)[:, None] * HOP + np.arange(FFT)[None, :]
    return s[..., idx]  # notes x frames x 64


def level(re, im):
    """log2(re^2 + im^2) in 1/8 steps: 8 x the leading one's place, plus the
    3 bits after it (floored: a step of a straight line between octaves)"""
    p = (re * re + im * im).astype(np.int64)
    assert p.max() < 2 ** 31
    lead = sum((p >> b) > 0 for b in range(1, 32)).astype(np.int64)  # the leading one's place
    frac = np.where(p > 0, ((p << 3) >> lead) & 7, 0)
    return np.where(p > 0, 8 * lead + frac, 0)


def ilog(p):
    """level() for one int, the C's way: the leading one by a loop"""
    if p == 0:
        return 0
    e = p.bit_length() - 1
    return 8 * e + (((p << 3) >> e) & 7)


def mac_out(dot):
    """The MAC's output stage: (dot + half) >> SH, clamped to int16"""
    return np.clip((dot + (1 << (SH - 1))) >> SH, -32767, 32767)


def features_dft(s, rect=False):
    """The MAC's way: each frame times the 64 rows, then the level; a bin's
    feature: its levels averaged over the frames, halved, to 0..123"""
    y = mac_out(frames(s) @ dft_weights(rect).T)
    lv = level(y[..., :BINS], y[..., BINS:])
    return (lv.sum(-2) + FRAMES // 2) // FRAMES // 2  # rounded mean, then halved (floor)


def bitrev(i, bits=LOG2):
    return int(f"{i:0{bits}b}"[::-1], 2)


def twiddles():
    k = np.arange(FFT // 2)
    return (np.round(Q14 * np.cos(2 * np.pi * k / FFT)).astype(np.int64),
            np.round(-Q14 * np.sin(2 * np.pi * k / FFT)).astype(np.int64))


def fft_frame(x):
    """The C's radix-2 FFT of one frame, in integers: the window on the way
    in, in bit-reversed order; each twiddle product rounded half up"""
    w = hann()
    re = [int(x[bitrev(i)]) * int(w[bitrev(i)]) for i in range(FFT)]
    im = [0] * FFT
    tc, ts = twiddles()
    half = 1
    while half < FFT:
        step = FFT // (2 * half)
        for start in range(0, FFT, 2 * half):
            for j in range(half):
                a, b = start + j, start + j + half
                cr, ci = int(tc[j * step]), int(ts[j * step])
                tr = (re[b] * cr - im[b] * ci + Q14 // 2) >> 14
                ti = (re[b] * ci + im[b] * cr + Q14 // 2) >> 14
                re[a], re[b] = re[a] + tr, re[a] - tr
                im[a], im[b] = im[a] + ti, im[a] - ti
        half *= 2
    r = [max(-32767, min(32767, (v + (1 << (SH - 1))) >> SH)) for v in re[:BINS]]
    i = [max(-32767, min(32767, (v + (1 << (SH - 1))) >> SH)) for v in im[:BINS]]
    return r, i


def features_fft(s):
    f = frames(s)
    out = []
    for note in f:
        acc = np.zeros(BINS, dtype=np.int64)
        for fr in note:
            r, i = fft_frame(fr)
            acc += [ilog(a * a + b * b) for a, b in zip(r, i)]
        out.append((acc + FRAMES // 2) // FRAMES // 2)
    return np.array(out)


#--------------------------------------
# The models on each feature
#--------------------------------------
def score(name, x, label, test):
    t = c.templates(x[~test], label[~test])
    a_t = c.accuracy(c.correlate(t, x[test])[1], label[test])[1]
    m = c.fit(x[~test], label[~test])
    a_n = c.accuracy(c.run_int8(c.quantize(m, x[~test]), x[test])[1], label[test])[1]
    print(f"  {name:40} {100 * a_t:5.1f} %   {100 * a_n:5.1f} %")
    return m


def evaluate():
    q, label, test, _, audio = c.notes(with_audio=True)
    s = samples(audio)
    print(f"{len(s)} notes, {FRAMES} frames of {FFT} each; balanced accuracy on the test notes")
    print(f"  {'features':40} correlator  network")
    mid = s[:, LEN // 2 - FFT // 2:LEN // 2 + FFT // 2]
    score("raw samples: 64 of the note's middle", mid, label, test)
    score("spectrogram, no window", features_dft(s, rect=True), label, test)
    score("spectrogram, Hann", features_dft(s), label, test)
    score("harmonic envelope (bonus 1, YIN on the PC)", q, label, test)


def leak():
    """A tone at bin 8.5: each window's spectrum in dB under its peak"""
    n = np.arange(FFT)
    x = np.round(127 * np.cos(2 * np.pi * 8.5 * n / FFT)).astype(np.int64)
    out = {}
    for name, rect in (("none", True), ("Hann", False)):
        y = mac_out(x @ dft_weights(rect).T)
        p = (y[:BINS] ** 2 + y[BINS:] ** 2).astype(np.float64)
        db = 10 * np.log10(np.maximum(p, 1e-3) / p.max())
        out[name] = db
        print(f"{name:5} " + " ".join(f"{v:5.0f}" for v in db))
    return out


#--------------------------------------
# The C tables, and what the firmware prints
#--------------------------------------
def chip_notes(label, test):
    return np.array([np.nonzero(test & (label == k))[0][0] for k in range(len(c.INSTR))
                     for _ in range(CHIP)])


def chip_models():
    q, label, test, _, audio = c.notes(with_audio=True)
    s = samples(audio)
    x = features_dft(s)
    t = c.templates(x[~test], label[~test])
    m = c.fit(x[~test], label[~test])
    return s, x, label, test, t, c.quantize(m, x[~test])


def table():
    s, x, label, test, t, n = chip_models()
    chip = chip_notes(label, test)
    tc, ts = twiddles()
    rev = [bitrev(i) for i in range(FFT)]
    num, mat = c.numbers, c.matrix
    return f"""// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// Generated by 1.labs/22.soundmind/BONUS_2---Spectrogram/spectrogram.py from
// 0.data: do not edit. A spectrogram, then which instrument plays.

#ifndef SPECTRUM_TABLE_H
#define SPECTRUM_TABLE_H

#define S_FFT    {FFT}u  // samples a frame
#define S_LOG2   {LOG2}u
#define S_HOP    {HOP}u
#define S_BINS   {BINS}u
#define S_LEN    {LEN}u  // samples a note
#define S_FRAMES {FRAMES}u
#define S_SH     {SH}u  // re and im: (sum + half) >> S_SH, to int16
#define S_KINDS  {len(c.INSTR)}u
#define S_HIDDEN {c.HIDDEN}u
#define S_NOTES  {len(chip)}u
#define S_SH1    {n["sh1"]}u
#define S_SH2    {n["sh2"]}u

// the DFT as a layer: cos of bins 0 to 31, then -sin, times the Hann window
static const int8_t s_dft[2u * S_BINS][S_FFT] __attribute__((aligned(4))) = {{
{mat(dft_weights())}}};

// the FFT: the Hann window, int8; the twiddles in Q14; the bit reversal
static const int8_t  s_hann[S_FFT] = {{
{num(hann().tolist())}}};
static const int16_t s_cos[S_FFT / 2u] = {{
{num(tc.tolist())}}};
static const int16_t s_sin[S_FFT / 2u] = {{
{num(ts.tolist())}}};
static const uint8_t s_rev[S_FFT] = {{
{num(rev)}}};

// bonus 1's two models, trained on these features
static const int8_t  s_tmpl[S_KINDS][S_BINS] __attribute__((aligned(4))) = {{
{mat(t)}}};
static const int8_t  s_w1[S_HIDDEN][S_BINS] __attribute__((aligned(4))) = {{
{mat(n["w1"])}}};
static const int32_t s_mul1[S_HIDDEN] = {{
{num(n["mul1"].tolist())}}};
static const int32_t s_b1[S_HIDDEN] = {{
{num(n["b1"].tolist())}}};
static const int8_t  s_w2[S_KINDS][S_HIDDEN] __attribute__((aligned(4))) = {{
{mat(n["w2"])}}};
static const int32_t s_mul2[S_KINDS] = {{
{num(n["mul2"].tolist())}}};
static const int32_t s_b2[S_KINDS] = {{
{num(n["b2"].tolist())}}};

// a test note of each instrument, int8, and who plays it
static const int8_t  s_note[S_NOTES][S_LEN] = {{
{mat(s[chip])}}};
static const uint8_t s_truth[S_NOTES] = {{
{num(label[chip].tolist())}}};

#endif  // SPECTRUM_TABLE_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
"""


def expect():
    s, x, label, test, t, n = chip_models()
    chip = chip_notes(label, test)
    ff = features_fft(s[chip])
    pc = c.correlate(t, x[chip])[1]
    pn = c.run_int8(n, x[chip])[1]
    for i, k in enumerate(chip):
        print(f"mac: {' '.join(str(v) for v in x[k])}")
        print(f"fft: {' '.join(str(v) for v in ff[i])}")
    print(f"picks: {''.join(str(v) for v in pc)} {''.join(str(v) for v in pn)}")


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    torch.set_num_threads(4)
    if cmd == "eval":
        evaluate()
    elif cmd == "leak":
        leak()
    elif cmd == "table":
        text = table()
        if "--check" in sys.argv:
            with open(TABLE, encoding="utf-8") as f:
                if f.read() != text:
                    sys.exit(f"{TABLE}: out of date (spectrogram.py table)")
            print(f"{TABLE}: up to date")
        else:
            with open(TABLE, "w", encoding="utf-8", newline="\n") as f:
                f.write(text)
            print(TABLE)
    elif cmd == "expect":
        expect()
    else:
        sys.exit("spectrogram.py eval | leak | table [--check] | expect")


if __name__ == "__main__":
    main()
