#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Build lab22-sevdah.sf2 from prep.py's samples.

  build.py [CACHE_DIR [OUT.sf2]] [--bouzouki]
      defaults: build/prep, lab22-sevdah.sf2 here; OUT.used.json beside it

Presets, banks 8 and 9 (melodic; GM numbers so a part keeps its program, CC0 picks the bank):
  8:105 saz (fcerim's baglama, ajaysm's G3, C4 and D4; fcerim's other takes a soft layer on 7 keys), 8:71 clarinet (D3 to A5),
  8:32 ud (hammondman, hieronyme's C2)
  8:42 cello (VSCO 2 CE cello section): two layers on every key, spiccato (the attack) and
       vibrato sustain (looped); 9:42 the held layer alone, for the drone; 10:42 and 11:42
       the same with a long release, for a note the bow leaves (the string rings on)
  8:52 female voice, 8:53 male voice (VocalSet f5, m5, the vowel a; looped)
  8:106 bouzouki (JustMog, 4 layers; only with --bouzouki: a candidate saz)
  128:100 def kit: 64 dum, 62 tek (ajneye daf), 35 dum low (bendir), 54 jingle (tambourine)."""
import json, os, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from sf2 import SF2, tc, read

BANK = 8
KIT = (128, 100)
# preset: name, (bank, program), envelope / generators, loop mode[, samples of (inst, articulations)]
SPEC = {
    'saz':       ('Saz (baglama)', (8, 105), dict(releaseVolEnv=tc(0.25)), 0),
    'bouzouki':  ('Bouzouki layers', (8, 106), dict(releaseVolEnv=tc(0.25)), 0),
    'ud':        ('Ud', (8, 32), dict(releaseVolEnv=tc(0.35)), 0),
    'clarinet':  ('Clarinet', (8, 71), dict(attackVolEnv=tc(0.012), releaseVolEnv=tc(0.12)), 1),
    'cello':     ('Cello', (8, 42), dict(attackVolEnv=tc(0.04), releaseVolEnv=tc(0.3)), 1),
    'cello-held': ('Cello held', (9, 42), dict(attackVolEnv=tc(0.15), releaseVolEnv=tc(0.4)), 1,
                   ('cello', {'sus'})),
    # the same, for a note the bow leaves: the string rings on, -20 dB in about 0.2 s, as
    # real cello notes do (0.08 to 0.26 s stopped, 0.7 to 2.4 s open); arrange.py render
    'cello-ring': ('Cello ringing', (10, 42), dict(attackVolEnv=tc(0.04), releaseVolEnv=tc(1.5)), 1,
                   ('cello', None)),
    'cello-held-ring': ('Cello held ringing', (11, 42), dict(attackVolEnv=tc(0.15), releaseVolEnv=tc(1.5)), 1,
                        ('cello', {'sus'})),
    'female':    ('Female voice (a)', (8, 52), dict(attackVolEnv=tc(0.06), releaseVolEnv=tc(0.15)), 1),
    # the male voice comes in softer, as a sung note does, not a bow's bite
    'male':      ('Male voice (a)', (8, 53), dict(attackVolEnv=tc(0.1), releaseVolEnv=tc(0.15)), 1),
}
# the short layer of an instrument with two articulations: its own envelope, no loop
SHORT_ENV = {'cello': dict(releaseVolEnv=tc(0.2)), 'cello-ring': dict(releaseVolEnv=tc(1.5))}
DEF_EXTRA = {36: 'dumlow', 63: 'tek'}


def key_ranges(roots):
    rs = sorted(set(roots))
    out = {}
    for i, r in enumerate(rs):
        lo = 0 if i == 0 else (rs[i - 1] + r) // 2 + 1
        hi = 127 if i == len(rs) - 1 else (r + rs[i + 1]) // 2
        out[r] = (lo, hi)
    return out


def build(cache, exclude=(), bouzouki=False, only=None):
    man = json.load(open(os.path.join(cache, 'manifest.json')))
    sf = SF2('lab22 sevdah')
    used = []

    def load(s):
        x = np.load(os.path.join(cache, s['name'] + '.npy')).astype(np.float64)
        if s['name'] not in sf.samples:
            sf.add_sample(s['name'], x, s['rate'], s['root'], s['corr'],
                          tuple(s['loop']) if s['loop'] else None)
            used.append(s)

    for preset, (pname, (bank, prog), env, mode, *src) in SPEC.items():
        inst, arts = src[0] if src else (preset, None)
        if (inst == 'bouzouki' and not bouzouki) or (only and inst not in only):
            continue
        ss = [s for s in man if s['inst'] == inst and s['name'] not in exclude
              and (arts is None or s.get('art', 'sus') in arts)]
        zones = []
        # an instrument with velocity layers on some keys only (prep.py gives them 'keys'):
        # key ranges from all its roots, so the layers line up
        whole = key_ranges([s['root'] for s in ss])
        # a layer: one articulation, one velocity range; key ranges split per layer
        for art, vel in sorted({(s.get('art', 'sus'), tuple(s['vel'])) for s in ss}):
            layer = [s for s in ss if (s.get('art', 'sus'), tuple(s['vel'])) == (art, vel)]
            kr = key_ranges([s['root'] for s in layer])
            for s in layer:
                load(s)
                keys = whole[s['root']] if s.get('keys') else kr[s['root']]
                if art == 'short':
                    g = dict(keyRange=keys, velRange=vel, **SHORT_ENV.get(preset, SHORT_ENV[inst]))
                else:
                    g = dict(keyRange=keys, velRange=vel, **env)
                    if mode:
                        g['sampleModes'] = mode
                zones.append(dict(sample=s['name'], gens=g))
        ii = sf.add_instrument(pname, zones)
        sf.add_preset(pname, bank, prog, ii)

    if not only or 'def' in only:
        ss = [s for s in man if s['inst'] == 'def' and s['name'] not in exclude]
        zones = []
        for s in ss:
            load(s)
            keys = [s['root']] + [k for k, v in DEF_EXTRA.items() if v in s['name']]
            for k in keys:
                g = dict(keyRange=(k, k), velRange=tuple(s['vel']), releaseVolEnv=tc(0.8))
                if k != s['root']:
                    g['overridingRootKey'] = k
                zones.append(dict(sample=s['name'], gens=g))
        ii = sf.add_instrument('Def kit', zones)
        sf.add_preset('Def kit', KIT[0], KIT[1], ii)
    return sf, used


def main():
    import argparse
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('cache', nargs='?', default=os.path.join(HERE, 'build', 'prep'))
    ap.add_argument('out', nargs='?', default=os.path.join(HERE, 'lab22-sevdah.sf2'))
    ap.add_argument('--bouzouki', action='store_true')
    a = ap.parse_args()
    cache, out = a.cache, a.out
    sf, used = build(cache, bouzouki=a.bouzouki)
    data = sf.bytes('Lab 22 sevdah ensemble from CC0/CC-BY Freesound samples; see CREDITS.txt')
    open(out, 'wb').write(data)
    r = read(out)
    print(f'{out}: {r["bytes"]} bytes, {r["samples"]} samples, {r["instruments"]} instruments, '
          f'{r["sample_points"]} points; presets {r["presets"]}')
    json.dump(used, open(out[:-4] + '.used.json', 'w'), indent=1)


if __name__ == '__main__':
    main()
