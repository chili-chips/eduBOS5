#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Lab 22, step 9: where does the bar start? A perceptron, one neuron.

The composer writes notes, not bars. The arranger needs the bars: the def's
dum, the chords and the loud notes sit on the downbeat. The songs' note
files have their bar lines, so the answer can be learned.

A guess is a meter (2/4, 3/4, 4/4) and the place of the first bar line.
One neuron scores each guess: 20 facts about the tune under that guess,
each times a weight, summed. The best score wins. It learns by the
perceptron rule: when it picks a wrong guess, the right guess's facts are
added to the weights and the wrong one's taken away. All integers, so the
board learns the same weights, bit for bit (downbeat.h).

  downbeat.py study          three ways against the songs' bar lines: arrange.py's
                             rule, "the first note is on the downbeat", the
                             perceptron (held out, 5 folds)
  downbeat.py train          the weights from all the songs, as the board learns them
  downbeat.py data OUT.bin   the songs for the board's microSD card (SONGS.BIN)
"""
import argparse, glob, os, struct, sys

HERE = os.path.dirname(os.path.abspath(__file__))
LAB = os.path.dirname(HERE)
SONGS = os.path.join(LAB, '0.data', 'sevdah-melodies')

BAR = {'2/4': 8, '3/4': 12, '4/4': 16}
METER_IDS = ('2/4', '3/4', '4/4')
EPOCHS = 40
ONE = 64          # a share of 1.0

# the facts of a guess, in the order of the weights
FACTS = (
    ('dur_down', 'share of the music (in sixteenths) that starts on a downbeat'),
    ('dur_mid', '... on the middle beat of the bar'),
    ('dur_beat', '... on another beat'),
    ('dur_eighth', '... between the beats, on an eighth'),
    ('dur_sixteenth', '... on a sixteenth'),
    ('long_down', 'share of the long notes (a quarter or more) that start on a downbeat'),
    ('long_mid', '... on the middle beat'),
    ('long_beat', '... on another beat'),
    ('long_eighth', '... on an eighth between the beats'),
    ('long_sixteenth', '... on a sixteenth'),
    ('no_pickup', 'the first note is on a downbeat'),
    ('last_down', 'the last note is on a downbeat'),
    ('end_line', 'the tune ends on a bar line'),
    ('is_2_4', 'the guess is 2/4'),
    ('is_3_4', 'the guess is 3/4'),
    ('is_4_4', 'the guess is 4/4'),
    ('down_longer', 'share of the downbeat notes longer than the note before'),
    ('down_after_short', 'share of the downbeat notes after two short notes'),
    ('down_leap_up', 'share of the downbeat notes a leap up (3 semitones or more)'),
    ('pickup_lead', 'a pickup, and the note on the first bar line is longer than every note before'),
)
NF = len(FACTS)


# ---------------------------------------------------------------- the songs
def load_mid(path):
    """(start, length, pitch) in sixteenths; None off the sixteenth grid."""
    import mido
    m = mido.MidiFile(path)
    q = m.ticks_per_beat // 4
    t, on, notes = 0, {}, []
    for msg in mido.merge_tracks(m.tracks):
        t += msg.time
        if msg.type == 'note_on' and msg.velocity:
            on[msg.note] = t
        elif msg.type in ('note_on', 'note_off') and msg.note in on:
            s = on.pop(msg.note)
            if s % q or (t - s) % q:
                return None
            notes.append((s // q, (t - s) // q, msg.note))
    return sorted(notes)


def bar_lines(path):
    """A note file's bar lines in sixteenths, its first meter, one meter only?
    None if a bar is off the sixteenth grid."""
    sys.path.insert(0, os.path.join(SONGS, 'tools'))
    import notes2mid
    head, body = notes2mid.read_song(path)
    bars = notes2mid.unroll(notes2mid.compile_song(head, body, path))
    lines, t, meters = [], 0, set()
    for b in bars:
        lines.append(t)
        n = sum(e[2] for e in b['events']) * 16
        if n.denominator != 1:
            return None
        t += int(n)
        meters.add(b['time'])
    full = bars[0]['time'][0] * 16 // bars[0]['time'][1]
    if len(lines) > 1 and lines[1] < full:  # a pickup: its start is no bar line
        lines = lines[1:]
    first = '%d/%d' % bars[0]['time']
    first = '4/4' if first == '2/2' else first
    return set(lines), first, len(meters) == 1


def songs():
    """The songs on the sixteenth grid that start in 2/4, 3/4 or 4/4."""
    out = []
    for txt in sorted(glob.glob(os.path.join(SONGS, 'notes', '*.txt'))):
        name = os.path.splitext(os.path.basename(txt))[0]
        notes = load_mid(os.path.join(SONGS, name + '.mid'))
        bl = bar_lines(txt)
        if notes is None or bl is None or bl[1] not in BAR:
            continue
        lines, meter, single = bl
        s0 = notes[0][0]
        first = min(l for l in lines if l >= s0)
        bar = BAR[meter]
        out.append(dict(name=name, notes=notes, meter=meter, single=single, first=first,
                        off=(bar - (first - s0) % bar) % bar))
    return out


# ---------------------------------------------------------------- the facts
def place_class(meter, pos):
    """A place in the bar: 0 the downbeat, 1 the middle beat, 2 another beat,
    3 an eighth between beats, 4 a sixteenth."""
    if pos == 0:
        return 0
    if meter == '3/4':
        if pos % 4 == 0:
            return 1
    elif pos == BAR[meter] // 2:
        return 1
    elif pos % 4 == 0:
        return 2
    return 3 if pos % 2 == 0 else 4


def first_line(notes, meter, off):
    """Where a guess puts the first bar line, in sixteenths."""
    bar = BAR[meter]
    s0 = notes[0][0]
    return s0 + (bar - (s0 + off) % bar) % bar


def facts(notes, meter, off):
    """The 20 facts of a guess; shares out of ONE (64), floored."""
    bar = BAR[meter]
    s0 = notes[0][0]
    end = notes[-1][0] + notes[-1][1]
    total = sum(d for s, d, p in notes)
    longs = max(1, sum(1 for s, d, p in notes if d >= 4))
    dur, lng = [0] * 5, [0] * 5
    down = longer = short = leap = 0
    for i, (s, d, p) in enumerate(notes):
        c = place_class(meter, (s + off) % bar)
        dur[c] += d
        lng[c] += d >= 4
        if c == 0:
            down += 1
            if i:
                longer += d > notes[i - 1][1]
                leap += p - notes[i - 1][2] >= 3
            if i > 1:
                short += notes[i - 1][1] <= 2 and notes[i - 2][1] <= 2
    first = first_line(notes, meter, off)
    lead = 0
    if first > s0:
        at = [d for s, d, p in notes if s == first]
        lead = int(bool(at) and all(d < at[0] for s, d, p in notes if s < first))
    down = max(1, down)
    return ([ONE * x // total for x in dur] + [ONE * x // longs for x in lng] +
            [int(first == s0), int((notes[-1][0] + off) % bar == 0), int((end + off) % bar == 0)] +
            [int(meter == m) for m in METER_IDS] +
            [ONE * longer // down, ONE * short // down, ONE * leap // down, lead])


def guesses(notes):
    """Every guess: (meter, off, facts), 2/4 first, off 0 first."""
    return [(m, off, facts(notes, m, off)) for m in METER_IDS for off in range(BAR[m])]


def dot(w, x):
    return sum(a * b for a, b in zip(w, x))


def best(gs, w):
    """The guess with the highest score; ties to the first."""
    top = None
    for m, off, x in gs:
        sc = dot(w, x)
        if top is None or sc > top[0]:
            top = (sc, m, off, x)
    return top[1], top[2], top[3]


# ---------------------------------------------------------------- learning
def train(data, epochs=EPOCHS):
    """The averaged perceptron: on a wrong pick w += right - picked; the
    weights summed after each song; their mean, floored, at the end. Songs
    in name order: the board learns the same, bit for bit."""
    gs = [(s, guesses(s['notes'])) for s in data]
    w, total, steps = [0] * NF, [0] * NF, 0
    for _ in range(epochs):
        for song, g in gs:
            m, off, x = best(g, w)
            if (m, off) != (song['meter'], song['off']):
                right = next(y for mm, oo, y in g if (mm, oo) == (song['meter'], song['off']))
                w = [a + b - c for a, b, c in zip(w, right, x)]
            total = [a + b for a, b in zip(total, w)]
            steps += 1
    return [t // steps for t in total]


_W = None


def weights():
    """The weights from all the songs: what the board learns."""
    global _W
    if _W is None:
        _W = train(songs())
    return _W


def predict(notes, w=None):
    m, off, _ = best(guesses(notes), weights() if w is None else w)
    return m, off


# ---------------------------------------------------------------- the study
def rule(notes):
    """arrange.py's find_meter (arranger.py's integer copy)."""
    sys.path.insert(0, HERE)
    import arranger
    return arranger.meter_rule(notes)


def score(data, guess):
    """Right first bar lines; right meters (songs of one meter); the misses."""
    right = met = single = 0
    miss = []
    for song in data:
        m, off = guess(song)
        ok = m in BAR and first_line(song['notes'], m, off) == song['first']
        right += ok
        if not ok:
            miss.append(song)
        if song['single']:
            single += 1
            met += m == song['meter']
    return right, met, single, miss


def report(name, res, n):
    right, met, single, miss = res
    pick = sum(s['first'] != s['notes'][0][0] for s in miss)
    print(f'| {name} | {100 * right / n:.1f} % | {n - right} | {pick} | {n - right - pick} | '
          f'{100 * met / single:.1f} % |')


def cmd_study(a):
    data = songs()
    n = len(data)
    pickups = sum(s['first'] != s['notes'][0][0] for s in data)
    print(f'{n} songs on the sixteenth grid, starting in 2/4, 3/4 or 4/4 ({sum(s["single"] for s in data)} '
          f'in one meter); {pickups} start with a pickup\n')
    print('| Way | The first bar line right | Wrong | of them, with a pickup | without | The meter right |')
    print('|---|---|---|---|---|---|')
    report('arrange.py\'s rule', score(data, lambda s: rule(s['notes'])), n)
    report('rule: the first note is on the downbeat', score(data, lambda s: ('2/4', 0)), n)
    folds = [data[f::5] for f in range(5)]
    res = [0, 0, 0, []]
    for f in range(5):
        w = train([s for g in range(5) if g != f for s in folds[g]])
        r = score(folds[f], lambda s: predict(s['notes'], w))
        res = [res[0] + r[0], res[1] + r[1], res[2] + r[2], res[3] + r[3]]
    report('perceptron, held out (5 folds)', res, n)
    report('perceptron, on the songs it learned', score(data, lambda s: predict(s['notes'])), n)


def cmd_train(a):
    for (name, what), v in zip(FACTS, weights()):
        print(f'{v:6d}  {name:17s} {what}')


def cmd_data(a):
    """SONGS.BIN for the board: 'SONG', the count (u32), then each song: its
    meter (0 2/4, 1 3/4, 2 4/4, u8), the right guess's off (u8), its note
    count (u16), the notes (start u16, length u8, pitch u8); little-endian."""
    data = songs()
    out = bytearray(b'SONG' + struct.pack('<I', len(data)))
    for s in data:
        out += struct.pack('<BBH', METER_IDS.index(s['meter']), s['off'], len(s['notes']))
        for st, d, p in s['notes']:
            out += struct.pack('<HBB', st, d, p)
    with open(a.out, 'wb') as f:
        f.write(out)
    print(f'data: {a.out}, {len(data)} songs, {len(out)} bytes')


def cmd_native(a):
    """downbeat.h on the PC (downbeat_native.c) against this file: the same
    weights from SONGS.BIN, the same guess for every song."""
    import subprocess, tempfile
    tmp = tempfile.mkdtemp(prefix='downbeat-')
    exe, sb = os.path.join(tmp, 'downbeat_native'), os.path.join(tmp, 'SONGS.BIN')
    inc = os.path.normpath(os.path.join(LAB, '..', '..', '4.sw', 'examples'))
    subprocess.run(['gcc', '-O2', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-I', inc, '-o', exe,
                    os.path.join(HERE, 'downbeat_native.c')], check=True)
    cmd_data(argparse.Namespace(out=sb))
    out = subprocess.run([exe, sb], check=True, capture_output=True, text=True).stdout.splitlines()
    for f in os.listdir(tmp):
        os.remove(os.path.join(tmp, f))
    os.rmdir(tmp)
    data = songs()
    w = weights()
    want = ['weights ' + ' '.join(map(str, w))]
    for k, s in enumerate(data):
        m, off = predict(s['notes'], w)
        want.append(f'guess {k} {METER_IDS.index(m)} {off}')
    if out != want:
        bad = next((x, y) for x, y in zip(want + [''], out + ['']) if x != y)
        print(f'native: FAIL, first difference: {bad}')
        sys.exit(1)
    print(f'native: PASS: the same {NF} weights, the same guess for all {len(data)} songs')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sp = ap.add_subparsers(dest='cmd', required=True)
    sp.add_parser('study')
    sp.add_parser('train')
    p = sp.add_parser('data')
    p.add_argument('out')
    sp.add_parser('native')
    a = ap.parse_args()
    {'study': cmd_study, 'train': cmd_train, 'data': cmd_data, 'native': cmd_native}[a.cmd](a)


if __name__ == '__main__':
    main()
