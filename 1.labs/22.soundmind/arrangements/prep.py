#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Cut, tune, trim and loop lab 22's instrument samples for the SF2.

  prep.py [CACHE_DIR]    -> CACHE_DIR/*.npy + manifest.json (default build/prep)

Reads the original recordings in ../0.data (WAV, MP3, Ogg: not in git).
Every sample: source file, Freesound id, author, licence, preset, root key, pitch
correction, velocity layer, loop points (sustained only)."""
import json, math, os, re, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from dsp import *

AUTHOR = {'fcerim': ('fcerim', 'CC0 1.0'), 'justmog': ('JustMog', 'CC0 1.0'),
          'sgossner': ('sgossner (VSCO 2 CE)', 'CC0 1.0'), 'phonosupf': ('PhonosUPF', 'CC0 1.0'),
          'hammondman': ('hammondman', 'CC0 1.0'), 'ajneye': ('ajneye', 'CC0 1.0'),
          'barisbozkurt': ('barisbozkurt (Eren Ergen, CompMusic)', 'CC0 1.0'),
          'pjcohen': ('pjcohen', 'CC BY 4.0'), 'hieronyme': ('hieronyme', 'CC BY 4.0'),
          'tomlija': ('Tomlija, played by Boris Todorovic', 'CC BY 3.0'),
          'miles-thompson': ('Miles_Thompson', 'CC0 1.0')}


def src_info(path):
    b = os.path.basename(path)
    m = re.match(r'(\d+)__([^_]+)__(.*)\.\w+$', b)
    fid, user, name = m.group(1), m.group(2), m.group(3)
    au, lic = AUTHOR[user]
    return dict(file=os.path.relpath(path, DATA), id=int(fid), user=user, author=au,
                licence=lic, title=name, url=f'https://freesound.org/s/{fid}/')


def find(pat):
    import glob
    g = sorted(glob.glob(os.path.join(DATA, pat)))
    assert len(g) == 1, (pat, g)
    return g[0]


OUT = []
UD_C2 = 18.094          # s: the pluck in hieronyme's ud tuning
VN_SKIP_DB = 10         # dB: where the violin sustain starts, below its steady level


def put(cache, inst, tag, x, sr, src, root=None, corr=0, vel=(0, 127), loop=None, keys=None,
        ref=False, t=None, note='', art='sus'):
    name = f'{inst}-{tag}'
    np.save(os.path.join(cache, name + '.npy'), x.astype(np.float32))
    OUT.append(dict(name=name, inst=inst, rate=sr, root=root, corr=corr, vel=list(vel),
                    loop=loop, keys=keys, ref=ref, cut=t, len=len(x) / sr, note=note, art=art, **src))


def tune(f0, at=None):
    """Root key and pitch correction; at: a given root (a sample between two keys, or
    the key its name gives). A pitch found an octave off is folded to at's octave."""
    m = midi_of(f0)
    if at is not None:
        m -= 12 * round((m - at) / 12)
    r = int(round(m)) if at is None else at
    return r, int(round(-(m - r) * 100))


def norm(x, target_db, how='peak', sr=44100):
    if how == 'peak':
        lv = np.abs(x).max()
    elif how == 'rms_peak':               # a short note: its loudest 50 ms
        lv = env(x, sr, 50).max()
    else:                                 # steady RMS, 50 ms frames, the loud half
        e = env(x, sr, 50)
        lv = np.percentile(e, 75)
    return x * (10 ** (target_db / 20) / (lv + 1e-12))


def plucked(cache, inst, tag, path, t0=None, t1=None, vel=(0, 127), max_s=2.5, f0_win=(0.05, 0.8),
            ref=False, lvl=-1.0, floor_db=-60, fade_ms=80, keep_root=None, at=None, art='sus', how='peak'):
    x, sr = load(path, t0, t1)
    x = trim(x, sr, floor_db=floor_db, fade_ms=fade_ms, max_s=max_s)
    if keep_root is None:
        f0, sd = stable_f0(x, sr, *f0_win)
        root, corr = tune(f0, at)
    else:
        root, corr, sd = keep_root, 0, 0
    x = norm(x, lvl, how, sr)
    put(cache, inst, tag, x, sr, src_info(path), root, corr, vel, ref=ref,
        t=[t0, t1], note=f'f0 sd {sd:.1f} c' if keep_root is None else '', art=art)
    return root, corr


def sustained(cache, inst, tag, path, t0=None, t1=None, vel=(0, 127), lo=0.5, hi=2.6, minl=0.5,
              maxl=1.6, ref=False, lvl=-14.0, xf_ms=50, skip_db=None, at=None):
    """skip_db: start where the swell is skip_db below the steady level (a short
    layer plays the attack), with a 15 ms fade in."""
    x, sr = load(path, t0, t1)
    i0 = onset(x, sr)
    x = x[i0:]
    if skip_db is not None:
        e = env(x, sr, 20)
        steady = np.percentile(e[int(lo * sr):int(min(hi, len(x) / sr) * sr)], 75)
        i = int(np.nonzero(e > steady * 10 ** (-skip_db / 20))[0][0])
        x = x[i:].copy()
        nf = int(0.015 * sr)
        x[:nf] *= np.sin(np.linspace(0, np.pi / 2, nf)) ** 2
    f0, sd = stable_f0(x, sr, lo, min(hi, len(x) / sr))
    root, corr = tune(f0, at)
    hi = min(hi, len(x) / sr - 0.05)
    y, ls, le, sc = find_loop(x, sr, f0, lo, hi, minl, maxl, xf_ms)
    click, jump = seam_click(y, ls, le, sr)
    y = norm(y, lvl, 'rms', sr)
    put(cache, inst, tag, y, sr, src_info(path), root, corr, vel, loop=[ls, le], ref=ref,
        t=[t0, t1], note=f'f0 sd {sd:.1f} c, loop {ls / sr:.3f}-{le / sr:.3f} s score {sc:.3f} '
                         f'seam hp-peak/p99.5 {click:.2f} jump {jump:.2f}')
    return root, corr, click


def main():
    import argparse
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('cache', nargs='?', default=os.path.join(BUILD, 'prep'))
    cache = ap.parse_args().cache
    os.makedirs(cache, exist_ok=True)

    # ---- saz: fcerim's bagl ama notes, one per semitone, closest to 12-TET
    best = {}
    allf = []
    import glob
    for f in sorted(glob.glob(os.path.join(DATA, 'saz/*fcerim*.mp3'))):
        x, sr = load(f)
        f0, sd = stable_f0(trim(x, sr), sr, 0.05, 0.8)
        m = midi_of(f0)
        allf.append((f, m))
        r = int(round(m))
        dev = abs(m - r)
        if dev > 0.3:
            continue
        lv = env(x, sr, 20).max()
        if r not in best or dev < best[r][1]:
            best[r] = (f, dev, lv)
    for r, (f, dev, lv) in sorted(best.items()):
        plucked(cache, 'saz', f'{r}', f, max_s=2.2)
    # a key with no 12-TET note: the closest koma note (fcerim's "2", "3" names), tuned to it
    used = {f for f, _, _ in best.values()}
    for r in range(min(best), max(best) + 1):
        if r in best:
            continue
        near = [(abs(m - r), f) for f, m in allf if f not in used and abs(m - r) < 0.6]
        if near:
            plucked(cache, 'saz', f'{r}', min(near)[1], max_s=2.2, at=r)
    # held-out saz references (measurement only): Tomlija's sargija and tambura notes
    sarg = find('saz/110334*.flac')
    tamb = find('saz/110333*.flac')
    for k, t in enumerate((46.02, 69.21, 77.89)):
        plucked(cache, 'ref-saz', f'sargija{k}', sarg, t - 0.03, t + 1.2, max_s=1.2, ref=True)
    for k, t in enumerate((44.10, 152.92)):
        plucked(cache, 'ref-saz', f'tambura{k}', tamb, t - 0.03, t + 1.1, max_s=1.1, ref=True)

    # ---- bouzouki (JustMog), pick only, 4 layers: a candidate saz to compare
    layers = [('soft', (0, 44)), ('mid-soft', (45, 52)), ('mid-hard', (53, 60)), ('hard', (61, 127))]
    for note in ('g-open', 'd-open', 'g-octave', 'a-open', 'd-octave', 'e-open', 'a-octave', 'e-octave'):
        for lname, vr in layers:
            try:
                f = find(f'saz/*justmog__{note}-pick-{lname}.wav')
            except AssertionError:
                continue
            plucked(cache, 'bouzouki', f'{note}-{lname}', f, vel=vr, max_s=3.0,
                    lvl=-1.0 - {'soft': 6, 'mid-soft': 4, 'mid-hard': 2, 'hard': 0}[lname])

    # ---- ud (hammondman): first pluck of each
    plucked(cache, 'ud', 'g2', find('ud/172682*.wav'), None, None, max_s=1.5)
    plucked(cache, 'ud', 'a2', find('ud/172683*.wav'), 0.0, 0.50, max_s=0.5, fade_ms=60)
    plucked(cache, 'ud', 'c3', find('ud/172684*.wav'), 0.0, 0.81, max_s=0.8, fade_ms=60)
    # C2 from hieronyme's ud tuning (Freesound preview, Ogg): one pluck, before the next one
    plucked(cache, 'ud', 'c2', find('ud/162410*.ogg'), UD_C2, UD_C2 + 0.98, max_s=0.98, fade_ms=60)

    # ---- clarinet (sgossner VSCO 2): 7 notes x 3 layers; v1 soft .. v3 loud
    cl = {'a3': 58, 'd4': 62, 'e4': 65, 'a4': 70, 'd5': 74, 'e5': 77, 'a5': 82}
    for tagn in cl:
        for v, vr, lv in ((1, (0, 76), -17), (2, (77, 92), -15), (3, (93, 127), -13)):
            f = find(f'clarinet/*clarinet-long-sustain-{tagn}-*_v{v}_rr1_sumwav.wav')
            sustained(cache, 'clarinet', f'{tagn}-v{v}', f, vel=vr, lo=0.6, hi=2.8, minl=0.6, maxl=1.6, lvl=lv)

    # ---- violin (sgossner VSCO 2): two layers that sound together on every note.
    # Spiccato (short bow) speaks at once; the vibrato sustain, its slow swell cut
    # off, carries a held note. p/f and v1/v2 split at velocity 85; a short bow
    # is as loud as the held note of its layer (its loudest 50 ms, RMS).
    # tag (true pitch): sustain file name
    vn = {'a3': 'a3', 'c4': 'c4', 'e4': 'e4', 'g4': 'f4', 'a4': 'a4', 'c5': 'c5', 'e5': 'e5',
          'g5': 'f5', 'a5': 'a5'}
    for tagn, fn in vn.items():
        for dyn, vr, lv in (('p', (0, 84), -16), ('f', (85, 127), -13)):
            f = find(f'violin/*solo-violin-vibrato-sustain-{fn}-*_{dyn}wav.wav')
            sustained(cache, 'violin', f'{tagn}-{dyn}', f, vel=vr, lo=0.7, hi=3.6, minl=1.0, maxl=2.4,
                      lvl=lv, xf_ms=80, skip_db=VN_SKIP_DB)
            if f'{tagn}-{dyn}' in ('c5-p', 'e4-f', 'g5-p'):       # measurement only: the whole note
                sustained(cache, 'ref-violin', f'{tagn}-{dyn}', f, vel=vr, lo=0.7, hi=3.6, minl=1.0,
                          maxl=2.4, lvl=lv, xf_ms=80, ref=True)
    # tag (true pitch): spiccato file name (VSCO names it an octave low)
    sp = {'g3': 'g2', 'a3': 'a2', 'c4': 'c3', 'e4': 'e3', 'g4': 'g3', 'a4': 'a3', 'c5': 'c4',
          'e5': 'e4', 'g5': 'g4', 'a5': 'a4', 'c6': 'c5'}
    for tagn, fn in sp.items():
        for v, vr, lv in ((1, (0, 84), -16), (2, (85, 127), -13)):
            f = find(f'violin/*solo-violin-spiccato-*-llvln_spic_{fn}_v{v}_rr1wav.wav')
            plucked(cache, 'violin', f'{tagn}-s{v}', f, vel=vr, max_s=1.2, f0_win=(0.03, 0.4),
                    lvl=lv, floor_db=-50, fade_ms=120, art='short', how='rms_peak')

    # ---- accordion (Miles_Thompson's Cellini): one note a key, F2 to A5, each looped.
    # The notes are short (0.75 to 1.8 s), so the loop sits in the steady middle.
    # The root comes from the name ("g2b" = Gb2); the pitch found must agree.
    pat = 'accordion/*__miles-thompson__accordion-keyboard-octave-*.ogg'
    for f in sorted(glob.glob(os.path.join(DATA, pat))):
        nm = re.search(r'octave-([a-g])(\d)(b?)\.ogg$', f)
        key = 12 * (int(nm.group(2)) + 1) + 'c d ef g a b'.index(nm.group(1)) - (nm.group(3) == 'b')
        dur = sf.info(f).duration
        root, corr, _ = sustained(cache, 'accordion', f'{key}', f, lo=0.12, hi=dur - 0.15, minl=0.25,
                                  maxl=0.8, lvl=-14, xf_ms=40, at=key)
        assert abs(corr) < 50, (f, corr)
    # accordion references (not in the SF2): PhonosUPF's accordion, another instrument
    for tagn, pat, a, b in (('61', 'accordion/484693*.wav', 1.55, 2.95), ('75', 'accordion/485615*.wav', 2.0, 4.0),
                            ('54b', 'accordion/485688*.wav', 6.7, 8.05)):
        sustained(cache, 'ref-accordion', tagn, find(pat), a, b, lo=0.25, hi=b - a - 0.1, minl=0.3,
                  maxl=1.0, ref=True)

    # ---- def kit: ajneye's daf (dum, tek, two layers each), bendir dum low, pjcohen tambourine
    daf = find('def/17884*.wav')
    for tag, t, key, vr in (('dum-soft', 6.411, 64, (0, 75)), ('dum-hard', 10.722, 64, (76, 127)),
                            ('tek-soft', 1.736, 62, (0, 47)), ('tek-hard', 5.958, 62, (48, 127))):
        plucked(cache, 'def', tag, daf, t - 0.004, t + 0.40, vel=vr, max_s=0.40, keep_root=key,
                floor_db=-50, fade_ms=60, lvl=-1 - (3 if 'soft' in tag else 0))
    for tag, t, key in (('dum0', 0.072, 64), ('dum1', 3.408, 64), ('tek0', 0.688, 62), ('tek1', 10.313, 62)):
        plucked(cache, 'ref-def', tag, daf, t - 0.004, t + 0.40, max_s=0.40, keep_root=key, floor_db=-50,
                fade_ms=60, ref=True)
    plucked(cache, 'def', 'dumlow', find('def/140291*.wav'), 0.150, 0.70, max_s=0.55, keep_root=35,
            floor_db=-50, fade_ms=80)
    for k, (h, vr) in enumerate((('02', (0, 15)), ('04', (16, 20)), ('07', (21, 27)), ('10', (28, 127)))):
        f = find(f'def/*tambourine_hit_{h}.wav')
        plucked(cache, 'def', f'jingle{h}', f, vel=vr, max_s=1.2, keep_root=54, floor_db=-50,
                fade_ms=150, lvl=-1 - 2 * (3 - k))
    for h in ('06', '09'):
        plucked(cache, 'ref-def', f'jingle{h}', find(f'def/*tambourine_hit_{h}.wav'), max_s=1.2,
                keep_root=54, floor_db=-50, fade_ms=150, ref=True)

    with open(os.path.join(cache, 'manifest.json'), 'w') as f:
        json.dump(OUT, f, indent=1)
    for s in OUT:
        print(f'{s["name"]:22s} root {s["root"]} {s["corr"]:+4d}c vel {s["vel"]} {s["len"]:.2f}s '
              f'{s["note"]}  [{s["id"]} {s["user"]}]')


if __name__ == '__main__':
    main()
