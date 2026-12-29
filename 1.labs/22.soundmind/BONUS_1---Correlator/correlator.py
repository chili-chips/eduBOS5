#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, bonus 1: which instrument plays this note? Two answers, side by
# side, on the same notes:
#   a correlator: one template a instrument, its harmonic envelope; the
#                 note goes to the template it matches best
#   a network:    32 inputs, 16 ReLU units, 5 outputs, trained, in int8
#
# A note is 100 ms of a recording at one pitch: the levels of its first 32
# harmonics (step 1's harmonics.py), in dB under the strongest, averaged.
# Recordings, not notes, are split: every third goes to the test, so no
# test note comes from a recording the models saw.
#
#   correlator.py eval            accuracy on the test notes, bytes, examples
#   correlator.py curve           accuracy against examples a instrument
#   correlator.py train           the network on all training notes: classify.pt
#   correlator.py table [--check] the C tables: 4.sw/examples/instrument_table.h
#   correlator.py expect          what the firmware prints for its test notes
#
# The notes are kept in notes.npz here, with their samples for bonus 2
# (not in git: made again from 0.data if missing).

import os
import sys

import numpy as np
import soundfile as sf
import torch
from torch import nn

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.join(HERE, "..", "..", "..")
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(HERE, "..", "LAB_1---Int8C"))
import harmonics as hm  # noqa: E402

TABLE = os.path.join(REPO, "4.sw", "examples", "instrument_table.h")
NOTES = os.path.join(HERE, "notes.npz")
INSTR = ["accordion", "clarinet", "saz", "violin", "voice"]  # the ud: 5 recordings, too few
NOTE = 25  # frames a note: 100 ms
PER_REC = 6  # notes a recording at most: no long solo outweighs the rest
SAMPLES = NOTE * hm.HOP  # a note's samples, kept for bonus 2
FLOOR = -48.0  # dB under the strongest harmonic: the feature's 0
HIDDEN = 16
SEED = 1
SH_MAX = 24  # the MAC's shift is 5 bits; mul is int16
CHIP = 32  # test notes a instrument on the chip: they must fit IMEM


def note_cuts(path):
    """A recording's notes: runs of NOTE frames at one pitch, PER_REC at most"""
    x, rate = sf.read(path, dtype="float64")
    assert rate == hm.RATE, f"{path}: {rate} Hz"
    if x.ndim > 1:
        x = x.mean(1)
    n = (len(x) - hm.WIN) // hm.HOP
    frames = np.lib.stride_tricks.sliding_window_view(x, hm.WIN)[::hm.HOP][:n]
    loud = 10 * np.log10(np.maximum((frames ** 2).mean(1), 1e-12))
    f0 = np.concatenate([hm.yin(frames[i:i + 2048]) for i in range(0, n, 2048)] or [[]])
    f0[loud < hm.QUIET] = 0
    midi = np.where(f0 > 0, np.round(69 + 12 * np.log2(np.maximum(f0, 1) / 440)), -1)
    cuts, start = [], 0
    for i in range(1, n + 1):
        if i == n or midi[i] != midi[start]:
            if midi[start] >= 0:
                cuts += [np.arange(c, c + NOTE) for c in range(start, i - NOTE + 1, NOTE)]
            start = i
    if not cuts:
        return []
    pick = sorted(set(np.linspace(0, len(cuts) - 1, min(PER_REC, len(cuts))).round().astype(int)))
    out = []
    for c in pick:
        f, amp = hm.octave_fix(frames[cuts[c]], f0[cuts[c]])
        amp = amp.mean(0)  # dB, averaged over the note
        rel = np.clip(amp - amp.max(), FLOOR, 0)
        mid = (cuts[c][0] + NOTE // 2) * hm.HOP + hm.WIN // 2
        out.append((np.round((rel - FLOOR) * 127 / -FLOOR).astype(np.int64),  # rounded
                    x[mid - SAMPLES // 2:mid + SAMPLES // 2].astype(np.float32)))
    return out


def notes(with_audio=False):
    """q (notes x 32, int 0..127), the instrument, the test flag, the
    recording; with_audio: also each note's samples, float"""
    if not os.path.exists(NOTES):
        qs, label, test, recs, audio = [], [], [], [], []
        for k, folder in enumerate(INSTR):
            files = sorted(f for f in os.listdir(os.path.join(hm.DATA, folder)) if f.endswith(".flac"))
            for r, f in enumerate(files):
                for q, a in note_cuts(os.path.join(hm.DATA, folder, f)):
                    qs.append(q)
                    audio.append(a)
                    label.append(k)
                    test.append(r % 3 == 2)
                    recs.append(k * 1000 + r)
            print(f"{folder}: {label.count(k)} notes", flush=True)
        np.savez_compressed(NOTES, q=np.array(qs), label=np.array(label), test=np.array(test),
                            rec=np.array(recs), audio=np.array(audio))
    d = np.load(NOTES)
    out = (d["q"], d["label"], d["test"], d["rec"])
    return out + (d["audio"],) if with_audio else out


#--------------------------------------
# The correlator
#--------------------------------------
def templates(q, label):
    """int8 templates from the notes given: each instrument's mean, minus its
    own mean (so the input's mean drops out of the dot product), unit norm
    (so no template wins by size), then one scale for all, to int8. The
    rounding is fixed up so each row sums to exactly 0"""
    t = np.array([q[label == k].mean(0) for k in range(len(INSTR))], dtype=np.float64)
    t -= t.mean(1, keepdims=True)
    t /= np.linalg.norm(t, axis=1, keepdims=True)
    t *= 127 / np.abs(t).max()
    ti = np.round(t).astype(np.int64)
    for k in range(len(INSTR)):  # the cells rounded furthest move by 1
        err = ti[k].sum()
        frac = (t[k] - ti[k]) * -np.sign(err)
        for i in np.argsort(-frac)[:abs(err)]:
            ti[k, i] -= np.sign(err)
    assert (ti.sum(1) == 0).all() and np.abs(ti).max() <= 127
    return ti


def correlate(t, q):
    """The scores, q . t, and the winner: the first of equal scores"""
    s = q @ t.T
    return s, s.argmax(1)


#--------------------------------------
# The network
#--------------------------------------
class Classify(nn.Module):
    def __init__(self, hidden=HIDDEN, inputs=32):
        super().__init__()
        self.l1 = nn.Linear(inputs, hidden)
        self.out = nn.Linear(hidden, len(INSTR))

    def forward(self, x):
        return self.out(torch.relu(self.l1(x)))


def fit(q, label, epochs=400, seed=SEED):
    torch.manual_seed(seed)
    m = Classify(inputs=q.shape[1])
    x = torch.tensor(q / 127, dtype=torch.float32)
    y = torch.tensor(label)
    n = np.bincount(label, minlength=len(INSTR)).astype(np.float64)
    w = torch.tensor(n.sum() / np.maximum(n, 1) / len(INSTR), dtype=torch.float32)  # each instrument counts the same
    opt = torch.optim.Adam(m.parameters(), lr=0.01, weight_decay=1e-4)
    for _ in range(epochs):
        opt.zero_grad()
        loss = nn.functional.cross_entropy(m(x), y, weight=w)
        loss.backward()
        opt.step()
    return m


def shift_for(scale, worst):
    """The largest shift that keeps mul in int16 and every sum in int32"""
    for sh in range(SH_MAX, -1, -1):
        mul = np.round(scale * 2 ** sh)
        if np.abs(mul).max() <= 32767 and (np.abs(mul) * worst).max() < 2 ** 30:
            return sh
    raise ValueError("no shift fits")


def quantize(m, q_cal):
    """The int8 network, as the MAC runs it: y = (dot x mul + bias) >> sh,
    rounded half up, clamped. The input is q itself, in 1/127 units"""
    w1 = m.l1.weight.detach().numpy().astype(np.float64)
    b1 = m.l1.bias.detach().numpy().astype(np.float64)
    w2 = m.out.weight.detach().numpy().astype(np.float64)
    b2 = m.out.bias.detach().numpy().astype(np.float64)
    s1 = np.abs(w1).max(1) / 127  # a scale a row, per channel
    w1q = np.round(w1 / s1[:, None]).astype(np.int64)
    a1 = np.maximum(q_cal / 127 @ w1.T + b1, 0).max() / 127  # the hidden layer's scale
    sc1 = s1 / 127 / a1
    sh1 = shift_for(sc1, np.abs(w1q).sum(1) * 127)
    mul1 = np.round(sc1 * 2 ** sh1).astype(np.int64)
    bias1 = np.round(b1 / a1 * 2 ** sh1).astype(np.int64)
    s2 = np.abs(w2).max(1) / 127
    w2q = np.round(w2 / s2[:, None]).astype(np.int64)
    sc2 = s2 * a1 * 16  # the logits in 1/16 units
    sh2 = shift_for(sc2, np.abs(w2q).sum(1) * 127)
    mul2 = np.round(sc2 * 2 ** sh2).astype(np.int64)
    bias2 = np.round(b2 * 16 * 2 ** sh2).astype(np.int64)
    for w, mul, b in ((w1q, mul1, bias1), (w2q, mul2, bias2)):  # the C's int32 holds every sum
        assert (np.abs(w).sum(1) * 127 * np.abs(mul) + np.abs(b)).max() < 2 ** 31
    return dict(w1=w1q, mul1=mul1, b1=bias1, sh1=sh1, w2=w2q, mul2=mul2, b2=bias2, sh2=sh2)


def mac_out(dot, mul, bias, sh, lo, hi):
    half = (1 << (sh - 1)) if sh else 0  # rounded half up, as the MAC
    return np.clip((dot * mul + bias + half) >> sh, lo, hi)


def run_int8(n, q):
    h = mac_out(q @ n["w1"].T, n["mul1"], n["b1"], n["sh1"], 0, 127)
    y = mac_out(h @ n["w2"].T, n["mul2"], n["b2"], n["sh2"], -2 ** 31, 2 ** 31 - 1)
    return y, y.argmax(1)


def load_net():
    ck = torch.load(os.path.join(HERE, "classify.pt"))
    m = Classify(ck["hidden"])
    m.load_state_dict(ck["state"])
    return m


#--------------------------------------
# Scores
#--------------------------------------
def accuracy(pred, label):
    """The share right, and the mean of each instrument's share (balanced)"""
    per = [float((pred[label == k] == k).mean()) for k in range(len(INSTR))]
    return float((pred == label).mean()), float(np.mean(per)), per


def one_example(q, label, rng):
    pick = np.array([rng.choice(np.nonzero(label == k)[0]) for k in range(len(INSTR))])
    return templates(q[pick], label[pick])


def subset(label, k, rng):
    return np.concatenate([rng.choice(np.nonzero(label == c)[0], min(k, int((label == c).sum())),
                                      replace=False) for c in range(len(INSTR))])


def eval_all():
    q, label, test, recs = notes()
    tr, te = ~test, test
    print(f"notes: {tr.sum()} to learn from, {te.sum()} to test, from "
          f"{len(set(recs[tr]))} and {len(set(recs[te]))} recordings")
    for k, name in enumerate(INSTR):
        print(f"  {name:9} {int((tr & (label == k)).sum()):4d} {int((te & (label == k)).sum()):4d}")
    rng = np.random.default_rng(SEED)
    acc1 = [accuracy(correlate(one_example(q[tr], label[tr], rng), q[te])[1], label[te])[1]
            for _ in range(50)]
    t = templates(q[tr], label[tr])
    a_t = accuracy(correlate(t, q[te])[1], label[te])
    m = load_net()
    with torch.no_grad():
        pf = m(torch.tensor(q[te] / 127, dtype=torch.float32)).argmax(1).numpy()
    a_f = accuracy(pf, label[te])
    a_i = accuracy(run_int8(quantize(m, q[tr]), q[te])[1], label[te])
    print("balanced accuracy on the test notes (each instrument counts the same):")
    print(f"  correlator, 1 example each:  {100 * np.mean(acc1):.1f} % "
          f"({100 * min(acc1):.0f} to {100 * max(acc1):.0f} over 50 picks)")
    print(f"  correlator, mean templates:  {100 * a_t[1]:.1f} %  "
          + " ".join(f"{n} {100 * p:.0f}" for n, p in zip(INSTR, a_t[2])))
    print(f"  network, float:              {100 * a_f[1]:.1f} %")
    print(f"  network, int8:               {100 * a_i[1]:.1f} %  "
          + " ".join(f"{n} {100 * p:.0f}" for n, p in zip(INSTR, a_i[2])))
    n = quantize(m, q[tr])
    print(f"bytes: templates {t.size}; network {n['w1'].size + n['w2'].size} int8 weights, "
          f"{len(n['b1']) + len(n['b2'])} biases and muls")


def curve():
    """Balanced accuracy against training notes a instrument: 10 draws each"""
    q, label, test, _ = notes()
    qt, lt = q[~test], label[~test]
    rng = np.random.default_rng(SEED)
    print("examples  correlator  network")
    for k in (1, 2, 4, 8, 16, 32, 10 ** 6):
        ac, an = [], []
        for d in range(10):
            s = subset(lt, k, rng)
            ac.append(accuracy(correlate(templates(qt[s], lt[s]), q[test])[1], label[test])[1])
            m = fit(qt[s], lt[s], seed=SEED + d)
            an.append(accuracy(run_int8(quantize(m, qt[s]), q[test])[1], label[test])[1])
            if k > len(lt):
                break
        name = "all" if k > len(lt) else str(k)
        print(f"{name:>8}  {100 * np.mean(ac):9.1f}  {100 * np.mean(an):7.1f}")


def train():
    q, label, test, _ = notes()
    m = fit(q[~test], label[~test])
    torch.save({"hidden": HIDDEN, "state": m.state_dict()}, os.path.join(HERE, "classify.pt"))
    print("classify.pt")


#--------------------------------------
# The C tables, and what the firmware prints
#--------------------------------------
def chip_notes(label, test):
    """CHIP test notes a instrument, spread over its test recordings"""
    out = []
    for k in range(len(INSTR)):
        idx = np.nonzero(test & (label == k))[0]
        out += idx[np.linspace(0, len(idx) - 1, CHIP).round().astype(int)].tolist()
    return np.array(out)


def numbers(vals, indent="    ", per=16):
    return ",\n".join(indent + ", ".join(str(v) for v in vals[i:i + per])
                      for i in range(0, len(vals), per))


def matrix(rows):
    return ",\n".join("  {\n" + numbers(r.tolist()) + "}" for r in rows)


def table():
    q, label, test, _ = notes()
    chip = chip_notes(label, test)
    t = templates(q[~test], label[~test])
    n = quantize(load_net(), q[~test])
    return f"""// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// Generated by 1.labs/22.soundmind/BONUS_1---Correlator/correlator.py from
// classify.pt and 0.data: do not edit. Which instrument plays a note.

#ifndef INSTRUMENT_TABLE_H
#define INSTRUMENT_TABLE_H

#define I_KINDS  {len(INSTR)}u  // instruments
#define I_HARM   32u  // a note's features: its harmonics, 0 = {FLOOR:g} dB, 127 = the strongest
#define I_HIDDEN {HIDDEN}u
#define I_NOTES  {len(chip)}u  // the test notes on the chip, {CHIP} a instrument
#define I_SH1    {n["sh1"]}u
#define I_SH2    {n["sh2"]}u

// the correlator: one template a instrument, its mean harmonic envelope;
// each row sums to 0 and has the same length, so q . t ranks as the
// normalised cross-correlation
static const int8_t i_tmpl[I_KINDS][I_HARM] __attribute__((aligned(4))) = {{
{matrix(t)}}};

// the network: (sum x mul + bias) >> shift, rounded; ReLU to int8, then
// the logits in 1/16 units
static const int8_t  i_w1[I_HIDDEN][I_HARM] __attribute__((aligned(4))) = {{
{matrix(n["w1"])}}};
static const int32_t i_mul1[I_HIDDEN] = {{
{numbers(n["mul1"].tolist())}}};
static const int32_t i_b1[I_HIDDEN] = {{
{numbers(n["b1"].tolist())}}};
static const int8_t  i_w2[I_KINDS][I_HIDDEN] __attribute__((aligned(4))) = {{
{matrix(n["w2"])}}};
static const int32_t i_mul2[I_KINDS] = {{
{numbers(n["mul2"].tolist())}}};
static const int32_t i_b2[I_KINDS] = {{
{numbers(n["b2"].tolist())}}};

// the test notes, from recordings neither model saw, and who plays each
static const int8_t i_note[I_NOTES][I_HARM] __attribute__((aligned(4))) = {{
{matrix(q[chip])}}};
static const uint8_t i_truth[I_NOTES] = {{
{numbers(label[chip].tolist(), per=32)}}};

#endif  // INSTRUMENT_TABLE_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
"""


def expect():
    """The firmware's lines: each test note's pick, 32 to a line"""
    q, label, test, _ = notes()
    chip = chip_notes(label, test)
    t = templates(q[~test], label[~test])
    pc = correlate(t, q[chip])[1]
    pn = run_int8(quantize(load_net(), q[~test]), q[chip])[1]
    for tag, p in (("corr", pc), ("net", pn)):
        for i in range(0, len(p), 32):
            print(f"{tag}: " + "".join(str(v) for v in p[i:i + 32]))


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "eval":
        eval_all()
    elif cmd == "curve":
        curve()
    elif cmd == "train":
        train()
    elif cmd == "table":
        text = table()
        if "--check" in sys.argv:
            with open(TABLE, encoding="utf-8") as f:
                if f.read() != text:
                    sys.exit(f"{TABLE}: out of date (correlator.py table)")
            print(f"{TABLE}: up to date")
        else:
            with open(TABLE, "w", encoding="utf-8", newline="\n") as f:
                f.write(text)
            print(TABLE)
    elif cmd == "expect":
        expect()
    else:
        sys.exit("correlator.py eval | curve | train | table [--check] | expect")


if __name__ == "__main__":
    main()
