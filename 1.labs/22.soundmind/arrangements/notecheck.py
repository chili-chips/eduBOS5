#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Check that two folders of arrangements play the same notes.

  notecheck.py OLD_DIR NEW_DIR

Each part of every OLD_DIR/*.mid must keep its notes, bends and controllers in
NEW_DIR; bank and program may change. Parts only on one side are listed."""
import argparse, glob, os

import mido

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument('old')
ap.add_argument('new')
a = ap.parse_args()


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
