#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 1: composer.pt in integers, as the chip runs it. This is the
# reference for 4.sw/examples/composer.c: the same sums, shifts and draws.
#
#   quant.py eval                    bits a note, float and int8, on all songs
#   quant.py table [-o file] [--check]   the C tables, composer_table.h
#   quant.py tune <seed> [file.mid]  what the chip composes from that seed
#
# 1. The note vectors and the first layer are one table: for each place in
#    the window and each code, its row of HIDDEN numbers, int8. A note's
#    hidden sums are 2 x WINDOW rows added up: no multiply.
# 2. ReLU, then a rounded shift back to int8.
# 3. The output layer: int8 by int8 into int32, then one multiply and a
#    shift turn each sum into a logit in 1/16 bits (TFLite's requantize).
# 4. The odds of each code: 2 to the power of (logit - the largest) / 16,
#    from a 16-entry table and a shift. Then a draw, as the Markov chain.

import math
import os
import sys

import numpy as np
import torch

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, HERE)
import composer as c  # noqa: E402

markov = c.markov
P, L = c.P, c.L
STEPS = 16  # logit units a bit
OUT_SHIFT = 16
# 2^(-f/16) in Q15; rounded
EXP2 = [round(32768 * 2 ** (-f / STEPS)) for f in range(STEPS)]


def int8(a):
    """Symmetric int8, the largest magnitude to 127: (codes, scale)"""
    s = float(np.abs(a).max()) / 127
    return np.clip(np.round(a / s), -127, 127).astype(np.int64), s


def build(m, x):
    """The integer model from the float one; x: inputs, to size the shift"""
    w = m.first.weight.detach().numpy()  # hidden x (2 window e)
    e, win = m.pitch.weight.shape[1], m.window
    pv, lv = m.pitch.weight.detach().numpy(), m.length.weight.detach().numpy()
    rows = []
    for j in range(win):  # row j * (P + L) + code, as examples() numbers them
        rows += [w[:, j * e:(j + 1) * e] @ v for v in pv]
        rows += [w[:, (win + j) * e:(win + j + 1) * e] @ v for v in lv]
    t, st = int8(np.array(rows))
    b = np.round(m.first.bias.detach().numpy() / st).astype(np.int64)
    h = t[x].sum(1) + b
    # a ceiling, so the largest sum seen still fits in 127
    shift = max(0, math.ceil(math.log2(max(1, int(h.max())) / 127)))
    o, so = int8(m.out.weight.detach().numpy())
    unit = STEPS / math.log(2)  # logit units a nat
    mul = round(st * 2 ** shift * so * unit * 2 ** OUT_SHIFT)
    ob = np.round(m.out.bias.detach().numpy() * unit * 2 ** OUT_SHIFT).astype(np.int64)
    # composer.c works in int32: the largest output sum, scaled, must fit
    top = o.shape[1] * 127 * 127 * mul + int(np.abs(ob).max()) + (1 << OUT_SHIFT)
    assert top < 2 ** 31, f"an output sum over int32: {top}"
    assert mul < 2 ** 15, f"OUT_MUL over int16, as step 3's MAC keeps it: {mul}"
    return dict(t=t, b=b, shift=shift, o=o, mul=mul, ob=ob, window=win)


def logits(q, x):
    """Logits in 1/16 bits, int; x: rows of input codes"""
    h = q["t"][x].sum(-2) + q["b"]  # the rows of the window's codes added
    half = (1 << q["shift"]) >> 1  # rounded, not floored
    h = np.minimum((np.maximum(h, 0) + half) >> q["shift"], 127)
    z = h @ q["o"].T
    return (z * q["mul"] + q["ob"] + (1 << (OUT_SHIFT - 1))) >> OUT_SHIFT


def odds(lq):
    """The weight of each code: 2^((logit - top) / 16) in Q15. A length
    never has code 0 (the edge): its weight is 0. The shift floors, as the
    C: at most 1 of 32768, the top code's weight"""
    d = lq.max() - lq
    return [EXP2[k & 15] >> (k >> 4) if k >> 4 < 16 else 0 for k in d.tolist()]


def weights(lq):
    wp = odds(lq[:P])
    wl = odds(lq[P:])
    wl[c.EDGE] = 0
    return wp, wl


def evaluate(m, q, data):
    x, yp, yl = (t.numpy() for t in c.examples(data, q["window"]))
    with torch.no_grad():
        zp, zl = m(torch.tensor(x))
    keep = yl != c.IGNORE
    lp = torch.log_softmax(zp, 1).numpy()[np.arange(len(yp)), yp]
    ll = torch.log_softmax(zl, 1).numpy()[keep][np.arange(int(keep.sum())), yl[keep]]
    print(f"float  pitch {-lp.mean() / math.log(2):.3f}  length {-ll.mean() / math.log(2):.3f}")
    bp = bl = 0.0
    for k, lq in enumerate(logits(q, x)):
        wp, wl = weights(lq)
        bp -= math.log2(wp[yp[k]] / sum(wp)) if wp[yp[k]] else 99
        if keep[k]:
            bl -= math.log2(wl[yl[k]] / sum(wl)) if wl[yl[k]] else 99
    print(f"int    pitch {bp / len(yp):.3f}  length {bl / int(keep.sum()):.3f}   "
          f"({q['t'].size + q['o'].size} int8 weights, {q['b'].size + q['ob'].size} "
          f"int32 biases; hidden >> {q['shift']}, out x {q['mul']} >> {OUT_SHIFT})")


def draw(chip, w):
    r = chip.random() * sum(w) >> 32
    for code, k in enumerate(w):
        if r < k:
            return code
        r -= k
    raise AssertionError


def tune(q, seed):
    """[(MIDI note or 0, sixteenths)], as composer.c makes them"""
    chip = markov.Chip(seed)
    win = q["window"]
    hp, hl = [c.EDGE] * win, [c.EDGE] * win  # the last notes; [-1] the latest
    out = []
    while len(out) < markov.MAX_NOTES:
        x = np.array([j * (P + L) + hp[-1 - j] for j in range(win)] +
                     [j * (P + L) + P + hl[-1 - j] for j in range(win)])
        wp, wl = weights(logits(q, x))
        p = draw(chip, wp)
        if p == c.EDGE:
            break
        n = draw(chip, wl)
        hp, hl = hp[1:] + [p], hl[1:] + [n]
        out.append((0 if p == markov.REST else markov.BASE + p - 2 + markov.LOW, markov.LENS[n - 1]))
    return out


def numbers(vals, indent):
    """Comma-separated, wrapped under 94 columns"""
    lines, line = [], ""
    for v in vals:
        if line and len(indent) + len(line) + len(str(v)) + 2 > 94:
            lines.append(indent + line.rstrip())
            line = ""
        line += f"{v}, "
    lines.append(indent + line.rstrip(", "))
    return "\n".join(lines)


def table(q, songs, notes):
    win, hid = q["window"], q["t"].shape[1]
    t = q["t"].reshape(win, P + L, hid)
    s = f"""// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// Generated by 1.labs/22.soundmind/LAB_1---Int8C/quant.py from composer.pt
// ({songs} melodies, {notes} notes): do not edit. The composer network in int8.

#ifndef COMPOSER_TABLE_H
#define COMPOSER_TABLE_H

#define WINDOW    {win}u  // notes back
#define HIDDEN    {hid}u
#define PITCHES   {P}u
#define LENGTHS   {L}u
#define CODES     {P + L}u  // the pitch codes, then the length codes
#define PITCH_0   {markov.BASE + markov.LOW - 2}u  // pitch code 2 and up: the note less its code
#define HID_SHIFT {q["shift"]}u   // the hidden sums back to int8
#define OUT_MUL   {q["mul"]}  // a logit in 1/16 bits: (sum x OUT_MUL + bias) >> OUT_SHIFT
#define OUT_SHIFT {OUT_SHIFT}u

static const uint8_t lens[LENGTHS] = {{0, {', '.join(map(str, markov.LENS))}}};

// 2^(-f/16) in Q15: the odds of a code f/16 bits under the top one
static const uint16_t exp2_q15[16] = {{
{numbers(EXP2, "    ")}}};

// [place][code]: what that code at that place (0: the latest note) adds to
// the hidden sums; the note vectors and the first layer folded into one
static const int8_t first_rows[WINDOW][CODES][HIDDEN] = {{"""
    for j in range(win):
        s += "\n  {"
        for k in range(P + L):
            s += f"\n    {{\n{numbers(t[j, k].tolist(), '      ')}}},"
        s = s.rstrip(",") + "},"
    s = s.rstrip(",") + "};\n"
    s += f"""
// the hidden sums start here (the first layer's bias, in its units)
static const int32_t first_bias[HIDDEN] = {{
{numbers(q["b"].tolist(), "    ")}}};

// [code][hidden]: the output layer; word-aligned, as step 4 reads 4
// weights a load
static const int8_t out_rows[CODES][HIDDEN] __attribute__((aligned(4))) = {{"""
    for k in range(P + L):
        s += f"\n  {{\n{numbers(q['o'][k].tolist(), '    ')}}},"
    s = s.rstrip(",") + "};\n"
    s += f"""
// the output's bias, in its units before the shift
static const int32_t out_bias[CODES] = {{
{numbers(q["ob"].tolist(), "    ")}}};

#endif  // COMPOSER_TABLE_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
"""
    return s


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("eval", "table", "tune"):
        sys.exit("quant.py eval | table [-o file] [--check] | tune <seed> [file.mid]")
    ck = torch.load(os.path.join(HERE, "composer.pt"))
    m = c.EmbedComposer(ck["hidden"], ck["window"], e=ck["e"])
    m.load_state_dict(ck["state"])
    m.eval()
    data = c.songs()
    x = c.examples(data, ck["window"])[0].numpy()
    q = build(m, x)
    what, args = sys.argv[1], sys.argv[2:]
    if what == "eval":
        evaluate(m, q, data)
    elif what == "tune":
        notes = tune(q, int(args[0]))
        print(" ".join(f"{k}.{n}" for k, n in notes))
        if len(args) > 1:
            markov.write_mid(args[1], notes)
    else:
        out = os.path.join(markov.SW, "examples", "composer_table.h")
        if "-o" in args:
            out = args[args.index("-o") + 1]
        s = table(q, len(data), sum(len(p) for p, _ in data))
        if "--check" in args:
            with open(out, encoding="utf-8") as f:
                if f.read() != s:
                    sys.exit("composer_table.h is not up to date: quant.py table")
        else:
            with open(out, "w", encoding="utf-8", newline="\n") as f:
                f.write(s)
        print(f"composer: {q['t'].size + q['o'].size} int8 weights, "
              f"{4 * (q['b'].size + q['ob'].size)} bytes of bias")


if __name__ == "__main__":
    main()
