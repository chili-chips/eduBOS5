#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Does a voice sing or play? One line of measures per recording or part.

  voice_check.py FILE...                 WAV, FLAC or MP3 (the first 90 s, mono, 24 kHz)
  voice_check.py --part ROLE SF2 MID...  one part of each arrangement, rendered dry

Per file, from the f0 (YIN, 5 ms steps) and the level of its voiced frames:
  centroid   spectral centroid, Hz (50 Hz to 8 kHz)
  low        energy under 500 Hz, %
  HNR        harmonics over noise, dB (YIN's aperiodicity): breath and roughness lower it
and over its held notes (0.8 s or more, the first 0.15 s and last 0.1 s left out):
  vib c, Hz  vibrato width (cents, peak) and rate (the 3 to 9 Hz part of the pitch)
  rate sd    the spread of the vibrato's cycle lengths, %
  width sd   the spread of its cycles' widths, %
  jitter     pitch over 15 Hz, cents;  shimmer: level over 15 Hz, dB
  repeat     the colour's strongest repeat, 0.1 to 0.6 s apart (20 bands, 10 ms frames;
             1 = the same each time): a short loop repeats, a singer does not
Each a median. Needs ffmpeg (MP3) and fluidsynth (--part)."""
import math, os, subprocess, sys, tempfile
import numpy as np
import soundfile as sf
from scipy.signal import resample_poly
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from dsp import yin

SR = 24000
HOP = 120           # 5 ms
WIN = 512           # YIN frame: two periods of 95 Hz
AP = 0.3            # voiced: YIN aperiodicity under this (real recordings carry a room)


def read(path, max_s=90):
    if path.endswith('.mp3'):
        raw = subprocess.run(['ffmpeg', '-v', 'quiet', '-i', path, '-t', str(max_s), '-ac', '1',
                              '-ar', str(SR), '-f', 'f32le', '-'], capture_output=True, check=True).stdout
        return np.frombuffer(raw, np.float32).astype(float)
    x, sr = sf.read(path, always_2d=True)
    x = x.mean(axis=1)[:int(max_s * sr)]
    g = math.gcd(SR, sr)
    return resample_poly(x, SR // g, sr // g)


def part(role, sf2, mid, wav):
    """One part of an arrangement alone, dry (no reverb, no chorus)."""
    import mido
    mf = mido.MidiFile(mid)
    sm = mido.MidiFile(type=1, ticks_per_beat=mf.ticks_per_beat)
    sm.tracks += [mf.tracks[0]] + [t for t in mf.tracks[1:] if t and t[0].type == 'track_name'
                                    and t[0].name == role]
    sm.save(wav[:-4] + '.mid')
    subprocess.run(['fluidsynth', '-ni', '-q', '-g', '0.6', '-r', '48000', '-R', '0', '-C', '0',
                    '-o', 'audio.file.format=float', '-F', wav, sf2, wav[:-4] + '.mid'],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def band(c, fs, lo, hi):
    """c's lo..hi Hz part (FFT mask)."""
    C = np.fft.rfft(c - c.mean())
    f = np.fft.rfftfreq(len(c), 1 / fs)
    C[(f < lo) | (f > hi)] = 0
    return np.fft.irfft(C, len(c))


def detrend(v):
    t = np.arange(len(v))
    return v - np.polyval(np.polyfit(t, v, 2), t)


def f0_frames(x):
    def one(fr):
        try:
            return yin(fr, SR, 95, 520, 0.15)
        except IndexError:          # YIN's parabola can step off the frame on noise
            return 0.0, 1.0
    n = (len(x) - WIN) // HOP
    tr = np.array([one(x[i * HOP:i * HOP + WIN]) for i in range(n)])
    lvl = 20 * np.log10(np.array([np.sqrt(np.mean(x[i * HOP:i * HOP + 240] ** 2)) for i in range(n)]) + 1e-9)
    return tr[:, 0], tr[:, 1], lvl


def notes_of(c, voiced, fs):
    """Voiced runs, split where the 150 ms median pitch steps over 70 cents: [(a, b)]."""
    out, i, n = [], 0, len(c)
    while i < n:
        if not voiced[i]:
            i += 1
            continue
        j = i
        while j + 1 < n and voiced[j + 1] and abs(c[j + 1] - c[j]) < 60:
            j += 1
        seg = c[i:j + 1]
        sm = np.array([np.median(seg[max(0, k - 15):k + 16]) for k in range(len(seg))])
        k0 = 0
        for k in range(1, len(seg) + 1):
            if k == len(seg) or abs(sm[k] - np.median(sm[k0:k])) > 70:
                if k - k0 >= int(0.25 * fs):
                    out.append((i + k0, i + k))
                k0 = k
        i = j + 1
    return out


def repeat(seg):
    """The strongest repeat of the colour, 0.1 to 0.6 s apart: autocorrelation of 20
    log bands (150 Hz to 6 kHz, 10 ms frames, each band's mean removed)."""
    nf = len(seg) // 240 - 4
    if nf <= 70:
        return None
    edges = np.geomspace(150, 6000, 21)
    fr = np.fft.rfftfreq(960, 1 / SR)
    sel = [(fr >= a) & (fr < b) for a, b in zip(edges[:-1], edges[1:])]
    B = []
    for k in range(nf):
        p = np.abs(np.fft.rfft(seg[k * 240:k * 240 + 960] * np.hanning(960))) ** 2
        B.append([np.log(p[s].sum() + 1e-12) for s in sel])
    B = np.array(B)
    B -= B.mean(axis=0)
    den = (B * B).sum()
    ac = [(B[:-L] * B[L:]).sum() / den * nf / (nf - L) for L in range(10, min(61, nf - 20))]
    return max(ac) if ac else None


def measure(x):
    fs = SR / HOP
    f0, ap, lvl = f0_frames(x)
    voiced = (f0 > 0) & (ap < AP) & (lvl > lvl.max() - 35)
    c = np.where(voiced, 1200 * np.log2(np.maximum(f0, 1) / 440), np.nan)
    V = {k: [] for k in ('width', 'rate', 'rsd', 'dsd', 'jit', 'shim', 'rep')}
    for a, b in notes_of(c, voiced, fs):
        if (b - a) / fs < 0.8:
            continue
        a0, b0 = a + int(.15 * fs), b - int(.1 * fs)
        cs, es = detrend(c[a0:b0]), detrend(lvl[a0:b0])
        vb = band(cs, fs, 3, 9)
        V['width'].append(math.sqrt(2) * vb.std())
        z = np.nonzero((vb[:-1] < 0) & (vb[1:] >= 0))[0]
        if len(z) >= 3:
            per = np.diff(z) / fs
            V['rate'].append(1 / per.mean())
            V['rsd'].append(per.std() / per.mean() * 100)
            amp = [np.ptp(vb[z[k]:z[k + 1]]) / 2 for k in range(len(z) - 1)]
            V['dsd'].append(np.std(amp) / max(np.mean(amp), 1e-6) * 100)
        V['jit'].append((cs - band(cs, fs, 0, 15)).std())
        V['shim'].append((es - band(es, fs, 0, 15)).std())
        r = repeat(x[a0 * HOP:b0 * HOP])
        if r is not None:
            V['rep'].append(r)
    P = np.zeros(1025)
    for k in np.nonzero(voiced)[0][::2]:
        s = x[k * HOP:k * HOP + 2048]
        if len(s) == 2048:
            P += np.abs(np.fft.rfft(s * np.hanning(2048))) ** 2
    fr = np.fft.rfftfreq(2048, 1 / SR)
    m = (fr > 50) & (fr < 8000)
    mag = np.sqrt(P[m])
    r = {k: float(np.median(v)) if v else float('nan') for k, v in V.items()}
    r.update(held=len(V['width']), cen=(mag * fr[m]).sum() / mag.sum(),
             low=P[m & (fr < 500)].sum() / P[m].sum() * 100,
             hnr=float(np.median(10 * np.log10((1 - ap[voiced]) / np.maximum(ap[voiced], 1e-4)))))
    return r


def main():
    a = sys.argv[1:]
    if not a or a[0] in ('-h', '--help'):
        print(__doc__)
        return
    print(f'{"":28s} held centroid  low   HNR  vib c   Hz  rate sd  width sd  jitter  shimmer  repeat')
    with tempfile.TemporaryDirectory() as tmp:
        if a[0] == '--part':
            role, sf2, mids = a[1], a[2], a[3:]
            files = []
            for mid in mids:
                wav = os.path.join(tmp, os.path.basename(mid)[:-4] + '.wav')
                part(role, sf2, mid, wav)
                files.append(wav)
        else:
            files = a
        for p in files:
            r = measure(read(p))
            print(f'{os.path.basename(p)[:28]:28s} {r["held"]:4d} {r["cen"]:6.0f} Hz {r["low"]:3.0f} % '
                  f'{r["hnr"]:5.1f} {r["width"]:5.1f} {r["rate"]:5.2f} {r["rsd"]:6.1f} % {r["dsd"]:6.1f} % '
                  f'{r["jit"]:5.1f} c {r["shim"]:5.2f} dB {r["rep"]:6.2f}', flush=True)


if __name__ == '__main__':
    main()
