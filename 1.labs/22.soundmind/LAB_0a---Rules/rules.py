#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 0a: a composer that follows rules, as a musician would write
# them, and throws dice where the rules leave a choice. No learning: each
# rule's numbers were read from the sevdalinka library by hand (stats).
# The C twin is 4.sw/examples/rules.c, note for note. Python 3, stdlib only.
#
#   rules.py stats                  the library's numbers behind the rules
#   rules.py tune <seed> [file.mid] what the chip composes from that seed
#   rules.py check [<tunes>]        six style checks: rules, Markov, library
#
# Pitches are semitones from the final, as in markov.py; the tunes end on G4.
# The idea of rules plus dice comes from suni (Senol Gulgonul), which does it
# for Turkish makam on a guitar.

import os
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(HERE, "..", "LAB_0b---MarkovChain"))
import markov  # noqa: E402  songs(), Chip, write_mid(), the Markov chain itself

BASE = markov.BASE  # G4, the final
MAX_NOTES = 48

# --------------------------------------------------------------------------
# The rules' numbers. Each list: (value, weight); a die picks by weight.
# --------------------------------------------------------------------------
# Modes, as steps above the final. The first 68 songs: 44 minor, 13 major, 10 with the
# augmented second (hijaz, the sound of sevdah: b2 then 3), 1 other.
MODES = [
    ([0, 2, 3, 5, 7, 8, 10], 44),  # minor
    ([0, 2, 4, 5, 7, 9, 11], 13),  # major
    ([0, 1, 4, 5, 7, 8, 10], 10),  # hijaz
]
MODE_NAMES = ["minor", "major", "hijaz"]

# Our instruments: the range around the final, and the voice's melisma
INSTRUMENTS = [  # name, lowest, highest, melisma
    ("voice", -5, 8, 1),  # a singer's comfortable octave and a half
    ("accordion", -7, 12, 0),
    ("saz", -2, 12, 0),  # short neck: high and bright
    ("violin", -5, 12, 0),
    ("clarinet", -7, 10, 0),
]

# Rhythm cells, a 2/4 bar each, in sixteenths. Library: eighths most (1312),
# then sixteenths (758) and quarters (641); dotted ones are rare
CELLS = [
    ([2, 2, 2, 2], 8),
    ([4, 2, 2], 5),
    ([2, 2, 4], 5),
    ([4, 4], 4),
    ([1, 1, 2, 4], 3),
    ([3, 1, 2, 2], 2),
    ([6, 2], 2),
]
CADENCES = [([8], 6), ([2, 2, 4], 2), ([4, 4], 2)]  # a line's last bar: a long note
BARS = 4  # a line: 3 cells and a cadence

FIRST = [(-2, 22), (0, 15), (2, 10), (5, 10), (3, 3), (10, 3)]  # a tune's first notes
PEAK = [(7, 23), (5, 18), (10, 10), (12, 4), (3, 4)]  # the tunes' highest notes
PEAK_AT = [(10, 1), (15, 2), (20, 3), (25, 2), (30, 1)]  # % of the line; library: 16
REST_TONE = [(7, 3), (5, 2), (2, 2)]  # line 1 rests on the fifth, fourth or second
BEFORE_FINAL = [(0, 25), (-1, 16), (1, 23)]  # repeated, from below, from above
UP = [(1, 1), (2, 1), (3, 1)]  # scale steps; library: 67 % of rises are steps
DOWN = [(-1, 66), (0, 16), (-2, 6), (1, 12)]  # 82 % of falls are steps; 16 % repeats


# --------------------------------------------------------------------------
# The dice
# --------------------------------------------------------------------------
def pick(chip, odds):
    """One value, drawn by weight; in list order, as rules.c does"""
    r = chip.random() * sum(w for _, w in odds) >> 32
    for v, w in odds:
        if r < w:
            return v
        r -= w
    raise AssertionError


# --------------------------------------------------------------------------
# The rules
# --------------------------------------------------------------------------
def scale(mode, low, high):
    """The mode's notes in the instrument's range, low to high"""
    return [o * 12 + s for o in (-1, 0, 1) for s in mode if low <= o * 12 + s <= high]


def nearest(tones, semis):
    """The scale note nearest to a pitch; the lower one on a tie"""
    best = 0
    for i, t in enumerate(tones):
        if abs(t - semis) < abs(tones[best] - semis):
            best = i
    return best


def rhythm(chip):
    """A line's lengths: three cells, then a cadence"""
    out = []
    for _ in range(BARS - 1):
        out += pick(chip, CELLS)
    return out + pick(chip, CADENCES)


def rise(chip, cur, peak):
    """Up toward the peak: mostly by step, now and then a leap"""
    return cur + pick(chip, [(m, w) for m, w in UP if m <= peak - cur])


def sink(chip, cur, goal, left, top):
    """Down toward the goal, mostly by step, never below it; left: moves
    after this one. Only moves that still reach the goal in time"""
    ok = [(m, w) for m, w in DOWN
          if goal <= cur + m <= top and cur + m - goal <= 2 * left and goal - cur - m <= left]
    if not ok:  # cannot happen with these ranges; a step toward the goal
        return cur + max(-2, min(1, goal - cur))
    return cur + pick(chip, ok)


def line(chip, tones, goal, before):
    """An arch: start, climb to an early peak, sink to the goal. before: the
    note before the goal, or None. Returns [(scale index, sixteenths)]"""
    lens = rhythm(chip)
    n = len(lens)
    last = n - 2 if before is not None else n - 1  # where the sinking aims
    aim = before if before is not None else goal
    start = nearest(tones, pick(chip, FIRST))
    peak = max(nearest(tones, pick(chip, PEAK)), start, min(aim + 2, len(tones) - 1))  # an arch, not flat
    at = min(1 + n * pick(chip, PEAK_AT) // 100, n - 3)
    notes = [start]
    climbing = start < peak
    for i in range(1, n):
        cur = notes[-1]
        if climbing:
            nxt = peak if i == at else rise(chip, cur, peak)  # at the latest, leap to the top
            climbing = nxt < peak
            notes.append(nxt)
        elif i <= last:
            notes.append(sink(chip, cur, aim, last - i, len(tones) - 1))
        else:
            notes.append(goal)
    return list(zip(notes, lens))


def melisma(tones, notes):
    """The singer's turn on a line's long last note: above, on, below, on"""
    i, n = notes[-1]
    if n < 8 or i == 0 or i == len(tones) - 1:
        return notes
    return notes[:-1] + [(i + 1, 1), (i, 1), (i - 1, 2), (i, 4)]


def tune(seed):
    """[(MIDI note, sixteenths)], instrument, mode, notes in line 1; the
    instrument goes round with the seed"""
    chip = markov.Chip(seed)
    name, low, high, turns = INSTRUMENTS[(seed - 1) % len(INSTRUMENTS)]
    mode = pick(chip, [(i, w) for i, (_, w) in enumerate(MODES)])
    tones = scale(MODES[mode][0], low, high)
    final = tones.index(0)
    rest = nearest(tones, pick(chip, REST_TONE))
    one = line(chip, tones, rest, None)  # line 1 rests
    before = max(0, min(len(tones) - 1, final + pick(chip, BEFORE_FINAL)))
    two = line(chip, tones, final, before)  # line 2 ends on the final
    if turns:
        one, two = melisma(tones, one), melisma(tones, two)
    return [(BASE + tones[i], n) for i, n in one + two], name, MODE_NAMES[mode], len(one)


# --------------------------------------------------------------------------
# The library's numbers, as a musician would count them
# --------------------------------------------------------------------------
def semis(song):
    """A library song's pitches, semitones from its final; rests left out"""
    return [c + markov.LOW - 2 for c in song[0] if c != markov.REST]


def stats():
    data = markov.songs()
    up, down, same, first, high, ends, lens = Counter(), Counter(), 0, Counter(), Counter(), Counter(), Counter()
    peaks, modes = [], Counter()
    for song in data:
        k = semis(song)
        for a, b in zip(k, k[1:]):
            if b > a:
                up[b - a] += 1
            elif b < a:
                down[a - b] += 1
            else:
                same += 1
        first[k[0]] += 1
        high[max(k)] += 1
        ends[k[-2]] += 1
        peaks.append(k.index(max(k)) / len(k))
        s = {x % 12 for x in k}
        modes["hijaz" if {1, 4} <= s else "major" if 4 in s else "minor"] += 1
        for c in song[1]:
            lens[markov.LENS[c - 1]] += 1
    steps = lambda c: round(100 * sum(v for d, v in c.items() if d <= 2) / sum(c.values()))
    moves = sum(up.values()) + sum(down.values()) + same
    print(f"{len(data)} songs, {sum(len(s[0]) for s in data)} notes")
    print(f"rises by step (1-2 semitones): {steps(up)} %; falls by step: {steps(down)} %; "
          f"repeats: {round(100 * same / moves)} % of all moves")
    print(f"the top note comes at {100 * sorted(peaks)[len(peaks) // 2]:.0f} % of a song (median)")
    print("first notes:", ", ".join(f"{d:+d}: {n}" for d, n in first.most_common(6)))
    print("top notes:  ", ", ".join(f"{d:+d}: {n}" for d, n in high.most_common(5)))
    print("before the final:", ", ".join(f"{d:+d}: {n}" for d, n in ends.most_common(4)))
    print("modes:", ", ".join(f"{m}: {n}" for m, n in modes.most_common()))
    print("lengths, sixteenths:", ", ".join(f"{d}: {n}" for d, n in sorted(lens.items())))


# --------------------------------------------------------------------------
# One yardstick for every composer: what its tunes look like
# --------------------------------------------------------------------------
def style(tunes, texts):
    """Six checks on tunes given as semitones from the final"""
    up = down = up_step = down_step = ends = 0
    peaks, ranges, runs = [], [], []
    for k in tunes:
        for a, b in zip(k, k[1:]):
            if b > a:
                up += 1
                up_step += b - a <= 2
            elif b < a:
                down += 1
                down_step += a - b <= 2
        ends += k[-1] == 0
        peaks.append(k.index(max(k)) / len(k))
        ranges.append(max(k) - min(k))
        if texts is not None:  # the longest run of pitches a song has too
            t, best = bytes(x - markov.LOW + 2 for x in k), 0
            for i in range(len(t)):
                while i + best < len(t) and any(t[i:i + best + 1] in s for s in texts):
                    best += 1
            runs.append(best)
    mid = lambda v: sorted(v)[len(v) // 2]
    return [round(100 * down_step / down), round(100 * up_step / up), f"{100 * mid(peaks):.0f} %",
            f"{round(100 * ends / len(tunes))} %", mid(ranges), mid(runs) if runs else "-"]


def check(n):
    data = markov.songs()
    model = markov.chains(data)
    texts = [bytes(p) for p, _ in data]
    rules = [[k - BASE for k, _ in tune(s)[0]] for s in range(1, n + 1)]
    chain = []
    for s in range(1, n + 1):
        k = [key - BASE for key, _ in markov.tune(model, s) if key]
        if len(k) > 1:
            chain.append(k)
    rows = [("the library", style([semis(d) for d in data], None)),
            ("rules", style(rules, texts)),
            ("Markov chain", style(chain, texts))]
    print(f"{len(data)} songs; {n} tunes from each composer; medians")
    print(f"{'':14}{'falls by':>9}{'rises by':>9}{'top':>7}{'ends on':>9}{'range':>7}{'copied':>8}")
    print(f"{'':14}{'step %':>9}{'step %':>9}{'at':>7}{'final':>9}{'semis':>7}{'notes':>8}")
    for name, r in rows:
        print(f"{name:14}" + "".join(f"{str(x):>{w}}" for x, w in zip(r, (9, 9, 7, 9, 7, 8))))
    print("bits a note: none for the rules. They give no odds for a real song's next note,")
    print("so they can only be judged by their tunes (above) or by ear.")


def main():
    what, args = (sys.argv[1], sys.argv[2:]) if len(sys.argv) > 1 else ("", [])
    if what == "stats":
        stats()
    elif what == "tune" and args:
        notes = tune(int(args[0]))[0]
        print(" ".join(f"{k}.{n}" for k, n in notes))
        if len(args) > 1:
            markov.write_mid(args[1], notes)
    elif what == "check":
        check(int(args[0]) if args else 100)
    else:
        sys.exit("rules.py stats | tune <seed> [file.mid] | check [<tunes>]")


if __name__ == "__main__":
    main()
