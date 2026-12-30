#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Load check and pitch-wheel test: a cello note bent up, its pitch measured.

  pwtest.py [SF2 [WORK_DIR]]   defaults: lab22-sevdah.sf2 here, build/pw"""
import argparse, mido, subprocess, sys, os, numpy as np, soundfile as sf
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from dsp import stable_f0, midi_of, HERE, BUILD
ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument('sf2', nargs='?', default=os.path.join(HERE, 'lab22-sevdah.sf2'))
ap.add_argument('work', nargs='?', default=os.path.join(BUILD, 'pw'))
a = ap.parse_args()
SF, C = a.sf2, a.work
os.makedirs(C, exist_ok=True)
GM = '/usr/share/sounds/sf2/FluidR3_GM.sf2'
def one(bank, prog, bend, ch=0, note=57, out='pw'):
    mf = mido.MidiFile(type=0, ticks_per_beat=480); t = mido.MidiTrack()
    t += [mido.Message('control_change', channel=ch, control=0, value=bank),
          mido.Message('program_change', channel=ch, program=prog),
          mido.Message('pitchwheel', channel=ch, pitch=bend),
          mido.Message('note_on', channel=ch, note=note, velocity=100, time=10),
          mido.Message('note_off', channel=ch, note=note, velocity=0, time=1440),
          mido.MetaMessage('end_of_track', time=480)]
    mf.tracks.append(t); p = f'{C}/{out}.mid'; mf.save(p)
    r = subprocess.run(['fluidsynth', '-ni', '-r', '48000', '-R', '0', '-C', '0', '-o', 'audio.file.format=float',
                        '-F', p[:-4] + '.wav', GM, SF, p], capture_output=True, text=True)
    x, sr = sf.read(p[:-4] + '.wav'); x = x.mean(axis=1)
    f0, sd = stable_f0(x, sr, 0.3, 1.2)
    return midi_of(f0), r.stderr
m0, err = one(8, 42, 0)
m1, _ = one(8, 42, 8191); mh, _ = one(8, 42, 4096); print('half bend', round(100*(mh-m0)))
g0, _ = one(0, 42, 0); g1, _ = one(0, 42, 8191)
c0, _ = one(8, 71, 0, note=69); c1, _ = one(8, 71, 8191, note=69)
print(f'cello custom bend +max: {100*(m1-m0):.0f} cents; GM cello: {100*(g1-g0):.0f}; custom clarinet: {100*(c1-c0):.0f}')
print('stderr:', '\n'.join(l for l in err.splitlines() if 'pw.conf' not in l and 'client.conf' not in l) or 'none')
