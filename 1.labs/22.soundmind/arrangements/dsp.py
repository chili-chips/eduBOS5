# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Small DSP helpers for the lab 22 sample bank: load, f0 (YIN), envelope, trim, loop."""
import math
import os
import numpy as np
import soundfile as sf
from scipy.signal import fftconvolve, butter, sosfiltfilt

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.normpath(os.path.join(HERE, '..', '0.data'))   # lab 22's recordings
BUILD = os.path.join(HERE, 'build')                            # work files, not in git


def load(path, t0=None, t1=None):
    x, sr = sf.read(path, always_2d=True, dtype='float64')
    x = x.mean(axis=1)
    if t0 is not None:
        x = x[int(t0 * sr): int(t1 * sr) if t1 else None]
    return x, sr


def yin(frame, sr, fmin=55, fmax=1600, thr=0.15):
    """f0 of one frame, (f0, aperiodicity); f0 0 when unvoiced."""
    n = len(frame)
    w = n // 2
    maxlag = min(int(sr / fmin), n - w)
    minlag = max(2, int(sr / fmax))
    x = frame - frame.mean()
    r = fftconvolve(x, x[:w][::-1], 'valid')[:maxlag + 1]       # r[tau] = sum x[j] x[j+tau]
    c = np.cumsum(np.r_[0, x ** 2])
    e0 = c[w]
    et = c[w:w + maxlag + 1] - c[:maxlag + 1]
    d = e0 + et - 2 * r
    d[0] = 0
    cm = d[1:] * np.arange(1, maxlag + 1) / np.maximum(np.cumsum(d[1:]), 1e-12)
    cm = np.r_[1, cm]
    cand = np.nonzero(cm[minlag:] < thr)[0]
    if len(cand) == 0:
        tau = minlag + int(cm[minlag:].argmin())
        if cm[tau] > 0.35:
            return 0.0, float(cm[tau])
    else:
        tau = minlag + int(cand[0])
        while tau + 1 <= maxlag and cm[tau + 1] < cm[tau]:
            tau += 1
    if 1 <= tau < maxlag:
        a, b, g = cm[tau - 1], cm[tau], cm[tau + 1]
        den = a - 2 * b + g
        tau = tau + (0.5 * (a - g) / den if den else 0)
    return sr / tau, float(cm[int(round(tau))])


def f0_track(x, sr, win=2048, hop=512, **kw):
    out = []
    for i in range(0, len(x) - win, hop):
        out.append(yin(x[i:i + win], sr, **kw))
    return np.array(out).reshape(-1, 2)


def midi_of(f):
    return 69 + 12 * math.log2(f / 440)


def env(x, sr, ms=10):
    n = max(1, int(sr * ms / 1000))
    return np.sqrt(np.convolve(x ** 2, np.ones(n) / n, 'same'))


def stable_f0(x, sr, t0=0.08, t1=None):
    """Median f0 over the steady part, plus its spread in cents."""
    seg = x[int(t0 * sr): int(t1 * sr) if t1 else None]
    tr = f0_track(seg, sr)
    v = tr[(tr[:, 0] > 0) & (tr[:, 1] < 0.2), 0]
    if len(v) < 3:
        return 0.0, 999
    m = float(np.median(v))
    cents = 1200 * np.log2(v / m)
    v = v[np.abs(cents) < 60]
    m = float(np.median(v))
    return m, float(np.std(1200 * np.log2(v / m)))


def onset(x, sr, rel_db=-40):
    e = env(x, sr, 2)
    th = e.max() * 10 ** (rel_db / 20)
    i = int(np.nonzero(e > th)[0][0])
    return max(0, i - int(0.003 * sr))


def trim(x, sr, floor_db=-60, fade_ms=60, max_s=None):
    """Cut to onset .. where the envelope stays below floor; fade the tail."""
    i0 = onset(x, sr)
    x = x[i0:]
    e = env(x, sr, 20)
    above = np.nonzero(e > e.max() * 10 ** (floor_db / 20))[0]
    end = int(above[-1]) + 1 if len(above) else len(x)
    if max_s:
        end = min(end, int(max_s * sr))
    x = x[:end].copy()
    nf = min(len(x) // 3, int(sr * fade_ms / 1000))
    x[-nf:] *= np.cos(np.linspace(0, np.pi / 2, nf)) ** 2
    return x


def hp(x, sr, fc=4000):
    sos = butter(4, fc / (sr / 2), 'high', output='sos')
    return sosfiltfilt(sos, x)


def find_loop(x, sr, f0, lo_s, hi_s, min_len_s=0.5, max_len_s=2.0, xf_ms=40):
    """Loop start/end in [lo_s, hi_s]: steady loudness, matching waveform; then a baked
    crossfade so the seam is continuous. Returns (y, ls, le, score)."""
    per = sr / f0
    e = env(x, sr, 30)
    lo, hi = int(lo_s * sr), int(min(hi_s * sr, len(x) - 1))
    zc = np.nonzero((x[lo:hi - 1] <= 0) & (x[lo + 1:hi] > 0))[0] + lo + 1
    win = int(2 * per) + 8
    best = None
    rng = np.random.default_rng(1)
    starts = zc[(zc > lo + int(xf_ms / 1000 * sr)) & (zc < hi - int(min_len_s * sr))]
    if len(starts) > 120:
        starts = np.sort(rng.choice(starts, 120, replace=False))
    for s in starts:
        ends = zc[(zc >= s + int(min_len_s * sr)) & (zc <= min(hi, s + int(max_len_s * sr)))]
        if len(ends) == 0:
            continue
        if len(ends) > 200:
            ends = ends[::len(ends) // 200 + 1]
        a = x[s:s + win]
        for t in ends:
            b = x[t:t + win]
            if len(b) < win:
                continue
            mis = np.sqrt(np.mean((a - b) ** 2)) / (np.sqrt(np.mean(a ** 2)) + 1e-9)
            lvl = abs(math.log((e[s] + 1e-9) / (e[t] + 1e-9)))
            sc = mis + 2 * lvl - 0.05 * (t - s) / sr
            if best is None or sc < best[0]:
                best = (sc, int(s), int(t))
    sc, ls, le = best
    y = x[:le + 64].copy()           # a few guard samples after the loop end
    L = min(int(xf_ms / 1000 * sr), ls)
    w = np.sin(np.linspace(0, np.pi / 2, L)) ** 2
    y[le - L:le] = x[le - L:le] * (1 - w) + x[ls - L:ls] * w
    y[le:le + 64] = x[ls:ls + 64]    # guard = what follows the loop start
    return y, ls, le, sc


def seam_click(y, ls, le, sr, reps=3):
    """Unroll the loop a few times; peak of the high-pass residual at the seams over its
    median level around them (1 = no click)."""
    body = y[ls:le]
    z = np.concatenate([y[:le]] + [body] * reps)
    h = np.abs(hp(z, sr, 6000))
    seams = [le + k * len(body) for k in range(reps)]
    w = int(0.002 * sr)
    ratios = []
    for s in seams:
        near = h[s - w:s + w].max()
        ref = np.median(h[max(0, s - int(0.2 * sr)):s - w]) + 1e-9
        loc = np.percentile(h[max(0, s - int(0.2 * sr)):s - w], 99.5) + 1e-9
        ratios.append(near / loc)
    jump = max(abs(z[s] - z[s - 1]) for s in seams) / (np.abs(np.diff(y[ls:le])).max() + 1e-12)
    return max(ratios), jump
