#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Write CREDITS.txt: author, Freesound id and licence of every sample in lab22-sevdah.sf2.

  credits.py [MANIFEST [USED]]   defaults: build/prep/manifest.json (prep.py), lab22-sevdah.used.json"""
import argparse, collections, json, os

HERE = os.path.dirname(os.path.abspath(__file__))
ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument('manifest', nargs='?', default=os.path.join(HERE, 'build', 'prep', 'manifest.json'))
ap.add_argument('used', nargs='?', default=os.path.join(HERE, 'lab22-sevdah.used.json'))
a = ap.parse_args()
u = json.load(open(a.used))
m = {s['name']: s for s in json.load(open(a.manifest))}
refs = [s for s in m.values() if s['ref']]
L = ['lab22-sevdah.sf2: samples and their sources', '',
     'Every sample is from Freesound; licence as given on its page. CC0 needs no credit (given anyway);',
     'CC BY needs the attribution below, which goes with the SF2 and any recording made with it.', '']
by = collections.OrderedDict()
for s in u:
    by.setdefault((s['author'], s['licence'], s['id'], s['title'], s['url']), []).append(s['name'])
for inst in ('saz', 'clarinet', 'violin', 'accordion', 'ud', 'def'):
    L.append(f'== {inst}')
    for (au, lic, fid, title, url), names in by.items():
        if any(n.startswith(inst + '-') for n in names):
            L.append(f'  {fid:6d}  {title:58s} {au}; {lic}; {url}; as {", ".join(names)}')
    L.append('')
L += ['== cello drone (not in the SF2)', '',
      '  FluidR3_GM.sf2, GM program 43 (Cello), by Frank Wen; MIT licence; Debian/Ubuntu package fluid-soundfont-gm.',
      '']
L += ['== CC BY attribution text', '']
for (au, lic, fid, title, url), names in by.items():
    if 'BY' in lic:
        ver = lic.split()[-1]
        L.append(f'  "{title}" by {au.split(",")[0]}, {url}, licensed under {lic} (https://creativecommons.org/licenses/by/{ver}/); cut and level-matched.')
L += ['', '== Used for measurement only (not in the SF2)']
seen = set()
for s in refs:
    if s['id'] not in seen:
        seen.add(s['id'])
        L.append(f'  {s["id"]:6d}  {s["title"][:58]:58s} {s["author"]}; {s["licence"]}; {s["url"]}')
open(os.path.join(HERE, 'CREDITS.txt'), 'w').write('\n'.join(L) + '\n')
print('\n'.join(L))
