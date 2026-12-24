#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 1: the voice as a small neural network, in float (PyTorch).
# In: a note's pitch and loudness; out: the levels of its 32 harmonics,
# lab 17's partials, each in dB under the strongest. Learnt from the frames
# harmonics.py finds in an instrument's recordings.
#
#   voice.py sweep <folder>          sizes against dB off on unseen recordings
#   voice.py train <folder> [H ...]  one size on all its recordings: voice.pt
#
# <folder>: one in 0.data, such as clarinet. Its frames come from
# harmonics.py, kept as <folder>.npz here (not in git: made again if missing).
#
# Scored as the composer is: each fifth of the recordings guessed by a model
# of the others. Two baselines without a network: one average spectrum, and
# a table of the average spectrum of each semitone.

import os
import subprocess
import sys

import numpy as np
import torch
from torch import nn

FLOOR = -60.0  # dB under the strongest harmonic: as good as silent
HEARD = -30.0  # the score: only harmonics within 30 dB of the strongest
FOLDS = 5
HERE = os.path.dirname(os.path.abspath(__file__))
PERIODS = (24, 12, 6, 3, 2)  # pitch as sines and cosines of these many semitones


def frames_of(folder):
    path = os.path.join(HERE, folder + ".npz")
    if not os.path.exists(path):
        subprocess.run([sys.executable, os.path.join(HERE, "harmonics.py"), folder, "-o", path],
                       check=True)
    return path


def load(path):
    d = np.load(path)
    midi = 69 + 12 * np.log2(d["f0"] / 440)
    amp = d["amp"]
    valid = amp > -119  # under half the rate
    rel = np.clip(amp - amp.max(1, keepdims=True), FLOOR, 0)
    x = features(midi, d["loud"])
    return x.astype(np.float32), rel.astype(np.float32), valid, midi, d["rec"]


def load_loud(path):
    """Each frame's loudness, dB"""
    return np.load(path)["loud"]


def features(midi, loud):
    """Pitch and loudness, plus the pitch as sines and cosines: a smooth
    input alone cannot follow a timbre that jumps from one reed to the next"""
    cols = [(midi - 66) / 18, (loud + 30) / 12]
    for p in PERIODS:
        cols += [np.sin(2 * np.pi * midi / p), np.cos(2 * np.pi * midi / p)]
    return np.stack(cols, 1)


def error(pred, rel, valid):
    """Mean dB off, over the harmonics heard: under half the rate and within
    30 dB of the strongest (either side, so a missing one counts)"""
    heard = valid & ((rel > HEARD) | (pred > HEARD))
    return float(np.abs(pred - rel)[heard].mean())


class Voice(nn.Module):
    def __init__(self, hidden):
        super().__init__()
        sizes = [2 + 2 * len(PERIODS)] + hidden
        self.layers = nn.ModuleList(nn.Linear(a, b) for a, b in zip(sizes, sizes[1:]))
        self.out = nn.Linear(sizes[-1], 32)

    def forward(self, x):
        for layer in self.layers:
            x = torch.relu(layer(x))
        return FLOOR * torch.sigmoid(self.out(x))  # 0 to -60 dB

    def weights(self):
        return sum(t.numel() for t in self.parameters())


def fit(hidden, x, rel, valid, seed=1, epochs=60):
    torch.manual_seed(seed)
    m = Voice(hidden)
    opt = torch.optim.AdamW(m.parameters(), lr=3e-3, weight_decay=1e-3)
    x, rel, valid = torch.tensor(x), torch.tensor(rel), torch.tensor(valid)
    for _ in range(epochs):
        for i in torch.randperm(len(x)).split(512):
            loss = (torch.abs(m(x[i]) - rel[i]) * valid[i]).sum() / valid[i].sum()
            opt.zero_grad()
            loss.backward()
            opt.step()
    return m.eval()


def folds(rec):
    return [(rec % FOLDS != f, rec % FOLDS == f) for f in range(FOLDS)]


def baselines(rel, valid, midi, rec):
    err_one = err_tab = n = 0.0
    for train, test in folds(rec):
        w = valid[train]
        mean = (rel[train] * w).sum(0) / np.maximum(w.sum(0), 1)
        semi = np.round(midi).astype(int)
        table = {}
        for s in np.unique(semi[train]):
            k = train & (semi == s)
            table[s] = (rel[k] * valid[k]).sum(0) / np.maximum(valid[k].sum(0), 1)
        known = np.array(sorted(table))
        near = known[np.abs(semi[test][:, None] - known[None]).argmin(1)]  # the nearest semitone known
        tab = np.array([table[s] for s in near])
        m = int(valid[test].sum())
        err_one += error(np.broadcast_to(mean, rel[test].shape), rel[test], valid[test]) * m
        err_tab += error(tab, rel[test], valid[test]) * m
        n += m
    return err_one / n, err_tab / n, len(np.unique(np.round(midi))) * 32


def unseen(hidden, x, rel, valid, rec):
    err = n = 0.0
    for train, test in folds(rec):
        m = fit(hidden, x[train], rel[train], valid[train])
        with torch.no_grad():
            pred = m(torch.tensor(x[test])).numpy()
        k = int(valid[test].sum())
        err += error(pred, rel[test], valid[test]) * k
        n += k
    return err / n, m.weights()


def main():
    torch.set_num_threads(os.cpu_count() or 1)
    if len(sys.argv) < 3 or sys.argv[1] not in ("sweep", "train"):
        sys.exit("voice.py sweep <folder> | train <folder> [H ...]")
    folder = sys.argv[2]
    x, rel, valid, midi, rec = load(frames_of(folder))
    print(f"{folder}: {len(x)} frames, {len(np.unique(rec))} recordings")
    if sys.argv[1] == "sweep":
        one, tab, size = baselines(rel, valid, midi, rec)
        print("model                 weights   dB off (recordings never seen)")
        print(f"one average spectrum       32   {one:5.2f}")
        print(f"a spectrum a semitone  {size:6d}   {tab:5.2f}")
        for hidden in ([16], [32], [16, 16], [32, 16], [32, 32]):
            err, w = unseen(hidden, x, rel, valid, rec)
            print(f"network {str(hidden):14} {w:6d}   {err:5.2f}", flush=True)
    else:
        hidden = [int(h) for h in sys.argv[3:]] or [16, 16]
        m = fit(hidden, x, rel, valid)
        with torch.no_grad():
            err = error(m(torch.tensor(x)).numpy(), rel, valid)
        notes = np.round(midi)
        torch.save({"hidden": hidden, "folder": folder, "state": m.state_dict(),
                    "notes": (int(notes.min()), int(notes.max()))},
                   os.path.join(HERE, "voice.pt"))
        print(f"voice.pt: {folder}, hidden {hidden}, {m.weights()} weights, "
              f"MIDI {int(notes.min())} to {int(notes.max())}; {err:.2f} dB off on its own frames")


if __name__ == "__main__":
    main()
