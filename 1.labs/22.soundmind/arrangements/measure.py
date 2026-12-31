#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Measure the sample bank against real recordings, and against FluidR3 GM (General MIDI).

  measure.py [CACHE_DIR [OUT_TXT]]   defaults: build (prep.py's in build/prep), measure.txt here
      the summary goes to CACHE_DIR/measure.json

Distance as in arrange.py saztest: mean |harmonic level difference| / 10 + |log decay
ratio| + |log centroid ratio| (sustained: attack time instead of decay; drums: 16 band
levels instead of harmonics). Custom renders leave the reference's own pitch out of the
SF2 (leave-one-out), so every custom note is a neighbour sample, transposed."""
import json, math, os, subprocess, sys
import numpy as np
import mido, soundfile as sf
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from dsp import env, hp, onset, HERE, BUILD
from build import build, SPEC, BANK, KIT

GM = '/usr/share/sounds/sf2/FluidR3_GM.sf2'


def feats(x, sr, f0, kind):
    x = x if x.ndim == 1 else x.mean(axis=1)
    e = np.sqrt(np.convolve(x ** 2, np.ones(480) / 480, 'same'))
    i0 = int(e.argmax()) if kind != 'sus' else onset(x, sr) + int(0.3 * sr)
    pk = e.max()
    if kind == 'sus':
        on = onset(x, sr)
        a10 = np.nonzero(e[on:] > 0.1 * pk)[0][0]
        a90 = np.nonzero(e[on:] > 0.9 * pk)[0][0]
        t = max(0.005, (a90 - a10) / sr)
    else:
        j = int(e.argmax())
        below = np.nonzero(e[j:] < pk * 0.1)[0]
        t = below[0] / sr if len(below) else len(e[j:]) / sr
    seg = x[i0 + int(.03 * sr): i0 + int(.33 * sr)]
    seg = seg * np.hanning(len(seg))
    spec = np.abs(np.fft.rfft(seg, 1 << 17))
    fr = np.fft.rfftfreq(1 << 17, 1 / sr)
    if kind == 'perc':
        edges = np.geomspace(60, 16000, 17)
        prof = np.array([20 * np.log10(np.sqrt((spec[(fr >= a) & (fr < b)] ** 2).mean()) + 1e-12)
                         for a, b in zip(edges[:-1], edges[1:])])
        prof = np.maximum(prof - prof.max(), -60)
        cen = float((spec * fr).sum() / spec.sum()) / 1000
    else:
        prof = []
        for k in range(1, 13):
            band = (fr > f0 * k * .97) & (fr < f0 * k * 1.03)
            prof.append(20 * np.log10(spec[band].max() + 1e-12) if band.any() else -120)
        prof = np.maximum(np.array(prof) - max(prof), -60)
        cen = float((spec * fr).sum() / spec.sum()) / f0
    return dict(t=t, prof=prof, cen=cen)


def dist(a, b):
    return (np.abs(a['prof'] - b['prof']).mean() / 10 + abs(math.log(a['t'] / b['t']))
            + abs(math.log(a['cen'] / b['cen'])))


def render(sf2s, bank, prog, note, vel, dur, path, drum=False):
    ch = 9 if drum else 0
    mf = mido.MidiFile(type=0, ticks_per_beat=480)
    t = mido.MidiTrack()
    t += [mido.Message('control_change', channel=ch, control=0, value=0 if drum else bank),
          mido.Message('program_change', channel=ch, program=prog),
          mido.Message('note_on', channel=ch, note=note, velocity=vel, time=10),
          mido.Message('note_off', channel=ch, note=note, velocity=0, time=int(dur * 960)),
          mido.MetaMessage('end_of_track', time=960)]
    mf.tracks.append(t)
    mf.save(path + '.mid')
    subprocess.run(['fluidsynth', '-ni', '-q', '-r', '48000', '-R', '0', '-C', '0',
                    '-o', 'audio.file.format=float', '-F', path + '.wav', *sf2s, path + '.mid'],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    x, sr = sf.read(path + '.wav')
    return x, sr


# instrument: kind, our program, GM programs, velocity, note length,
# refs (name, exclude prefix[, note length: a short-bow ref is played short]); a held
# ref is at least 0.63 s long (its spectrum: 0.33 to 0.63 s)
TESTS = {
    'saz': ('pluck', 105, [105, 104], 60, 2.0,
            [('ref-saz-sargija0', None), ('ref-saz-sargija1', None), ('ref-saz-sargija2', None),
             ('ref-saz-tambura0', None), ('ref-saz-tambura1', None),
             ('saz-55', 'saz-55'), ('saz-60', 'saz-60'), ('saz-63', 'saz-63')]),
    'bouzouki': ('pluck', 106, [], 60, 2.0, None),          # same refs as saz
    'clarinet': ('sus', 71, [71], None, 1.5,
                 [('clarinet-d4-v2', 'clarinet-d4-'), ('clarinet-e5-v1', 'clarinet-e5-'),
                  ('clarinet-a4-v3', 'clarinet-a4-')]),
    'cello': ('sus', 42, [42], None, 1.5,
              [('cello-d3-v3', 'cello-d3-'), ('cello-a3-v1', 'cello-a3-'), ('cello-e4-v3', 'cello-e4-'),
               ('cello-b2-s2', 'cello-b2-', 0.3), ('cello-f3-s1', 'cello-f3-', 0.3),
               ('cello-c4-s2', 'cello-c4-', 0.3)]),
    'female': ('sus', 52, [52], None, 1.0,
               [('female-60-p', 'female-60-'), ('female-72-f', 'female-72-'), ('female-77-f', 'female-77-')]),
    'male': ('sus', 53, [53], None, 1.0,
             [('male-48-f', 'male-48-'), ('male-60-f', 'male-60-'), ('male-65-f', 'male-65-')]),
    'ud': ('pluck', 32, [32], 70, 1.5, [('ud-a2', 'ud-a2'), ('ud-c3', 'ud-c3')]),
    'def': ('perc', None, [0], None, 0.5,
            [('ref-def-dum0', None), ('ref-def-dum1', None), ('ref-def-tek0', None), ('ref-def-tek1', None),
             ('ref-def-jingle06', None), ('ref-def-jingle09', None)]),
}
GM_NAME = {105: 'GM banjo', 104: 'GM sitar', 71: 'GM clarinet', 42: 'GM cello', 52: 'GM choir aahs',
           53: 'GM voice oohs',
           32: 'GM acoustic bass', 0: 'GM kit (conga 64/62, tambourine 54)'}


def mid_vel(s):
    lo, hi = s['vel']
    return (lo + hi) // 2 if hi < 127 else min(127, lo + 12)


def main():
    import argparse
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('cache', nargs='?', default=BUILD)
    ap.add_argument('out', nargs='?', default=os.path.join(HERE, 'measure.txt'))
    a = ap.parse_args()
    cache, out = a.cache, a.out
    man = {s['name']: s for s in json.load(open(os.path.join(cache, 'prep', 'manifest.json')))}
    tmp = os.path.join(cache, 'm')
    os.makedirs(tmp, exist_ok=True)
    lines, summary = [], {}
    for inst, (kind, prog, gms, vel, dur, refs) in TESTS.items():
        if refs is None:
            refs = TESTS['saz'][5]
        rows = {'custom': []}
        for g in gms:
            rows[GM_NAME[g]] = []
        for ref in refs:
            rname, excl = ref[:2]
            rdur = ref[2] if len(ref) > 2 else dur
            r = man[rname]
            x = np.load(os.path.join(cache, 'prep', rname + '.npy')).astype(np.float64)
            note = r['root']
            f0 = 440 * 2 ** ((note - r['corr'] / 100 - 69) / 12)
            fr = feats(x, r['rate'], f0, kind)
            v = vel or mid_vel(r)
            if kind == 'perc':
                v = {64: 74, 62: 54, 54: 25}[note]
            ex = {n for n in man if excl and n.startswith(excl)}
            sfp = os.path.join(tmp, f'loo-{inst}.sf2')
            sfo, _ = build(os.path.join(cache, 'prep'), exclude=ex, bouzouki=inst == 'bouzouki',
                           only={'def' if kind == 'perc' else inst})
            open(sfp, 'wb').write(sfo.bytes())
            if kind == 'perc':
                y, sr = render([sfp], KIT[0], KIT[1], note, v, dur, os.path.join(tmp, 'c'), drum=True)
            else:
                y, sr = render([sfp], BANK, prog, note, v, rdur, os.path.join(tmp, 'c'))
            fc = feats(y, sr, 440 * 2 ** ((note - 69) / 12), kind)
            d = dist(fc, fr)
            rows['custom'].append(d)
            msg = [f'{inst:9s} ref {rname:18s} note {note} vel {v}: real t {fr["t"]:.3f} cen {fr["cen"]:.2f}; '
                   f'custom t {fc["t"]:.3f} cen {fc["cen"]:.2f} d {d:.2f}']
            for g in gms:
                if kind == 'perc':
                    y, sr = render([GM], 128, 0, note, v, dur, os.path.join(tmp, 'g'), drum=True)
                else:
                    y, sr = render([GM], 0, g, note, v, rdur, os.path.join(tmp, 'g'))
                fg = feats(y, sr, 440 * 2 ** ((note - 69) / 12), kind)
                dg = dist(fg, fr)
                rows[GM_NAME[g]].append(dg)
                msg.append(f'{GM_NAME[g]} t {fg["t"]:.3f} cen {fg["cen"]:.2f} d {dg:.2f}')
            lines.append('; '.join(msg))
            print(lines[-1], flush=True)
        summary[inst] = {k: float(np.mean(v)) for k, v in rows.items()}
        lines.append(f'== {inst}: mean distance ' + ', '.join(f'{k} {v:.2f}' for k, v in summary[inst].items()))
        print(lines[-1], flush=True)

    # loop seams: each looped sample at its own root key, held 4 s, dry
    full, _ = build(os.path.join(cache, 'prep'))
    sfp = os.path.join(tmp, 'full.sf2')
    open(sfp, 'wb').write(full.bytes())
    worst = []
    for inst in ('clarinet', 'cello', 'female', 'male'):
        bank, prog = SPEC[inst][1]
        for s in [m for m in man.values() if m['inst'] == inst and m['loop']]:
            v = mid_vel(s)
            y, sr = render([sfp], bank, prog, s['root'], v, 4.0, os.path.join(tmp, 'l'))
            y = y.mean(axis=1)
            h = np.abs(hp(y, sr, 6000))
            on = int(10 / 480 * 0.5 * sr)                     # note-on at tick 10, 120 bpm
            ls, le = s['loop']
            ratio = sr / s['rate'] * 2 ** (s['corr'] / 1200)       # output samples per sample point
            seam0 = on + le * ratio
            per = (le - ls) * ratio
            w = int(0.003 * sr)                                 # FluidSynth starts notes on 64-sample blocks
            rs = []
            k = 0
            while seam0 + k * per < on + 3.9 * sr:
                c = int(seam0 + k * per)
                near = h[c - w:c + w].max()
                a, b = int(c - 0.6 * per), int(c - 2 * w)
                if b - a > 100:
                    rs.append(near / (np.percentile(h[a:b], 99.5) + 1e-12))
                k += 1
            worst.append((max(rs) if rs else 0, s['name'], len(rs)))
    worst.sort(reverse=True)
    lines.append('== loop seams (hp > 6 kHz peak at the seam / its 99.5th percentile between seams; '
                 '1 = no click): ' + ', '.join(f'{n} {r:.2f} ({k} seams)' for r, n, k in worst[:6])
                 + f'; all {len(worst)} looped samples <= {worst[0][0]:.2f}')
    print(lines[-1])
    with open(out, 'w') as f:
        f.write('\n'.join(lines) + '\n')
    json.dump(summary, open(os.path.join(cache, 'measure.json'), 'w'), indent=1)


if __name__ == '__main__':
    main()
