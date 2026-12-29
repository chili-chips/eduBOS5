#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Build lab22-sevdah.sf2 from prep.py's samples.

  build.py [CACHE_DIR [OUT.sf2]] [--bouzouki] [--accordion]
      defaults: build/prep, lab22-sevdah.sf2 here; OUT.used.json beside it

Presets, bank 8 (melodic; GM numbers so a part keeps its program, CC0 = 8 picks them):
  8:105 saz (fcerim's baglama), 8:71 clarinet, 8:32 ud (hammondman, hieronyme's C2)
  8:40 violin: two layers on every key, spiccato (the attack) and vibrato sustain (looped)
  8:106 bouzouki (JustMog, 4 layers; only with --bouzouki: a candidate saz)
  8:21 accordion only with --accordion (the pad it was for is gone; it measured worse than GM)
  128:100 def kit: 64 dum, 62 tek (ajneye daf), 35 dum low (bendir), 54 jingle (tambourine)."""
import json, os, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from sf2 import SF2, tc, read

BANK = 8
KIT = (128, 100)
# inst: preset name, program, envelope / generators, loop mode
SPEC = {
    'saz':       ('Saz (baglama)', 105, dict(releaseVolEnv=tc(0.25)), 0),
    'bouzouki':  ('Bouzouki layers', 106, dict(releaseVolEnv=tc(0.25)), 0),
    'ud':        ('Ud', 32, dict(releaseVolEnv=tc(0.35)), 0),
    'clarinet':  ('Clarinet', 71, dict(attackVolEnv=tc(0.012), releaseVolEnv=tc(0.12)), 1),
    'violin':    ('Violin', 40, dict(attackVolEnv=tc(0.04), releaseVolEnv=tc(0.25)), 1),
    'accordion': ('Accordion', 21, dict(attackVolEnv=tc(0.03), releaseVolEnv=tc(0.15)), 1),
}
# the short layer of an instrument with two articulations: its own envelope, no loop
SHORT_ENV = {'violin': dict(releaseVolEnv=tc(0.2))}
DEF_EXTRA = {36: 'dumlow', 63: 'tek'}


def key_ranges(roots):
    rs = sorted(set(roots))
    out = {}
    for i, r in enumerate(rs):
        lo = 0 if i == 0 else (rs[i - 1] + r) // 2 + 1
        hi = 127 if i == len(rs) - 1 else (r + rs[i + 1]) // 2
        out[r] = (lo, hi)
    return out


def build(cache, exclude=(), bouzouki=False, only=None, accordion=True):
    man = json.load(open(os.path.join(cache, 'manifest.json')))
    sf = SF2('lab22 sevdah')
    used = []

    def load(s):
        x = np.load(os.path.join(cache, s['name'] + '.npy')).astype(np.float64)
        if s['name'] not in sf.samples:
            sf.add_sample(s['name'], x, s['rate'], s['root'], s['corr'],
                          tuple(s['loop']) if s['loop'] else None)
            used.append(s)

    for inst, (pname, prog, env, mode) in SPEC.items():
        if (inst == 'bouzouki' and not bouzouki) or (inst == 'accordion' and not accordion) \
                or (only and inst not in only):
            continue
        ss = [s for s in man if s['inst'] == inst and s['name'] not in exclude]
        zones = []
        # a layer: one articulation, one velocity range; key ranges split per layer
        for art, vel in sorted({(s.get('art', 'sus'), tuple(s['vel'])) for s in ss}):
            layer = [s for s in ss if (s.get('art', 'sus'), tuple(s['vel'])) == (art, vel)]
            kr = key_ranges([s['root'] for s in layer])
            for s in layer:
                load(s)
                if art == 'short':
                    g = dict(keyRange=kr[s['root']], velRange=vel, **SHORT_ENV[inst])
                else:
                    g = dict(keyRange=kr[s['root']], velRange=vel, **env)
                    if mode:
                        g['sampleModes'] = mode
                zones.append(dict(sample=s['name'], gens=g))
        ii = sf.add_instrument(pname, zones)
        sf.add_preset(pname, BANK, prog, ii)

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
    ap.add_argument('--accordion', action='store_true')
    a = ap.parse_args()
    cache, out = a.cache, a.out
    sf, used = build(cache, bouzouki=a.bouzouki, accordion=a.accordion)
    data = sf.bytes('Lab 22 sevdah ensemble from CC0/CC-BY Freesound samples; see CREDITS.txt')
    open(out, 'wb').write(data)
    r = read(out)
    print(f'{out}: {r["bytes"]} bytes, {r["samples"]} samples, {r["instruments"]} instruments, '
          f'{r["sample_points"]} points; presets {r["presets"]}')
    json.dump(used, open(out[:-4] + '.used.json', 'w'), indent=1)


if __name__ == '__main__':
    main()
