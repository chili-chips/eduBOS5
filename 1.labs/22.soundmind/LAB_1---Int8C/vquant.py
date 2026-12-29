#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 1: voice.pt in integers, as the chip runs it. This is the
# reference for 4.sw/examples/voice.c: the same sums, shifts and tables.
#
#   vquant.py eval                    dB off: float, int, against the frames
#   vquant.py table [-o file] [--check]   the C tables, voice_table.h
#   vquant.py frames                  the gains of the bench's frames
#
# The chip's input is small: a whole MIDI note and a loudness in whole dB.
# So every scale and shift is sized on all of it, not on a sample.
# 1. The first layer for each note is one row: the pitch's sines and
#    cosines, folded in. A frame adds the loudness column times its dB.
# 2. ReLU, then a rounded shift to int8.
# 3. The second layer: int8 times int8 into int32; one multiply and a shift
#    to int8 again (TFLite's requantize), ReLU.
# 4. The output layer the same way, to the logit in 1/8 steps; one table
#    gives lab 17's gain, 0 to 255: the sigmoid, the dB and 10^(dB/20)
#    folded into one lookup.

import math
import os
import sys

import numpy as np
import torch

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, HERE)
import voice as v  # noqa: E402

SHIFT = 16
STEP = 8  # logit steps a unit
U_MAX = 8 * STEP  # the logit, clamped to +-8: sigmoid within 1/3000 of 0 or 1
TOP = 64  # the gain of the strongest harmonic: 32 of them stay under 255 in sum
LOUD = range(-50, -9)  # dB, the chip's loudness: about the recordings' 1 % to 99 %
FRAMES = [(n, d) for n in range(40, 95, 9) for d in (-45, -30, -15)]  # the bench's


def int8(a):
    s = float(np.abs(a).max()) / 127
    return np.clip(np.round(a / s), -127, 127).astype(np.int64), s


def int8_rows(a):
    """A scale for each row, each output's own (per channel, as TFLite)"""
    s = np.abs(a).max(1) / 127
    return np.clip(np.round(a / s[:, None]), -127, 127).astype(np.int64), s


def requant(real_scale, out_scale):
    """The multiplier: a sum in real_scale units to out_scale, x mul >> SHIFT"""
    return round(real_scale / out_scale * 2 ** SHIFT)


def build(m, notes):
    """The integer model, sized on every note in notes and every dB in LOUD"""
    l1, l2 = m.layers
    w1, b1 = l1.weight.detach().numpy(), l1.bias.detach().numpy()
    mid = np.arange(notes[0], notes[1] + 1, dtype=np.float64)
    f = v.features(mid, np.zeros_like(mid) - 30)  # loudness -30: its column is 0
    pitch = f @ w1.T + b1  # note x hidden: everything but the loudness
    wl = w1[:, 1] / 12  # a dB of loudness (features: (loud + 30) / 12)
    # one scale for both, so the sum is plain: the row in 1/16 of wl's units
    s1 = max(np.abs(pitch).max() / 127, np.abs(wl).max() * 16 / 127)
    rows = np.clip(np.round(pitch / s1), -127, 127).astype(np.int64)
    col = np.clip(np.round(wl * 16 / s1), -127, 127).astype(np.int64)
    loud = np.array(LOUD)
    h = rows[:, None, :] * 16 + col[None, None, :] * (loud + 30)[None, :, None]
    sh1 = max(0, math.ceil(math.log2(max(1, int(h.max())) / 127)))  # a ceiling: fits 127
    a1_scale = s1 / 16 * 2 ** sh1
    a1 = np.minimum((np.maximum(h, 0) + ((1 << sh1) >> 1)) >> sh1, 127)

    w2, s2 = int8_rows(l2.weight.detach().numpy())
    real2 = np.maximum((a1 @ w2.T) * a1_scale * s2 + l2.bias.detach().numpy(), 0)
    a2_scale = real2.max() / 127
    mul2 = np.array([requant(a1_scale * s, a2_scale) for s in s2])
    b2 = np.round(l2.bias.detach().numpy() / a2_scale * 2 ** SHIFT).astype(np.int64)
    a2 = np.clip(((a1 @ w2.T) * mul2 + b2 + (1 << (SHIFT - 1))) >> SHIFT, 0, 127)

    w3, s3 = int8_rows(m.out.weight.detach().numpy())
    mul3 = np.array([requant(a2_scale * s, 1 / STEP) for s in s3])
    b3 = np.round(m.out.bias.detach().numpy() * STEP * 2 ** SHIFT).astype(np.int64)
    top = a2.shape[-1] * 127 * 127 * max(mul2.max(), mul3.max()) + max(np.abs(b2).max(), np.abs(b3).max())
    assert top < 2 ** 31, f"a sum over int32: {top}"
    assert max(mul2.max(), mul3.max()) < 2 ** 15, "a mul over int16, as step 3's MAC keeps it"
    gains = [round(TOP * 10 ** (v.FLOOR / (1 + math.exp(-u / STEP)) / 20))
             for u in range(-U_MAX, U_MAX + 1)]
    return dict(rows=rows, col=col, sh1=sh1, w2=w2, mul2=mul2, b2=b2, w3=w3, mul3=mul3,
                b3=b3, gains=gains, notes=notes)


def logit_steps(q, note, db):
    """The output logits, in 1/8 steps, clamped: what indexes the gain table"""
    h = q["rows"][note - q["notes"][0]] * 16 + q["col"] * (db + 30)
    a1 = np.minimum((np.maximum(h, 0) + ((1 << q["sh1"]) >> 1)) >> q["sh1"], 127)
    a2 = np.clip((a1 @ q["w2"].T * q["mul2"] + q["b2"] + (1 << (SHIFT - 1))) >> SHIFT, 0, 127)
    u = (a2 @ q["w3"].T * q["mul3"] + q["b3"] + (1 << (SHIFT - 1))) >> SHIFT
    return np.clip(u, -U_MAX, U_MAX)


def gains(q, note, db):
    return [q["gains"][u + U_MAX] for u in logit_steps(q, note, db).tolist()]


def evaluate(m, q, folder):
    x, rel, valid, midi, rec = v.load(v.frames_of(folder))
    with torch.no_grad():
        fl = m(torch.tensor(x)).numpy()
    n = np.clip(np.round(midi), *q["notes"]).astype(int)
    d = np.clip(np.round(v.load_loud(v.frames_of(folder))), LOUD[0], LOUD[-1]).astype(int)
    iq = np.array([v.FLOOR / (1 + np.exp(-logit_steps(q, a, b) / STEP)) for a, b in zip(n, d)])
    print(f"float, its own frames: {v.error(fl, rel, valid):.2f} dB off")
    print(f"int (whole notes, whole dB), its own frames: {v.error(iq, rel, valid):.2f} dB off")
    notes = np.arange(q["notes"][0], q["notes"][1] + 1)
    nn_, ll = (a.ravel() for a in np.meshgrid(notes, np.array(LOUD), indexing="ij"))
    with torch.no_grad():
        fd = m(torch.tensor(v.features(nn_.astype(float), ll.astype(float)).astype(np.float32))).numpy()
    idd = np.array([v.FLOOR / (1 + np.exp(-logit_steps(q, a, b) / STEP)) for a, b in zip(nn_, ll)])
    dd = np.abs(idd - fd)
    heard = (fd > v.HEARD) | (idd > v.HEARD)
    print(f"int8 alone, every note and dB it knows: {float(dd[heard].mean()):.2f} dB off the float, "
          f"{100 * float((dd[heard] > 6).mean()):.1f} % of the heard harmonics over 6 dB")


def numbers(vals, indent):
    lines, line = [], ""
    for x in vals:
        if line and len(indent) + len(line) + len(str(x)) + 2 > 94:
            lines.append(indent + line.rstrip())
            line = ""
        line += f"{x}, "
    lines.append(indent + line.rstrip(", "))
    return "\n".join(lines)


def matrix(rows, indent="  "):
    return ",".join(f"\n{indent}{{\n{numbers(r.tolist(), indent + '  ')}}}" for r in rows)


def table(q, folder):
    lo, hi = q["notes"]
    return f"""// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// Generated by 1.labs/22.soundmind/LAB_1---Int8C/vquant.py from voice.pt
// (0.data/{folder}): do not edit. The voice network in int8.

#ifndef VOICE_TABLE_H
#define VOICE_TABLE_H

#define V_NOTE_LO  {lo}u  // the notes it knows, MIDI
#define V_NOTE_HI  {hi}u
#define V_LOUD_LO  ({LOUD[0]})  // the loudness it knows, dB
#define V_LOUD_HI  ({LOUD[-1]})
#define V_HIDDEN   {q["w2"].shape[1]}u
#define V_HIDDEN2  {q["w2"].shape[0]}u
#define V_PARTIALS {q["w3"].shape[0]}u
#define V_SH1      {q["sh1"]}u   // the first layer's sums back to int8
#define V_SHIFT    {SHIFT}u
#define V_U_MAX    {U_MAX}   // the steps clamped to +-V_U_MAX

// [note - V_NOTE_LO][hidden]: the first layer for that note, its pitch's
// sines and cosines folded in, in 1/16 of the loudness column's units
static const int8_t v_rows[{hi - lo + 1}][V_HIDDEN] = {{{matrix(q["rows"])}}};

// a dB of loudness above -30, in the rows' units x 16
static const int8_t v_loud[V_HIDDEN] = {{
{numbers(q["col"].tolist(), "    ")}}};

// the second layer; a scale for each of its outputs (per channel, as
// TFLite): sum x v_mul2 + v_b2, >> V_SHIFT, is the next int8. The rows
// word-aligned, as step 4 reads 4 weights a load
static const int8_t  v_w2[V_HIDDEN2][V_HIDDEN] __attribute__((aligned(4))) = {{{matrix(q["w2"])}}};
static const int32_t v_mul2[V_HIDDEN2] = {{
{numbers(q["mul2"].tolist(), "    ")}}};
static const int32_t v_b2[V_HIDDEN2] = {{
{numbers(q["b2"].tolist(), "    ")}}};

// the output layer the same way, to 1/8 steps of the logit
static const int8_t  v_w3[V_PARTIALS][V_HIDDEN2] __attribute__((aligned(4))) = {{{matrix(q["w3"])}}};
static const int32_t v_mul3[V_PARTIALS] = {{
{numbers(q["mul3"].tolist(), "    ")}}};
static const int32_t v_b3[V_PARTIALS] = {{
{numbers(q["b3"].tolist(), "    ")}}};

// [step + V_U_MAX]: lab 17's gain of a harmonic, 0 to {TOP}: {TOP} x 10^(dB / 20),
// dB = {v.FLOOR:g} x sigmoid(step / 8)
static const uint8_t v_gain[{2 * U_MAX + 1}] = {{
{numbers(q["gains"], "    ")}}};

#endif  // VOICE_TABLE_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
"""


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("eval", "table", "frames"):
        sys.exit("vquant.py eval | table [-o file] [--check] | frames")
    ck = torch.load(os.path.join(HERE, "voice.pt"))
    m = v.Voice(ck["hidden"])
    m.load_state_dict(ck["state"])
    m.eval()
    q = build(m, ck["notes"])
    what, args = sys.argv[1], sys.argv[2:]
    if what == "eval":
        evaluate(m, q, ck["folder"])
    elif what == "frames":
        for n, d in FRAMES:
            print(f"voice: {n} {d}: " + " ".join(map(str, gains(q, n, d))))
    else:
        out = os.path.join(HERE, "..", "..", "..", "4.sw", "examples", "voice_table.h")
        if "-o" in args:
            out = args[args.index("-o") + 1]
        s = table(q, ck["folder"])
        if "--check" in args:
            with open(out, encoding="utf-8") as f:
                if f.read() != s:
                    sys.exit("voice_table.h is not up to date: vquant.py table")
        else:
            with open(out, "w", encoding="utf-8", newline="\n") as f:
                f.write(s)
        w = q["rows"].size + q["col"].size + q["w2"].size + q["w3"].size
        print(f"voice: {w} int8 weights, {len(q['gains'])}-byte gain table")


if __name__ == "__main__":
    main()
