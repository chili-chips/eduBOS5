#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Lab 22, step 9: the arrangements' sample bank, for the board.

arrangements/lab22-sevdah.sf2 holds 44.1 kHz recordings, several velocity
layers a key. The board's voices (lab 18's wave tables) play 16-bit samples
at its own rate, 24,107 Hz, from the 8 MB SDRAM. So, for each instrument:

  one layer      a key keeps one take: the layer most notes are played in
  the rate       resampled to 24,107 Hz (FFT, scipy)
  the loops      found again at the new rate, with a crossfade (dsp.py's
                 find_loop); a looped sample ends at its loop's end
  the level      each instrument scaled to the same loudness, peaks in range

  bank2board.py [OUT.BIN]          BANK.BIN for the microSD card (and a summary)
  bank2board.py --small OUT.BIN    a short bank for the bench: 50 ms a sample

BANK.BIN, little-endian, all offsets in 16-bit samples from the file's start
(the firmware copies it to the SDRAM at sample address 0):
  'BANK', u16 instruments, u16 zones, u16 parts, u16 rate, u32 data (where
  the samples start), u32 samples (the data's length)
  parts x       u8 instrument, u8 level (x 1/256), u16 0
  instruments x u16 first zone, u16 zones, u16 fall (the gain's fall a sample
                after the key, of 65535), u16 0
  zones x       u8 lowest key, u8 highest key, u8 root, u8 0, u32 step0 (the
                step at the root, x 65536), u32 start, u32 stop, u32 loop
                start, u32 loop end (0: no loop)
  then the samples, int16
"""
import argparse, json, math, os, struct, sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
LAB = os.path.dirname(HERE)
ARR = os.path.join(LAB, 'arrangements')
sys.path.insert(0, ARR)
sys.path.insert(0, HERE)

RATE = 108_000_000 / 4480          # the I2S frame rate: 24,107.14 Hz
PEAK = 0.9                          # an instrument's loudest sample, of full scale

# the board's instruments: name, the bank's instrument and articulation, the
# velocity its layer must hold (the layer most notes fall in), the release in s
INSTRUMENTS = (
    ('clarinet', 'clarinet', 'sus', 85, 0.12),
    ('cello', 'cello', 'sus', 70, 0.30),
    ('female', 'female', 'sus', 80, 0.15),
    ('male', 'male', 'sus', 80, 0.15),
    ('saz', 'saz', 'sus', 70, 0.25),
    ('ud', 'ud', 'sus', 70, 0.35),
    ('def', 'def', 'sus', None, 0.80),
)
# the def keys and the velocity of the layer each keeps
DEF_KEYS = {64: 74, 35: 26, 62: 50, 54: 22}

# the parts (arranger.py's PARTS): instrument and mix level in dB against the
# lead (arrange.py's MIX; the second def 3 dB under the first)
PARTS = (('clarinet', 'clarinet', 0), ('cello', 'cello', 0), ('female', 'female', 0), ('male', 'male', 0),
         ('sazlead', 'saz', 0), ('saz', 'saz', -5), ('clar2', 'clarinet', -7), ('drone', 'cello', -15),
         ('bass', 'ud', -10), ('drums', 'def', -7), ('def2', 'def', -10))
LEAD_LEVEL = 0.55                   # the lead part's level: room for 16 voices


def pick_layer(ss, vel):
    """One take a key: of the layers that hold vel, the narrowest (a key may
    have its own layers, as the saz's second takes)."""
    out = []
    for root in sorted({s['root'] for s in ss}):
        cand = [s for s in ss if s['root'] == root and s['vel'][0] <= vel <= s['vel'][1]]
        out.append(min(cand, key=lambda s: s['vel'][1] - s['vel'][0]))
    return out


def key_ranges(roots):
    rs = sorted(set(roots))
    out = {}
    for i, r in enumerate(rs):
        lo = 0 if i == 0 else (rs[i - 1] + r) // 2 + 1
        hi = 127 if i == len(rs) - 1 else (r + rs[i + 1]) // 2
        out[r] = (lo, hi)
    return out


def resample(x, rate):
    from scipy.signal import resample as fft_resample
    n = int(round(len(x) * RATE / rate))
    return fft_resample(x, n), n / len(x) * rate      # the samples, the rate they now have


def zones_of(inst, art, vel, used, raw, small):
    """An instrument's zones: (lo, hi, root, step0, samples, loop or None), and its notes."""
    from dsp import find_loop, seam_click
    ss = [s for s in used if s['inst'] == inst and s.get('art', 'sus') == art]
    out, log = [], []
    if inst == 'def':
        pick = []
        for key, v in DEF_KEYS.items():
            cand = [s for s in ss if s['root'] == key and s['vel'][0] <= v <= s['vel'][1]]
            pick.append((key, key, cand[0]))
    else:
        layer = pick_layer(ss, vel)
        kr = key_ranges([s['root'] for s in layer])
        pick = [(kr[s['root']][0], kr[s['root']][1], s) for s in sorted(layer, key=lambda s: s['root'])]
    for lo, hi, s in pick:
        x0, rate, root, corr, (ls0, le0) = raw[s['name']]
        x, got = resample(x0.astype(np.float64) / 32768, rate)
        loop = None
        if s['loop']:
            r = got / rate
            if small:
                le = int(0.05 * got)
                ls = le // 2
                x = x[:le]
            else:
                span = (le0 - ls0) / rate
                y, ls, le, sc = find_loop(x, got, 440 * 2 ** ((root - corr / 100 - 69) / 12),
                                          max(0.0, ls0 / rate - 0.15), le0 / rate + 0.15,
                                          min_len_s=0.8 * span, max_len_s=1.2 * span)
                click_new, _ = seam_click(y, ls, le, got)
                click_old, _ = seam_click(x0.astype(np.float64), ls0, le0, rate)
                log.append((s['name'], click_old, click_new))
                x = y[:le]
            loop = (ls, le)
        elif small:
            x = x[:int(0.05 * got)]
        # the step at the root: this rate against the board's, and the tuning
        step0 = got / RATE * 2 ** (corr / 1200)
        out.append([lo, hi, root, step0, x, loop])
    return out, log


def build(small):
    from sf2 import read_samples
    used = json.load(open(os.path.join(ARR, 'lab22-sevdah.used.json')))
    raw = read_samples(os.path.join(ARR, 'lab22-sevdah.sf2'))
    insts, seams = [], []
    for name, inst, art, vel, rel in INSTRUMENTS:
        zs, log = zones_of(inst, art, vel, used, raw, small)
        seams += log
        # loudness: RMS of each zone's first second, their mean; the peak in range
        rms = np.mean([np.sqrt(np.mean(z[4][:int(RATE)] ** 2)) for z in zs])
        peak = max(np.abs(z[4]).max() for z in zs)
        g = PEAK / peak
        for z in zs:
            z[4] = np.round(z[4] * g * 32767).astype('<i2')
        insts.append(dict(name=name, zones=zs, rel=rel, rms_db=20 * math.log10(rms * g)))
    return insts, seams


def levels(insts):
    """Each part's level: its mix dB against the lead, through its instrument's
    loudness; the lead at LEAD_LEVEL for an instrument of the median loudness."""
    idx = {d['name']: k for k, d in enumerate(insts)}
    ref = sorted(d['rms_db'] for d in insts if d['name'] != 'def')[2]
    out = []
    for part, inst, db in PARTS:
        lv = LEAD_LEVEL * 10 ** ((db + ref - insts[idx[inst]]['rms_db']) / 20)
        out.append((idx[inst], max(1, min(255, int(round(256 * lv))))))   # rounded, in range
    return out


def write(insts, parts, path):
    nz = sum(len(d['zones']) for d in insts)
    head = 20 + 4 * len(parts) + 8 * len(insts) + 24 * nz
    data = (head + 511) // 512 * 256          # in samples, on a 512-byte boundary
    pos, zrec, irec, blobs = data, b'', b'', []
    z0 = 0
    for d in insts:
        fall = int(round(65535 / (d['rel'] * RATE)))      # rounded: the release's length
        irec += struct.pack('<HHHH', z0, len(d['zones']), max(1, fall), 0)
        for lo, hi, root, step0, x, loop in d['zones']:
            start, stop = pos, pos + len(x)
            ls, le = (start + loop[0], start + loop[1]) if loop else (0, 0)
            zrec += struct.pack('<BBBBIIIII', lo, hi, root, 0, int(round(step0 * 65536)), start, stop, ls, le)
            blobs.append(x.tobytes())
            pos = stop + (stop & 1)                  # each sample on a 32-bit word
            if stop & 1:
                blobs.append(b'\0\0')
        z0 += len(d['zones'])
    prec = b''.join(struct.pack('<BBH', i, lv, 0) for i, lv in parts)
    hdr = b'BANK' + struct.pack('<HHHHII', len(insts), nz, len(parts), int(RATE), data, pos - data)
    body = hdr + prec + irec + zrec
    out = body + b'\0' * (2 * data - len(body)) + b''.join(blobs)
    with open(path, 'wb') as f:
        f.write(out)
    return len(out), nz


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('out', nargs='?', default='BANK.BIN')
    ap.add_argument('--small', action='store_true', help='50 ms a sample, for the bench')
    a = ap.parse_args()
    insts, seams = build(a.small)
    parts = levels(insts)
    size, nz = write(insts, parts, a.out)
    print(f'bank2board: {a.out}, {size} bytes ({size / 2 ** 20:.2f} MB), {len(insts)} instruments, {nz} zones, '
          f'{RATE:.2f} Hz')
    for d in insts:
        secs = sum(len(z[4]) for z in d['zones']) / RATE
        print(f'  {d["name"]:9s} {len(d["zones"]):3d} zones, {secs:5.1f} s, loudness {d["rms_db"]:6.1f} dBFS')
    print('  parts: ' + ', '.join(f'{p[0]} {insts[i]["name"]} {lv}' for p, (i, lv) in zip(PARTS, parts)))
    if seams:
        worst = max(seams, key=lambda s: s[2])
        old = max(s[1] for s in seams)
        print(f'  loop seams (dsp.seam_click, 1 = no click): {len(seams)} loops, worst {worst[2]:.2f} '
              f'({worst[0]}); the sf2 at 44.1 kHz worst {old:.2f}')
    ok = size <= 6 * 2 ** 20
    print(f'bank2board: {"PASS" if ok else "FAIL"}: {"within" if ok else "over"} 6 MB')
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()
