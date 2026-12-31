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


# ---- the saz: sympathetic strings and a natural tail

# The open courses of a baglama in baglama duzeni, as the recordings show them ringing
# along: A3, D4, G3 and the G3 course's low octave (bam) string G2; MIDI key, cents.
# A course's two strings lie a cent or two apart, as real ones do.
SAZ_OPEN = [(57, -1.0), (57, 1.0), (62, -1.5), (62, 1.0), (55, -1.0), (55, 1.5), (43, 0.0)]
SAZ_SYMP = 0.015    # their level: a held note keeps the recordings' open-string partials


# Open courses struck with every stroke: real players strike them along with the melody
# (Tomlija's sargija, lopopopooo's riff, xserra's baglama ring a drone on the final through
# 92 to 99 % of their playing). The low final (G2 to F#3), its octave and the fifth above
# that; dB against the stroke: the level that brings the saz parts' spectrum closest
# to the recordings' (README).
SAZ_COURSES = [(0, -6.0), (12, -18.0), (19, -27.0)]


def saz_low_final(final):
    """The low course's key for a tune's final (pitch class): G2 to F#3."""
    return 43 + (final - 43) % 12


def saz_t60(f):
    """Ring time (s) of an open string's partial at f Hz, as the recordings decay:
    about 8 dB/s under 300 Hz, 15 near 1 kHz, 20 at 3 kHz."""
    return float(np.interp(math.log2(f), np.log2([300, 1000, 3000]), [7.5, 4.0, 3.0]))


def saz_strings(sr, length=4.0, parts=10):
    """Impulse response of the open strings: each partial a decaying sine (no random
    numbers), 1/k loud, the last 0.5 s faded; unit energy."""
    t = np.arange(int(length * sr)) / sr
    h = np.zeros_like(t)
    for m, c in SAZ_OPEN:
        f0 = 440 * 2 ** ((m - 69 + c / 100) / 12)
        for k in range(1, parts + 1):
            if k * f0 > 0.45 * sr:
                break
            h += np.sin(2 * np.pi * k * f0 * t) * np.exp(-6.9078 * t / saz_t60(k * f0)) / k
    h[:int(0.002 * sr)] *= np.linspace(0, 1, int(0.002 * sr))
    nf = int(0.5 * sr)
    h[-nf:] *= np.cos(np.linspace(0, np.pi / 2, nf)) ** 2
    return h / np.sqrt(np.sum(h ** 2))


def sympathetic(x, sr, g=SAZ_SYMP):
    """x (n, channels) or (n,): the open strings ringing along, g under the note; same length."""
    h = saz_strings(sr)
    if x.ndim == 1:
        return x + g * fftconvolve(x, h)[:len(x)]
    return x + g * np.stack([fftconvolve(x[:, c], h)[:len(x)] for c in range(x.shape[1])], axis=1)


def bands3(x, sr, edges=(500, 2000)):
    """x split into 3 bands that sum to x again (zero-phase filters)."""
    out, prev = [], np.zeros_like(x)
    for fc in edges:
        lp = sosfiltfilt(butter(4, fc / (sr / 2), output='sos'), x)
        out.append(lp - prev)
        prev = lp
    out.append(x - prev)
    return out


def db_slope(x, sr, t0, t1):
    """The level's fall over t0..t1 s, dB/s (a line through the 50 ms envelope)."""
    e = 20 * np.log10(env(x, sr, 50) + 1e-12)
    t = np.arange(len(e)) / sr
    a, b = int(t0 * sr), int(t1 * sr)
    return float(np.polyfit(t[a:b], e[a:b], 1)[0])


def extend_tail(x, sr, max_s=5.0, floor_db=-60, fade_ms=80, seg_s=0.5, xf_ms=60):
    """A plucked note cut off while it still rings (the saz recordings stop at 2 s, 20 to
    35 dB down): its last seg_s before the end fade looped, level-flattened, then each of 3
    bands dying away at the rate it falls in the recording. Ends floor_db under the peak
    or at max_s, with a fade. Returns y and the bands' slopes (dB/s)."""
    j = len(x) - int(fade_ms / 1000 * sr)                  # where the fade began
    whole = db_slope(x[:j], sr, 0.4, j / sr - 0.05)
    slopes = [min(-3.0, db_slope(b, sr, 0.4, j / sr - 0.05)) for b in bands3(x[:j], sr)]
    n, xf = int(seg_s * sr), int(xf_ms / 1000 * sr)
    src = x[j - n:j] * 10 ** (-whole * (np.arange(n) / sr - seg_s) / 20)   # flat, at the join's level
    w = np.sin(np.linspace(0, np.pi / 2, xf)) ** 2
    need = int(max_s * sr) - j + xf
    out, carry = [src[:n - xf]], src[n - xf:]
    while sum(len(o) for o in out) < need:
        nxt = src.copy()
        nxt[:xf] = carry * (1 - w) + nxt[:xf] * w
        out.append(nxt[:n - xf])
        carry = nxt[n - xf:]
    c = np.concatenate(out)[:need]
    t = np.arange(len(c)) / sr
    tail = np.zeros_like(c)
    for b, xb, s in zip(bands3(c, sr), bands3(x[:j], sr), slopes):
        lvl = np.sqrt(np.mean(xb[-int(0.1 * sr):] ** 2)) / (np.sqrt(np.mean(b[:int(0.1 * sr)] ** 2)) + 1e-12)
        tail += b * lvl * 10 ** (s * t / 20)
    y = np.concatenate([x[:j - xf], x[j - xf:j] * (1 - w) + tail[:xf] * w, tail[xf:]])
    e = 20 * np.log10(env(y, sr, 50) + 1e-12)
    end = int(np.nonzero(e > e.max() + floor_db)[0][-1]) + 1
    y = y[:end].copy()
    nf = int(fade_ms / 1000 * sr)
    y[-nf:] *= np.cos(np.linspace(0, np.pi / 2, nf)) ** 2
    return y, slopes


# ---- the male voice: a sung note held as long as the arranger needs, without a short loop

VOICE_JITTER = 0.003    # the periods' spread, relative: the re-sung part's jitter
VOICE_SHIMMER = 0.6     # dB: each period's level spread
VOICE_BREATH = -26.0    # dB under the voice: breath noise, pulsed with the periods


def pitch_marks(x, sr, fmin, fmax):
    """One mark a period, on the peak of the low-passed wave: [(sample, period)]."""
    tr = f0_track(x, sr, win=1024, hop=128, fmin=fmin, fmax=fmax, thr=0.2)
    t = np.arange(len(tr)) * 128 + 512
    ok = tr[:, 0] > 0
    if ok.sum() < 4:
        return []
    per = np.interp(np.arange(len(x)), t[ok], sr / tr[ok, 0])
    f0 = float(np.median(tr[ok, 0]))
    lp = sosfiltfilt(butter(4, min(0.45 * sr, 1.4 * f0) / (sr / 2), 'low', output='sos'), x)
    m = int(np.argmax(lp[:int(per[0])]))
    out = []
    while m + 1.3 * per[m] < len(x):
        out.append((m, float(per[m])))
        c = int(m + per[m])                    # the next peak: within 15 % of a period
        w = max(2, int(0.15 * per[m]))
        m = c - w + int(np.argmax(lp[c - w:c + w + 1]))
    return out


def sung_sustain(x, sr, f0, head_s, out_s, fmin, fmax, seed, xf_ms=30):
    """A sung note x held out_s longer: its first head_s as sung, then its steady part
    sung again at f0 (PSOLA). Each period is a grain two periods long, taken on a random
    walk through the steady part: the colour wanders as a held note's does, and no short
    stretch repeats. The note's own vibrato goes (the arranger sings one); jitter,
    shimmer and breath as VOICE_*. None if too few periods are found."""
    rng = np.random.default_rng(seed)
    pm = pitch_marks(x, sr, fmin, fmax)
    h = int(head_s * sr)
    src = [k for k in range(1, len(pm) - 1)
           if pm[k][0] >= h - pm[k][1] and pm[k + 1][0] < len(x) - int(0.03 * sr)]
    if len(src) < 8:
        return None
    lo, hi = src[0], src[-1]
    T0 = sr / f0
    n = int((head_s + out_s) * sr)
    y = np.zeros(n + 4 * int(T0))
    o, k, marks = float(h), lo, []
    while o < n:
        (ma, _), (mb, _), (mc, _) = pm[k - 1], pm[k], pm[k + 1]
        g = x[ma:mc].copy()
        g[:mb - ma] *= np.sin(np.linspace(0, np.pi / 2, mb - ma)) ** 2
        g[mb - ma:] *= np.cos(np.linspace(0, np.pi / 2, mc - mb)) ** 2
        a = int(round(o)) - (mb - ma)
        if a >= 0:
            y[a:a + len(g)] += g * 10 ** (VOICE_SHIMMER * rng.standard_normal() / 20)
        marks.append(o)
        o += T0 * (1 + VOICE_JITTER * rng.standard_normal())
        k += int(rng.choice((-1, 0, 1, 1, 2)))         # mostly onwards, sometimes back
        k = 2 * hi - k if k > hi else 2 * lo - k if k < lo else k
    # breath: noise over 1.2 kHz, pulsed with the periods (air through the open glottis)
    nz = sosfiltfilt(butter(2, [1200 / (sr / 2), 7000 / (sr / 2)], 'band', output='sos'),
                     rng.standard_normal(len(y)))
    pulse = np.full(len(y), 0.3)
    w = int(0.5 * T0)
    for m in marks:
        a = int(m + 0.25 * T0)
        if a + w <= len(y):
            pulse[a:a + w] += np.hanning(w)
    nz *= pulse
    y += nz * np.sqrt(np.mean(y[h:n] ** 2) / np.mean(nz[h:n] ** 2)) * 10 ** (VOICE_BREATH / 20)
    y = y[:n]
    # as loud as the steady part it came from; the sung head, then a crossfade
    y *= np.sqrt(np.mean(x[pm[lo][0]:pm[hi][0]] ** 2) / np.mean(y[h:] ** 2))
    L = int(xf_ms / 1000 * sr)
    fade = np.sin(np.linspace(0, np.pi / 2, L)) ** 2
    y[:h] = x[:h]
    y[h:h + L] = x[h:h + L] * (1 - fade) + y[h:h + L] * fade
    return y
