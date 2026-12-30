#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Check arrangements: two folders against each other, or each lead against its tune.

  notecheck.py OLD_DIR NEW_DIR
  notecheck.py --tunes TUNE_DIR DIR

Two folders: each part of every OLD_DIR/*.mid must keep its notes, bends and
controllers in NEW_DIR; bank and program may change. Parts only on one side are
listed. --tunes: in every DIR/<tune>-*.mid each lead part (clarinet, cello, saz,
the two voices) plays the tune note for note: each tune note struck at its time (10
ticks of play) and pitch (the saz, the cello and the male voice an octave down; the
clarinet too when the whole tune then stays at D3 or above),
nothing else but the same note again inside its length (the saz's tremolo)."""
import argparse, glob, os, sys

import mido

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument('old')
ap.add_argument('new')
ap.add_argument('--tunes', action='store_true', help='OLD is the tunes folder: check each lead against its tune')
a = ap.parse_args()
LEADS = {'clarinet': 0, 'cello': -12, 'female': 0, 'male': -12, 'sazlead': -12}
CLAR_LOW = 50       # D3: the clarinet an octave down when the whole tune stays at or above it


def strikes(tr):
    t, out = 0, []
    for m in tr:
        t += m.time
        if m.type == 'note_on' and m.velocity:
            out.append((t, m.note))
    return out


def lead_check():
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from arrange import load, SIX
    n, bad = 0, []
    for tp in sorted(glob.glob(os.path.join(a.old, '*.mid'))):
        name = os.path.splitext(os.path.basename(tp))[0]
        tune, _ = load(tp)
        for f in sorted(glob.glob(os.path.join(a.new, name + '-*.mid'))):
            for tr in mido.MidiFile(f).tracks[1:]:
                role = tr[0].name
                if role not in LEADS:
                    continue
                sh = LEADS[role]
                if role == 'clarinet' and min(p for _, _, p in tune) - 12 >= CLAR_LOW:
                    sh = -12
                st = strikes(tr)
                t0 = st[0][0] - tune[0][0] * SIX            # the tune's time 0 in this part
                left = list(st)
                ok = len(st) > 0
                for k, (s, d, p) in enumerate(tune):
                    on, end = t0 + s * SIX, t0 + (s + d) * SIX
                    nxt = t0 + tune[k + 1][0] * SIX if k + 1 < len(tune) else None
                    hit = [x for x in left if abs(x[0] - on) <= 10]
                    if not hit or hit[0][1] != p + sh:
                        ok = False
                        break
                    # its tremolo: the same pitch, up to the next note (the last: to the end)
                    left = [x for x in left if x[0] > on + 10]
                    while left and (nxt is None or left[0][0] < nxt - 10) and left[0][1] == p + sh:
                        left.pop(0)
                if left:
                    ok = False
                n += 1
                if not ok:
                    bad.append(f'{os.path.basename(f)} {role}')
    print(f'{n} lead parts checked against their tunes; wrong: {bad if bad else "none"}')
    sys.exit(1 if bad else 0)


if a.tunes:
    lead_check()


def parts(p):
    out = {}
    for tr in mido.MidiFile(p).tracks[1:]:
        t, ev = 0, []
        for m in tr:
            t += m.time
            if m.type in ('note_on', 'note_off', 'pitchwheel') or (m.type == 'control_change' and m.control != 0):
                ev.append((t, str(m.copy(time=0))))
        out[tr[0].name] = ev
    return out


n, files, gone, new = 0, 0, set(), set()
for f in sorted(glob.glob(os.path.join(a.old, '*.mid'))):
    pa, pb = parts(f), parts(os.path.join(a.new, os.path.basename(f)))
    files += 1
    for r in pa:
        if r in pb:
            assert pa[r] == pb[r], (f, r)
            n += 1
        else:
            gone.add(r)
    new |= set(pb) - set(pa)
print(f'{n} parts identical in {files} files; only in old {sorted(gone)}; only in new {sorted(new)}')
