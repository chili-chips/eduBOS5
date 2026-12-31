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
          'miles-thompson': ('Miles_Thompson', 'CC0 1.0'), 'ajaysm': ('ajaysm (CompMusic)', 'CC BY 4.0')}


VOCALSET = ('VocalSet (Wilkins, Seetharaman, Wahl, Pardo, ISMIR 2018)', 'CC BY 4.0',
            'https://zenodo.org/records/1203819')
VSCO_CELLO = 'https://github.com/sgossner/VSCO-2-CE/blob/master/Strings/Cello%20Section/'


def src_info(path):
    b = os.path.basename(path)
    name = os.path.splitext(b)[0]
    if re.match(r'[fm]5_', b):                       # VocalSet: <singer>_<exercise>_<style>_<vowel>
        au, lic, url = VOCALSET
        return dict(file=os.path.relpath(path, DATA), id=0, user='vocalset', author=au, licence=lic,
                    title=name, url=url)
    if os.path.basename(os.path.dirname(path)) == 'cello':   # VSCO 2 CE on GitHub: susvib_*, spic_*
        return dict(file=os.path.relpath(path, DATA), id=0, user='sgossner', author='sgossner (VSCO 2 CE)',
                    licence='CC0 1.0', title='Cello Section ' + name,
                    url=VSCO_CELLO + name.split('_')[0] + '/' + b)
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
RESING_HEAD, RESING_S = 0.08, 1.2   # s: a male note's head as sung, then sung again (the board's 6 MB)
UD_C2 = 18.094          # s: the pluck in hieronyme's ud tuning
SAZ_SPLIT = 60          # velocity: a saz key's second take up to here, the first above
SAZ_SECOND = ((55, 7.50, 8.11), (60, 9.93, 12.06), (62, 0.79, 1.36))   # key, cut (s) in ajaysm's scale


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


def sung_notes(path, fmin, fmax, min_s=0.25):
    """The steady notes of a sung scale or long tone: [(t0, t1, midi)], the glides between
    them cut off. fmin..fmax: the singer's range, so YIN finds no octave above or below."""
    x, sr = load(path)
    hop, win = 256, 2048
    tr = f0_track(x, sr, win=win, hop=hop, fmin=fmin, fmax=fmax, thr=0.2)
    e = env(x, sr, 20)[win // 2::hop][:len(tr)]
    ok = (tr[:, 0] > 0) & (tr[:, 1] < 0.25) & (e > e.max() * 10 ** (-30 / 20))
    m = np.full(len(tr), np.nan)
    m[ok] = 69 + 12 * np.log2(tr[ok, 0] / 440)
    sm = np.array([np.nan if np.isnan(m[i]) else np.nanmedian(m[max(0, i - 3):i + 4])
                   for i in range(len(m))])               # a 7-frame median: one bad frame is no break
    out, i = [], 0
    while i < len(sm):
        if np.isnan(sm[i]):
            i += 1
            continue
        j = i              # a note: each frame within 15 cents of the last, 50 of the note's median
        while (j + 1 < len(sm) and not np.isnan(sm[j + 1]) and abs(sm[j + 1] - sm[j]) < 0.15
               and abs(sm[j + 1] - np.median(sm[i:j + 1])) < 0.5):
            j += 1
        t0, t1 = (i * hop + win // 2) / sr, (j * hop + win // 2) / sr
        if t1 - t0 >= min_s:
            out.append((t0, t1, float(np.median(sm[i:j + 1]))))
        i = j + 1
    return out


def sung(cache, inst, layer, files, fmin, fmax, vel, lvl, resing=False):
    """A singer's notes on one vowel, one sample a key: every steady note of the scales and
    long tones, a 20 ms fade in, a loop in its middle; a key takes its steadiest loop (pitch
    spread under 15 cents), then the longest, of those within 40 cents of it. The key and its
    tuning: the pitch a 1.5 s note holds. files: (path, own layer); a take of the
    other layer only fills a key this layer has none of. resing: the take's steady part
    sung again for RESING_S (dsp.sung_sustain), the loop 0.8 to 1 s of it."""
    takes = {}
    for f, own in files:
        for t0, t1, m in sung_notes(f, fmin, fmax):
            x, sr = load(f, t0, min(t1, t0 + 2.0))
            nf = int(0.02 * sr)
            x[:nf] *= np.sin(np.linspace(0, np.pi / 2, nf)) ** 2
            dur = len(x) / sr
            f0, fsd = stable_f0(x, sr, 0.03, dur - 0.02)
            if not f0:
                continue
            lo = 0.06 if dur < 1 else 0.3
            y, ls, le, sc = find_loop(x, sr, f0, lo, dur - 0.03, 0.12, min(1.0, dur - lo - 0.06), 25)
            lf0, lsd = stable_f0(y, sr, ls / sr, le / sr)
            af0 = stable_f0(y, sr, 0.03, ls / sr)[0] if ls / sr > 0.1 else lf0
            if not (lf0 > 0 and af0 > 0):                       # no pitch (0, or NaN)
                continue
            # the pitch a 1.5 s note holds: the part before the loop, then the loop
            wa = ls / sr
            hf0 = 2 ** ((wa * math.log2(af0) + max(0, 1.5 - wa) * math.log2(lf0)) / max(1.5, wa))
            k = int(round(midi_of(hf0)))
            # in the singer's range, and within 40 cents of a key (a glide between two is not)
            if not midi_of(fmin) <= k <= midi_of(fmax) or abs(midi_of(hf0) - k) > 0.4:
                continue
            rank = (own, lsd < 15, dur)
            if k not in takes or rank > takes[k][0]:
                takes[k] = (rank, f, t0, dur, y, sr, ls, le, sc, f0, fsd, hf0, lf0, lsd, x)
    for k, (_, f, t0, dur, y, sr, ls, le, sc, f0, fsd, hf0, lf0, lsd, x) in sorted(takes.items()):
        z = sung_sustain(x, sr, hf0, RESING_HEAD, RESING_S, fmin, fmax, k) if resing else None
        if z is not None:
            y, ls, le, sc = find_loop(z, sr, hf0, RESING_HEAD + 0.3, len(z) / sr - 0.03, 0.8, 1.0, 25)
            lf0, lsd = stable_f0(y, sr, ls / sr, le / sr)
        root, corr = tune(hf0, k)
        click, jump = seam_click(y, ls, le, sr)
        y = norm(y, lvl, 'rms', sr)
        put(cache, inst, f'{k}-{layer}', y, sr, src_info(f), root, corr, vel, loop=[ls, le],
            t=[round(t0, 3), round(t0 + dur, 3)],
            note=f'f0 sd {fsd:.1f} c, loop {1200 * math.log2(lf0 / hf0):+.0f} c off the note, loop '
                 f'{ls / sr:.3f}-{le / sr:.3f} s sd {lsd:.1f} c score {sc:.3f} seam hp-peak/p99.5 '
                 f'{click:.2f} jump {jump:.2f}')


def cello_sus(cache, tag, path, vel, lvl, true):
    """A held cello note (VSCO's section, bowed with vibrato): its slow swell cut off where
    it is 6 dB below the note's loudest (the short bow plays the attack), a 15 ms fade in."""
    x, sr = load(path)
    x = x[onset(x, sr):]
    e = env(x, sr, 100)
    pk = e[:int(min(9, len(x) / sr - 1) * sr)].max()
    i = int(np.nonzero(e > pk * 10 ** (-6 / 20))[0][0])
    x = x[i:].copy()
    nf = int(0.015 * sr)
    x[:nf] *= np.sin(np.linspace(0, np.pi / 2, nf)) ** 2
    hi = min(3.6, len(x) / sr - 0.05)
    f0, sd = stable_f0(x, sr, 0.3, hi)
    root, corr = tune(f0, true)
    y, ls, le, sc = find_loop(x, sr, f0, 0.4, hi, 1.0, 2.4, 80)
    click, jump = seam_click(y, ls, le, sr)
    y = norm(y, lvl, 'rms', sr)
    put(cache, 'cello', tag, y, sr, src_info(path), root, corr, vel, loop=[ls, le], t=[round(i / sr, 3), None],
        note=f'f0 sd {sd:.1f} c, loop {ls / sr:.3f}-{le / sr:.3f} s score {sc:.3f} '
             f'seam hp-peak/p99.5 {click:.2f} jump {jump:.2f}')


def vsco_key(name):
    """VSCO names a cello note an octave low: C3 is middle C (MIDI 60)."""
    return 12 * (int(name[1]) + 2) + 'C D EF G A B'.index(name[0])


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
            used.add(min(near)[1])
    # a second take of a key (fcerim's "h" names, the same pitch): the soft layer, so a
    # tremolo's weaker strokes alternate between two recordings
    twin = {}
    for f, m in allf:
        r = int(round(m))
        if f not in used and r in best and abs(m - r) <= 0.3 and r not in twin:
            twin[r] = f
    for r, f in sorted(twin.items()):
        plucked(cache, 'saz', f'{r}b', f, max_s=2.2, at=r)
    # a second player (ajaysm's Hüseyni scale): its G3, C4 and D4 (a koma flat, tuned up)
    # measure closer to the real players than fcerim's first takes, so they play the loud
    # layer; fcerim's second take, or his only one (G3), the soft layer; the others stay
    # as references
    hus = find('saz/194638*.ogg')
    for r, t0, t1 in SAZ_SECOND:
        old = next(s for s in OUT if s['name'] == f'saz-{r}')
        if r in twin:
            old['inst'], old['ref'] = 'ref-saz', True
        else:
            old['vel'] = [0, SAZ_SPLIT]
        plucked(cache, 'saz', f'{r}a', hus, t0, t1, max_s=2.2, at=r, vel=(SAZ_SPLIT + 1, 127))
    # every saz zone: its key range (between its neighbours), and with a twin a velocity split
    roots = sorted({s['root'] for s in OUT if s['inst'] == 'saz'})
    for s in OUT:
        if s['inst'] != 'saz':
            continue
        i = roots.index(s['root'])
        lo = 0 if i == 0 else (roots[i - 1] + s['root']) // 2 + 1
        hi = 127 if i == len(roots) - 1 else (s['root'] + roots[i + 1]) // 2
        s['keys'] = [lo, hi]
        if s['root'] in twin:
            s['vel'] = [0, SAZ_SPLIT] if s['name'].endswith('b') else [SAZ_SPLIT + 1, 127]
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

    # ---- clarinet (sgossner VSCO 2): 9 notes x 3 layers, D3 to A5; v1 soft .. v3 loud.
    # Long loops (1 to 3 s, from the first 5 s): a held note keeps the recording's own
    # slow changes in colour, as a short loop does not
    for tagn in ('d3', 'e3', 'a3', 'd4', 'e4', 'a4', 'd5', 'e5', 'a5'):
        for v, vr, lv in ((1, (0, 76), -17), (2, (77, 92), -15), (3, (93, 127), -13)):
            f = find(f'clarinet/*clarinet-long-sustain-{tagn}-*_v{v}_rr1_sumwav.wav')
            sustained(cache, 'clarinet', f'{tagn}-v{v}', f, vel=vr, lo=0.6, hi=5.0, minl=1.0, maxl=3.0, lvl=lv)

    # ---- cello (sgossner VSCO 2, cello section): E2 to B4, a note every 3 or 4 semitones.
    # Two layers sound together on every note, as a bowed lead needs: the short bow
    # (spiccato) speaks at once, the held note (vibrato sustain, its swell cut off)
    # carries it. Soft and loud split at velocity 85. The drone plays the held layer only.
    for k in ('E1', 'G1', 'B1', 'D2', 'F2', 'A2', 'C3', 'E3', 'G3', 'B3'):
        true = vsco_key(k)
        tag = f'{k[0].lower()}{int(k[1]) + 1}'
        for v, vr, lv in ((1, (0, 84), -16), (3, (85, 127), -13)):
            cello_sus(cache, f'{tag}-v{v}', find(f'cello/susvib_{k}_v{v}_1.wav'), vr, lv, true)
        for v, vr, lv in ((1, (0, 84), -16), (2, (85, 127), -13)):
            plucked(cache, 'cello', f'{tag}-s{v}', find(f'cello/spic_{k}_v{v}_RR1.wav'), vel=vr, max_s=1.2,
                    f0_win=(0.03, 0.4), lvl=lv, floor_db=-50, fade_ms=120, at=true, art='short',
                    how='rms_peak')

    # ---- voices (VocalSet): f5 (mezzo-soprano) on the vowel a, m5 (baritone) on u (darker,
    # closer to real male singing than his a: README), from their slow scales in C and F and
    # their long tones (3 keys): a sample on every note found; scales piano and long tones pp
    # the soft layer, scales forte and straight long tones the loud; a key one layer has no
    # take of borrows the other layer's. The male notes are sung again, 1.3 s long (README)
    for who, inst, fmin, fmax, vowel in (('f5', 'female', 190, 900, 'a'), ('m5', 'male', 90, 430, 'u')):
        take = {'p': ['scales_c_slow_piano', 'scales_f_slow_piano', 'long_pp'],
                'f': ['scales_c_slow_forte', 'scales_f_slow_forte', 'long_straight']}
        for layer, other, vr, lv in (('p', 'f', (0, 84), -16), ('f', 'p', (85, 127), -13)):
            files = [(find(f'voice/{who}_{t}_{vowel}.wav'), own) for own, ly in ((True, layer), (False, other))
                     for t in take[ly]]
            sung(cache, inst, layer, files, fmin, fmax, vr, lv, resing=inst == 'male')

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
