#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 1: the composer as a small neural network, in float (PyTorch).
# The same notes as the Markov chain (LAB_0b---MarkovChain/markov.py): pitches
# counted from a song's last note, lengths in sixteenths. In: the last WINDOW
# notes, out: the odds of the next pitch and the next length.
#
#   composer.py sweep            sizes against bits a note on unseen songs
#   composer.py train [H ...]    one size on all songs: composer.pt
#
# Its songs: the ones composer-songs.txt names, read by markov.songs().
#
# A note goes in as two 1-hot codes. A dense layer on 1-hot inputs only adds
# up the weight rows of the codes that are 1: 2 x WINDOW rows, no multiply.
# The chip does the same.

import math
import os
import sys

import torch
from torch import nn

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(HERE, "..", "LAB_0b---MarkovChain"))
import markov  # noqa: E402

P, L = markov.PITCHES, markov.LENGTHS  # codes of a pitch and a length
EDGE = markov.EDGE
WINDOW = 4  # notes back: 4 guessed best (composer.py sweep tries 4, 8, 16)
E = 8  # numbers a note code becomes
FOLDS = 5  # songs split in 5: each fifth guessed by a model of the rest
IGNORE = -100  # no length after a tune's last note
SONGS = os.path.join(HERE, "composer-songs.txt")  # the songs it learns, pinned


def songs():
    """The songs composer-songs.txt names, as markov.songs() reads them"""
    return markov.songs(SONGS)


def examples(data, window=None):
    """(inputs, pitch, length): the codes of the WINDOW notes before each
    note, and that note. After a tune's last note comes the edge."""
    w = window or WINDOW
    x, yp, yl = [], [], []
    for p, n in data:
        p, n = p + [EDGE], n + [IGNORE]
        hp, hl = [EDGE] * w, [EDGE] * w
        for k in range(len(p)):
            # code i of note j back: input j * (P + L) + i; length after pitch
            x.append([j * (P + L) + hp[-1 - j] for j in range(w)] +
                     [j * (P + L) + P + hl[-1 - j] for j in range(w)])
            yp.append(p[k])
            yl.append(n[k])
            hp, hl = hp[1:] + [p[k]], hl[1:] + [max(n[k], 0)]
    return torch.tensor(x), torch.tensor(yp), torch.tensor(yl)


class Composer(nn.Module):
    """1-hot notes in, hidden layers of ReLU, pitch and length logits out"""

    def __init__(self, hidden, window=WINDOW, dropout=0.3):
        super().__init__()
        self.first = nn.EmbeddingBag(window * (P + L), hidden[0], mode="sum")
        self.drop = nn.Dropout(dropout)
        self.bias = nn.Parameter(torch.zeros(hidden[0]))
        self.rest = nn.ModuleList(nn.Linear(a, b) for a, b in zip(hidden, hidden[1:]))
        self.out = nn.Linear(hidden[-1], P + L)

    def forward(self, x):
        h = self.drop(torch.relu(self.first(x) + self.bias))
        for layer in self.rest:
            h = self.drop(torch.relu(layer(h)))
        z = self.out(h)
        return z[:, :P], z[:, P:]

    def weights(self):
        return sum(t.numel() for t in self.parameters())


class EmbedComposer(Composer):
    """The same, but each pitch and each length code first becomes a small
    vector of E numbers, the same vector at every place in the window: the
    window learns from every note, not each place from its own"""

    def __init__(self, hidden, window=WINDOW, dropout=0.3, e=8):
        nn.Module.__init__(self)
        self.window = window
        self.pitch = nn.Embedding(P, e)
        self.length = nn.Embedding(L, e)
        self.first = nn.Linear(2 * window * e, hidden[0])
        self.drop = nn.Dropout(dropout)
        self.rest = nn.ModuleList(nn.Linear(a, b) for a, b in zip(hidden, hidden[1:]))
        self.out = nn.Linear(hidden[-1], P + L)

    def forward(self, x):
        w = self.window
        place = torch.arange(w) * (P + L)  # examples() codes: back to plain codes
        v = torch.cat([self.pitch(x[:, :w] - place).flatten(1),
                       self.length(x[:, w:] - place - P).flatten(1)], 1)
        h = self.drop(torch.relu(self.first(v)))
        for layer in self.rest:
            h = self.drop(torch.relu(layer(h)))
        z = self.out(h)
        return z[:, :P], z[:, P:]


def loss_bits(model, x, yp, yl):
    """Mean bits a pitch and a length (cross entropy in log 2)"""
    zp, zl = model(x)
    lp = nn.functional.cross_entropy(zp, yp)
    ll = nn.functional.cross_entropy(zl, yl, ignore_index=IGNORE)
    return lp / math.log(2), ll / math.log(2)


def fit(hidden, songs, window=WINDOW, seed=1, patience=20, epochs=400, e=0):
    """Trained on four fifths of songs; the other fifth says when to stop:
    the epoch it was guessed best (early stopping)"""
    torch.manual_seed(seed)
    train = [s for i, s in enumerate(songs) if i % 5 != 4]
    hold = [s for i, s in enumerate(songs) if i % 5 == 4]
    x, yp, yl = examples(train, window)
    hx, hyp, hyl = examples(hold, window)
    model = EmbedComposer(hidden, window, e=e) if e else Composer(hidden, window)
    opt = torch.optim.AdamW(model.parameters(), lr=3e-3, weight_decay=0.05)
    best, best_state, since = float("inf"), None, 0
    for _ in range(epochs):
        model.train()
        for i in torch.randperm(len(x)).split(256):
            lp, ll = loss_bits(model, x[i], yp[i], yl[i])
            opt.zero_grad()
            (lp + ll).backward()
            opt.step()
        model.eval()
        with torch.no_grad():
            score = sum(float(v) for v in loss_bits(model, hx, hyp, hyl))
        if score < best:
            best, since = score, 0
            best_state = {k: v.clone() for k, v in model.state_dict().items()}
        else:
            since += 1
            if since >= patience:
                break
    model.load_state_dict(best_state)
    model.eval()
    return model


def unseen_bits(hidden, data, window=WINDOW, e=0):
    """Each fifth of the songs guessed by a model of the other four; the mean
    over all their notes, as markov.py eval"""
    tp = tl = n_p = n_l = 0.0
    for f in range(FOLDS):
        train = [s for i, s in enumerate(data) if i % FOLDS != f]
        test = [s for i, s in enumerate(data) if i % FOLDS == f]
        model = fit(hidden, train, window, e=e)
        x, yp, yl = examples(test, window)
        with torch.no_grad():
            lp, ll = loss_bits(model, x, yp, yl)
        m = int((yl != IGNORE).sum())
        tp, tl, n_p, n_l = tp + float(lp) * len(yp), tl + float(ll) * m, n_p + len(yp), n_l + m
    return tp / n_p, tl / n_l, model.weights()


def main():
    torch.set_num_threads(os.cpu_count() or 1)
    if len(sys.argv) < 2 or sys.argv[1] not in ("sweep", "sweep-embed", "train"):
        sys.exit("composer.py sweep | sweep-embed | train [H ...]")
    data = songs()
    print(f"{len(data)} songs, {sum(len(p) for p, _ in data)} notes, window {WINDOW}")
    if sys.argv[1] == "sweep":
        print("window  hidden      weights   pitch  length  (bits a note, songs never seen)")
        for window in (4, 8, 16):
            for hidden in ([16], [32], [64], [128], [32, 32], [64, 32], [64, 64, 32]):
                bp, bl, w = unseen_bits(hidden, data, window)
                print(f"{window:6d}  {str(hidden):10} {w:8d}   {bp:5.2f}  {bl:6.2f}", flush=True)
    elif sys.argv[1] == "sweep-embed":
        print("window  e  hidden      weights   pitch  length  (bits a note, songs never seen)")
        for window in (4, 8, 16):
            for e in (4, 8):
                for hidden in ([32], [64], [64, 32]):
                    bp, bl, w = unseen_bits(hidden, data, window, e)
                    print(f"{window:6d} {e:2d}  {str(hidden):10} {w:8d}   {bp:5.2f}  {bl:6.2f}",
                          flush=True)
    else:
        hidden = [int(h) for h in sys.argv[2:]] or [32]
        model = fit(hidden, data, e=E)
        torch.save({"hidden": hidden, "window": WINDOW, "e": E, "state": model.state_dict()},
                   os.path.join(HERE, "composer.pt"))
        print(f"composer.pt: hidden {hidden}, {model.weights()} weights")


if __name__ == "__main__":
    main()
