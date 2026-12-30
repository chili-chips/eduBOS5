#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""The sevdah player's voices, cut from the bank: one short file a note.

  player_samples.py [SF2 [OUT_DIR]]
      defaults: lab22-sevdah.sf2 here (reads its .used.json beside it), ../player/samples

Per voice one velocity layer (the player has no dynamics), resampled to 32 kHz mono,
as Ogg Vorbis and as MP3 (Safari before 18.4 has no Ogg). A looped note ends 50 ms
after its loop, on the loop start again: Chrome drops up to a few ms at the end of a
short Ogg. A saz note rings on past its recording's 2 s (dsp.extend_tail); a key whose first
take is short (under 1.5 s) takes its other one.
OUT_DIR/index.json: per voice and note the root key, tuning, loop points and onset, in seconds, and per voice the gain (dB) that brings it to
LEVEL: every voice as loud as the others. Needs ffmpeg."""
import json, os, re, subprocess, sys, tempfile
import numpy as np
import soundfile as sf
from scipy.signal import resample_poly
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from sf2 import read_samples
from dsp import extend_tail

RATE = 32000
# voice: bank instrument, the layers it takes (articulation, velocity range), who recorded it
VOICES = {
    'saz': ('saz', [('sus', [0, 127]), ('sus', [61, 127])], 'fcerim, ajaysm'),   # a key's first take
    'cello': ('cello', [('sus', [0, 84]), ('short', [0, 84])], 'sgossner (VSCO 2 CE)'),
    'clarinet': ('clarinet', [('sus', [77, 92])], 'sgossner (VSCO 2 CE)'),
    'male': ('male', [('sus', [85, 127])], 'VocalSet m5'),               # the loud layer: forte
    'female': ('female', [('sus', [85, 127])], 'VocalSet f5'),
}
TAIL = 0.05       # s after a loop's end: the loop's start again
LEVEL = -20.0     # LUFS: a voice's notes, each played once, as the player plays them


def lufs(path):
    """Integrated loudness of a note's file, played 10 times over (a note is short)."""
    r = subprocess.run(['ffmpeg', '-hide_banner', '-nostats', '-stream_loop', '9', '-i', path,
                        '-af', 'ebur128', '-f', 'null', '-'], capture_output=True, text=True)
    return float(re.findall(r'I:\s+(-?[\d.]+) LUFS', r.stderr)[-1])


def encode(x, rate, base):
    """x float mono -> base.ogg, base.mp3; returns their sizes."""
    with tempfile.TemporaryDirectory() as t:
        w = os.path.join(t, 'x.wav')
        sf.write(w, x, rate, subtype='PCM_16')
        for ext, args in (('ogg', ['-c:a', 'libvorbis', '-q:a', '3']),
                          ('mp3', ['-c:a', 'libmp3lame', '-b:a', '64k'])):
            subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', w, *args, f'{base}.{ext}'], check=True)
    return [os.path.getsize(f'{base}.{e}') for e in ('ogg', 'mp3')]


def main():
    import argparse
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('sf2', nargs='?', default=os.path.join(HERE, 'lab22-sevdah.sf2'))
    ap.add_argument('out', nargs='?', default=os.path.normpath(os.path.join(HERE, '..', 'player', 'samples')))
    a = ap.parse_args()
    smp = read_samples(a.sf2)
    used = json.load(open(a.sf2[:-4] + '.used.json'))
    index, total = {}, [0, 0]
    for voice, (inst, layers, author) in VOICES.items():
        os.makedirs(os.path.join(a.out, voice), exist_ok=True)
        notes = []
        pick = [u for u in used if u['inst'] == inst and (u.get('art', 'sus'), u['vel']) in layers]
        if voice == 'saz':     # a take too short to ring on (ajaysm's scale notes): the key's other one
            pick = [next((w for w in used if w['inst'] == inst and w['root'] == u['root'] and w['len'] >= 1.5), u)
                    if u['len'] < 1.5 else u for u in pick]
        for u in pick:
            pts, rate, root, corr, (ls, le) = smp[u['name']]
            x = pts.astype(np.float64) / 32768
            if voice == 'saz':           # its recordings stop at 2 s, still ringing: let them die away
                x = extend_tail(x, rate)[0]
            loop = None
            if u['loop']:
                loop = [ls / rate, le / rate]
                x = np.concatenate([x[:le], x[ls:ls + round(TAIL * rate)]])
            g = np.gcd(RATE, rate)
            y = resample_poly(x, RATE // g, rate // g)
            # onset: the first point at a fifth of the peak (the player finds a codec's delay by it)
            on = int(np.nonzero(np.abs(y) >= 0.2 * np.abs(y).max())[0][0]) / RATE
            n = encode(y, RATE, os.path.join(a.out, voice, u['name']))
            total[0] += n[0]
            total[1] += n[1]
            notes.append(dict(file=f'{voice}/{u["name"]}', root=root, corr=corr, loop=loop,
                              on=round(on, 6), art=u.get('art', 'sus'), id=u['id']))
            print(f'{u["name"]:18s} root {root} {corr:+d}c {len(y) / RATE:.2f}s ogg {n[0]} mp3 {n[1]}')
        # its loudness: each articulation's median note; the cello sounds two at once, so they add
        arts = {}
        for n in notes:
            arts.setdefault(n['art'], []).append(lufs(os.path.join(a.out, n['file'] + '.mp3')))
        level = 10 * np.log10(sum(10 ** (np.median(v) / 10) for v in arts.values()))
        index[voice] = dict(author=author, licence=sorted({u['licence'] for u in used if u['inst'] == inst}),
                            gain=round(float(LEVEL - level), 1), notes=notes)
        print(f'{voice}: {level:.1f} LUFS, gain {LEVEL - level:+.1f} dB')
    json.dump(index, open(os.path.join(a.out, 'index.json'), 'w'), indent=1)
    print(f'{a.out}: ogg {total[0]} B, mp3 {total[1]} B')


if __name__ == '__main__':
    main()
