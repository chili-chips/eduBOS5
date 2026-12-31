#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Lab 22, step 9: the arranger's integer twin.

arrangements/arrange.py arranges a tune for a small sevdah group, in floats
and with Python's random numbers. The board has neither, so this is the
same set of rules in integers, as arrange.c runs them:

  random numbers   xorshift32, one stream a part: each part draws in its own
                   time order, so the board may make the parts bar by bar
  timing play      a sum of three uniform bytes, about a normal curve
  sine             a 256-entry table, Q14
  loudness         integer velocities
  swells, vibrato  not as MIDI events: a modulator per note (its kind and
                   numbers); the board runs it on the note's voice
  open courses     each saz stroke strikes three more notes, the courses (their
                   level a swell kind); a course struck again takes its voice back
  voices           when all 32 sound, a sounding open fifth gives up its voice first

  arranger.py events TUNE.mid VERSION [--seed N] [--meter model|rule|M:OFF]
                                         the notes, one a line (arrange.c prints the same)
  arranger.py midi TUNE.mid VERSION OUT.mid [..]   the notes as MIDI, to hear
  arranger.py check TUNE_DIR             against arrange.py's float MIDI: same parts,
                                         pitches and grid, timing within 9 ms; the saz's
                                         tremolo strokes and open courses in time order,
                                         near arrange.py's
  arranger.py native [TUNE_DIR]          arrange.h on the PC (arrange_native.c): note for note;
                                         the voice choice when all 32 voices are busy
  arranger.py table [OUT.h]              the sine table for arrange.h
  arranger.py bench [OUT_DIR]            tb_lab_22_9's notes against arrange.h on the PC
  arranger.py render SEED VERSION OUT.wav [--bank BANK.BIN]   a tune as the board plays it

arrange.py's own output stays as it is: this file only reads it.
"""
import argparse, glob, os, sys, tempfile, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
LAB = os.path.dirname(HERE)

SIX = 120                  # ticks a sixteenth
TPB = 4 * SIX
TREM = 12                  # saz tremolo strokes a second (arrange.py's)

# the parts, in the order of their random streams and of the board's tables
PARTS = ('clarinet', 'cello', 'female', 'male', 'sazlead', 'saz', 'clar2',
         'drone', 'bass', 'drums', 'def2')
PART = {name: k for k, name in enumerate(PARTS)}
LEADS = ('clarinet', 'cello', 'female', 'male', 'sazlead')
OCT = {'cello': -12, 'male': -12}           # a lead an octave below the print
CLAR_LOW = 50                               # D3: the clarinet's lowest note
VOICES = ('female', 'male')

# def keys (the bank's kit)
DUM, DUM_LOW, TEK, JINGLE = 64, 35, 62, 54

# the meters: a bar in sixteenths, the accent of a place in 1/100, the prior
# in 1/100 (arrange.py's METERS, times 100)
METERS = {'2/4': (8, {0: 100, 4: 50}, 12),
          '3/4': (12, {0: 100, 4: 50, 8: 50}, 0),
          '4/4': (16, {0: 100, 8: 70, 4: 45, 12: 45}, 3),
          '7/8': (14, {0: 100, 4: 50, 8: 50}, -5)}
METER_IDS = ('2/4', '3/4', '4/4', '7/8')

MODES = {(1, 4): 'hijaz-like', (1, 3): 'Phrygian-like (Kurdi)',
         (2, 3): 'minor-like', (2, 4): 'major-like'}

# each version: its leads in turn (arrange.py's PASSES)
PASSES = {1: ['clarinet'], 2: ['cello'], 3: ['clarinet', 'cello'], 4: ['sazlead'],
          5: ['sazlead', 'clarinet'], 6: ['female', 'male']}
INTRO = 2

# a note's swell: its loudness over its length (CC11 in arrange.py); from
# SW_COURSE on, an open course, steady under its stroke
SW_FLAT, SW_STEADY, SW_LEAD, SW_FADE, SW_COUNTER, SW_ANSWER, SW_COURSE = range(7)

# the saz's open courses (arrange.py's dsp.SAZ_COURSES): semitones above the low
# final (G2 to F#3), dB under the stroke. A course rings until its next stroke,
# the part's last one 4 beats; HUM_MAX: the most a stroke comes after its sixteenth
COURSES = ((0, -6), (12, -18), (19, -27))
RING = 4 * TPB - 1
HUM_MAX = 6
# a note's vibrato: none, or the lead's kind
VIB_NONE, VIB_CELLO, VIB_VOICE, VIB_CLARINET = range(4)
# width in cents, rate in 1/10 Hz, delay in ms (arrange.py's numbers; the
# cello's samples carry their own vibrato, so its width is halved there; the
# voices' is about half, slower: a calmer sung vibrato)
VIBRATO = {VIB_CELLO: (14, 56, 220), VIB_VOICE: (12, 47, 250), VIB_CLARINET: (10, 50, 350)}


# ---------------------------------------------------------------- integers
def sine_table():
    """sin(2 pi k / 256), Q14: the board's table, made the same way."""
    import math
    return [int(round(16384 * math.sin(2 * math.pi * k / 256))) for k in range(256)]


SIN = sine_table()


def sin_half(num, den):
    """sin(pi x), x = num / den in 0..1, Q14: from the table, x to 1/128 (rounded)."""
    return SIN[(num * 128 + den // 2) // den]


class Rng:
    """xorshift32 (Marsaglia), as composer_gumbel.c's random32()."""
    def __init__(self, seed):
        self.s = seed & 0xffffffff or 1

    def next(self):
        s = self.s
        s ^= (s << 13) & 0xffffffff
        s ^= s >> 17
        s ^= (s << 5) & 0xffffffff
        self.s = s
        return s

    def hum(self, sd16, lim):
        """Timing play: about normal, sd in 1/16 ticks, clamped to lim ticks.
        Three bytes of one draw, 2 x sum - 765: a spread of about 256."""
        r = self.next()
        s = 2 * ((r & 255) + ((r >> 8) & 255) + ((r >> 16) & 255)) - 765
        h = (s * sd16 + 2048) >> 12           # rounded: 1/16 ticks x 256 -> ticks
        return max(-lim, min(lim, h))

    def spread(self, a):
        """An integer from -a to a, all equally likely (multiply and shift, no divide)."""
        return ((self.next() >> 16) * (2 * a + 1) >> 16) - a


def tremolo(tempo, ticks):
    """arrange.py's tremolo(): how many strokes in `ticks`, TREM a second,
    at least one. round(ticks x tempo x TREM / (TPB x 10^6)) in integers,
    a tie to the even count, as Python's round()."""
    den = TPB * 1000000
    q, r = divmod(ticks * tempo * TREM, den)
    if 2 * r > den or (2 * r == den and q % 2):
        q += 1
    return max(1, q)


def part_seed(seed, version, part):
    """Each part's stream: the tune's seed, the version and the part, mixed."""
    x = (seed * 0x9E3779B9 + version * 0x85EBCA6B + (part + 1) * 0xC2B2AE35) & 0xffffffff
    x ^= x >> 16
    x = (x * 0x7FEB352D) & 0xffffffff
    x ^= x >> 15
    return x or 1


# ---------------------------------------------------------------- the tune
def load(path):
    """A tune from MIDI: (start, length, pitch) in sixteenths, and its tempo."""
    import mido
    m = mido.MidiFile(path)
    q = m.ticks_per_beat // 4
    t, on, notes, tempo = 0, {}, [], 500000
    for msg in mido.merge_tracks(m.tracks):
        t += msg.time
        if msg.type == 'set_tempo':
            tempo = msg.tempo
        elif msg.type == 'note_on' and msg.velocity:
            on[msg.note] = t
        elif msg.type in ('note_on', 'note_off') and msg.note in on:
            s = on.pop(msg.note)
            assert s % q == 0 and (t - s) % q == 0, 'not on the sixteenth grid'
            notes.append((s // q, (t - s) // q, msg.note))
    notes.sort()
    return notes, tempo


def from_codes(text):
    """A tune as the board prints it: 'pitch.length ...', 1 a rest (composer_gumbel.c)."""
    notes, s = [], 0
    for tok in text.split():
        p, d = map(int, tok.split('.'))
        if p != 1:
            notes.append((s, d, p))
        s += d
    return notes


def find_mode(notes):
    fin = notes[-1][2] % 12
    h = [0] * 12
    for s, d, p in notes:
        h[(p - fin) % 12] += d
    sec = 1 if h[1] > h[2] else 2
    thi = 3 if h[3] > h[4] else 4
    name = MODES[(sec, thi)] if h[3] + h[4] else 'few tones'
    fourth = 5 if h[5] >= h[6] else 6
    sixth = (9 if h[9] > h[8] else 8) if h[8] + h[9] else (9 if thi == 4 and sec == 2 else 8)
    sev = (11 if h[11] > h[10] else 10) if h[10] + h[11] else 10
    return dict(final=fin, name=name, scale=[0, sec, thi, fourth, 7, sixth, sev])


def accent(w, pos):
    return w.get(pos, 15 if pos % 2 == 0 else 0)


def meter_rule(notes):
    """arrange.py's find_meter, in integers: its scores x 100 x the tune's length,
    so the same meter and pickup come out, ties to the first."""
    end = notes[-1][0] + notes[-1][1]
    tot = sum(d for s, d, p in notes)
    best = None
    for name in METER_IDS:
        bar, w, prior = METERS[name]
        for off in range(bar):
            sc = sum(d * accent(w, (s + off) % bar) for s, d, p in notes)
            fs = (notes[-1][0] + off) % bar
            bonus = 25 if fs == 0 else 10 if accent(w, fs) >= 50 else 0
            bonus += 10 if (end + off) % bar == 0 else 0
            sc += (bonus + prior) * tot
            if best is None or sc > best[0]:
                best = (sc, name, off)
    return best[1], best[2]


def chords_of(scale):
    out = []
    for deg in (0, 3, 6, 4, 1, 5):      # 1, 4, 7, 5, 2, 6
        r, t, f = scale[deg], scale[(deg + 2) % 7], scale[(deg + 4) % 7]
        if (f - r) % 12 == 7 and (t - r) % 12 in (3, 4):
            out.append((r, (t - r) % 12))
    return out


def lead_shift(role, notes):
    """A lead's octave against the print: the cello and the male voice an
    octave down; the clarinet too, in its low register, when the tune then
    stays at D3 or above."""
    if role == 'clarinet':
        return -12 if min(p for _, _, p in notes) - 12 >= CLAR_LOW else 0
    return OCT.get(role, 0)


def phrases(notes):
    """A phrase id per note: a line ends on a long note (6 sixteenths or more)."""
    ids, k = [], 0
    for i, (s, d, p) in enumerate(notes):
        ids.append(k)
        if d >= 6 and i < len(notes) - 1:
            k += 1
    return ids


class Tune:
    def __init__(self, notes, tempo, meter='rule', name='tune'):
        self.name = name
        self.notes, self.tempo = notes, tempo
        self.mode = find_mode(notes)
        if meter == 'rule':
            self.meter, self.off = meter_rule(notes)
        elif meter == 'model':
            import downbeat
            self.meter, self.off = downbeat.predict(notes)
        else:
            m, o = meter.split(':')
            self.meter, self.off = m, int(o)
        self.bar = METERS[self.meter][0]
        end = notes[-1][0] + notes[-1][1]
        self.bars = -(-(end + self.off) // self.bar)
        self.chords = chords_of(self.mode['scale'])
        self.harm = self.harmony()

    def harmony(self):
        """A chord a bar, by the melody notes in it, scores x 10; the tonic at the end."""
        bar, out, prev = self.bar, [], (0, self.mode['scale'][2])
        fin_bar = (self.notes[-1][0] + self.off) // bar
        long_end = set((s + self.off) // bar for s, d, p in self.notes[:-1] if d >= 6)
        for b in range(self.bars):
            lo, hi = b * bar, (b + 1) * bar
            if b == fin_bar:
                out.append(((0, self.mode['scale'][2]), False))
                continue
            best = None
            for ch in self.chords:
                pcs = {ch[0], (ch[0] + ch[1]) % 12, (ch[0] + 7) % 12}
                sc = 0
                for s, d, p in self.notes:
                    a, e = s + self.off, s + self.off + d
                    ov = min(e, hi) - max(a, lo)
                    if ov <= 0:
                        continue
                    strong = a % bar == 0 or a < lo
                    rel = (p - self.mode['final']) % 12
                    if rel in pcs:
                        sc += ov * (15 if strong else 10)
                    else:
                        sc -= ov * (9 if strong else 6)      # -0.6 x the weight
                sc += 15 if ch[0] == 0 else 0
                sc += 4 if ch == prev else 0
                if best is None or sc > best[0]:
                    best = (sc, ch)
            prev = best[1]
            out.append((prev, b in long_end or b == fin_bar - 1))
        return out


# ---------------------------------------------------------------- the notes
class Note:
    """One note of a part: on and length in ticks, its swell and vibrato.
    vib_stop: ticks after on where the vibrato ends (the next note comes)."""
    __slots__ = ('t', 'dur', 'part', 'pitch', 'vel', 'swell', 'vib', 'vib_stop')

    def __init__(self, t, dur, part, pitch, vel, swell=SW_FLAT, vib=VIB_NONE, vib_stop=0):
        self.t = max(0, t)
        self.dur = max(20, dur)
        self.part = part
        self.pitch = pitch
        self.vel = max(1, min(127, vel))
        self.swell, self.vib, self.vib_stop = swell, vib, vib_stop

    def line(self):
        return (f'{self.t} {PARTS[self.part]} {self.pitch} {self.vel} {self.dur} '
                f'{self.swell} {self.vib} {self.vib_stop}')


def low_pitch(rel, final, lo, hi):
    pc = (final + rel) % 12
    p = lo + (pc - lo) % 12
    return p if p <= hi else p - 12


class Arranger:
    """The rules, part by part. Each part draws from its own stream, in its
    own time order: the board makes the same notes bar by bar."""

    def __init__(self, tune, version, seed):
        self.tune, self.version = tune, version
        self.rng = {p: Rng(part_seed(seed, version, PART[p])) for p in PARTS}
        self.out = []

    def note(self, *a, **k):
        self.out.append(Note(*a, **k))

    # the lead: the tune as given, loudness by phrase and beat, legato, swells, vibrato
    def lead(self, role, t0, hold_end):
        tune, rng = self.tune, self.rng[role]
        notes, bar, off = tune.notes, tune.bar, tune.off
        w = METERS[tune.meter][1]
        ph = phrases(notes)
        plen = {k: ph.count(k) for k in set(ph)}
        pidx = {}
        med = sorted(p for s, d, p in notes)[len(notes) // 2]
        bowed, sung = role == 'cello', role in VOICES
        sh = lead_shift(role, notes)
        base = 78 if bowed else 80
        vib = VIB_CELLO if bowed else VIB_VOICE if sung else VIB_CLARINET
        dmin = 4 if bowed or sung else 6
        on_next = t0 + (notes[0][0] + off) * SIX          # the first note: no play
        for i, (s, d, p) in enumerate(notes):
            last = i == len(notes) - 1
            start = on_next
            if not last:                                # the next onset, for legato
                on_next = t0 + (notes[i + 1][0] + off) * SIX + rng.hum(38, 5)
            k = ph[i]
            j = pidx.get(k, 0)
            pidx[k] = j + 1
            pos = (s + off) % bar
            v16 = base * 16 + ((12 * 16 * sin_half(2 * j + 1, 2 * plen[k]) + 8192) >> 14)
            v16 += 16 * (7 if pos == 0 else 3 if accent(w, pos) >= 50 else -4 if pos % 2 else 0)
            v16 += (16 * 6 * (p - med)) // 10 + (48 if d >= 4 else 0)   # 0.6 a semitone, floored
            v16 += 16 * rng.spread(3) - (48 if last else 0)
            nominal = t0 + (s + off + d) * SIX
            if last and hold_end:
                end = hold_end
            elif not last and notes[i + 1][0] == s + d:
                end = on_next + (16 if notes[i + 1][2] != p else -24)    # legato, re-tongue
            else:
                end = nominal - 12
            if last and hold_end:
                swell = SW_FADE
            elif d >= 4:
                swell = SW_LEAD
            else:
                swell = SW_STEADY
            v, stop = VIB_NONE, 0
            if d >= dmin or (last and hold_end):
                v, stop = vib, (end if last else on_next) - 6 - start
            self.note(start, end - start, PART[role], p + sh, v16 >> 4, swell, v, stop)

    def strokes(self, part, pitch, hits, end, until):
        """A tremolo's strokes, hits [(tick, velocity)]: each rings until the
        next one starts, the last until end; each strikes the open courses."""
        ts = [t for t, _ in hits] + [end]
        for k, (t, v) in enumerate(hits):
            self.note(t, ts[k + 1] - t, part, pitch, v)
            self.courses(part, t, v, until)

    def courses(self, part, t, vel, until):
        """The open courses a stroke strikes: the low final, its octave, the
        fifth above. until: by when the next stroke comes (None: the part's
        last note); the board cuts a course there, where it is struck again."""
        low = 43 + (self.tune.mode['final'] - 43) % 12
        for k, (iv, _) in enumerate(COURSES):
            self.note(t, until - t if until else RING, part, low + iv, vel, SW_COURSE + k)

    def saz_until(self, nxt, t0, i):
        """For note i of a saz part: by when its next note's first stroke comes.
        nxt: the next pass's start, if the part plays there too."""
        tune = self.tune
        if i + 1 < len(tune.notes):
            return t0 + (tune.notes[i + 1][0] + tune.off) * SIX + HUM_MAX
        return nxt + (tune.notes[0][0] + tune.off) * SIX + HUM_MAX if nxt else None

    # the saz under a lead: the tune an octave down, a tremolo on long notes
    def saz(self, t0, soft, hold_end, nxt):
        tune, rng = self.tune, self.rng['saz']
        w = METERS[tune.meter][1]
        for i, (s, d, p) in enumerate(tune.notes):
            a = t0 + (s + tune.off) * SIX
            last = i == len(tune.notes) - 1
            until = self.saz_until(nxt, t0, i)
            if d >= 4 and not (last and hold_end):
                ln = d * SIX
                n = tremolo(tune.tempo, ln)
                hits = []
                for k in range(n):
                    j = k * ln // (n * SIX)                      # the sixteenth it falls in
                    down = (s + tune.off + j) % tune.bar == 0 and (k == 0 or (k - 1) * ln // (n * SIX) < j)
                    v = (60 if k == 0 else 50 if k % 2 == 0 else 43) + (5 if down else 0)
                    t = a + k * ln // n + rng.hum(48, 6)
                    hits.append((t, v - soft + rng.spread(3)))
                self.strokes(PART['saz'], p - 12, hits, a + ln - 14, until)
            else:
                pos = (s + tune.off) % tune.bar
                v = 54 + (6 if pos == 0 else 2 if accent(w, pos) >= 50 else 0)
                dur = (hold_end - a) if (last and hold_end) else d * SIX - 14
                t = a + rng.hum(48, 6)
                v += rng.spread(3) - soft
                self.note(t, dur, PART['saz'], p - 12, v)
                self.courses(PART['saz'], t, v, until)

    # the saz as the lead: an octave down, a long note trembles (TREM strokes a second)
    def saz_lead(self, t0, hold_end, nxt):
        tune, rng = self.tune, self.rng['sazlead']
        w = METERS[tune.meter][1]
        ph = phrases(tune.notes)
        plen = {k: ph.count(k) for k in set(ph)}
        pidx = {}
        for i, (s, d, p) in enumerate(tune.notes):
            k = ph[i]
            j = pidx.get(k, 0)
            pidx[k] = j + 1
            a = t0 + (s + tune.off) * SIX + (rng.hum(38, 5) if i else 0)
            pos = (s + tune.off) % tune.bar
            v16 = 78 * 16 + ((8 * 16 * sin_half(2 * j + 1, 2 * plen[k]) + 8192) >> 14)
            v16 += 16 * (7 if pos == 0 else 3 if accent(w, pos) >= 50 else 0)
            held = i == len(tune.notes) - 1 and hold_end
            ln = max(d * SIX, hold_end - a) if held else d * SIX
            n = tremolo(tune.tempo, ln) if d >= 4 or held else 1
            hits = []
            for q in range(n):
                vq = v16 if q == 0 else v16 - 16 * (14 if q % 2 else 8)
                if held:
                    vq -= (16 * 30 * q) // n                 # dying away, floored
                t = a + q * ln // n + (rng.hum(48, 6) if q else 0)
                hits.append((t, (vq >> 4) + rng.spread(3)))
            self.strokes(PART['sazlead'], p - 12, hits, a + ln - 14, self.saz_until(nxt, t0, i))

    def chord_tone(self, ch, lo, hi, prefer):
        iv = (0, ch[1], 7)[prefer]
        return low_pitch((ch[0] + iv) % 12, self.tune.mode['final'], lo, hi)

    # the second clarinet: a held chord tone a bar, soft swells
    def counter(self, t0, lo, hi):
        tune, rng = self.tune, self.rng['clar2']
        bt = tune.bar * SIX
        prev = None
        for b, (ch, cad) in enumerate(tune.harm):
            p = self.chord_tone(ch, lo, hi, 0 if cad else 1)
            if prev is not None and abs(p - prev) > 7:
                p += -12 if p > prev else 12
                if not lo <= p <= hi:
                    p = self.chord_tone(ch, lo, hi, 2)
            prev = p
            a = t0 + b * bt + rng.hum(38, 5)
            self.note(a, bt - 24, PART['clar2'], p, 56 + rng.spread(3), SW_COUNTER)

    # the clarinet answering: a sixth below the lead's long note, up and away
    def answer(self, t0, lo, hi):
        tune, rng = self.tune, self.rng['clar2']
        scale = [(tune.mode['final'] + x) % 12 for x in tune.mode['scale']]
        for s, d, p in tune.notes[:-1]:
            if d < 6:
                continue
            q = p - 8
            while q % 12 not in scale:
                q -= 1
            while q < lo:
                q += 12
            while q > hi:
                q -= 12
            a = t0 + (s + tune.off + 1) * SIX + rng.hum(38, 5)
            self.note(a, (d - 1) * SIX - 30, PART['clar2'], q, 62 + rng.spread(3), SW_ANSWER)

    def drums(self, b0, kind):
        rng, bar, pt = self.rng['drums'], self.tune.bar, PART['drums']

        def hit(pos, key, v):         # v in 1/16
            t = b0 + pos * SIX + rng.hum(32, 4)
            self.note(t, SIX, pt, key, (v >> 4) + rng.spread(4))

        def dum(pos, v):
            hit(pos, DUM, 16 * v)
            hit(pos, DUM_LOW, (16 * 35 * v) // 100)
        def tek(pos, v16):
            hit(pos, TEK, v16)
            hit(pos, JINGLE, (38 * v16) // 100)
        if kind == 'end':
            dum(0, 80)
            hit(0, JINGLE, 16 * 34)
            return
        if kind == 'fill':
            dum(0, 74)
            start = bar // 2
            for k in range(start, bar):
                tek(k, 16 * 40 + (16 * 30 * (k - start)) // max(1, bar - start - 1))
            return
        pat = {'2/4': [(0, 'd', 74), (4, 't', 56), (6, 't', 42)],
               '3/4': [(0, 'd', 74), (4, 't', 54), (8, 't', 50), (10, 't', 34)],
               '4/4': [(0, 'd', 74), (4, 't', 54), (8, 't', 48), (12, 't', 54), (14, 't', 36)],
               '7/8': [(0, 'd', 74), (4, 't', 54), (8, 't', 52), (11, 't', 36)]}[self.tune.meter]
        for pos, kd, v in pat:
            dum(pos, v) if kd == 'd' else tek(pos, 16 * v)

    def def2(self, total_bars, harm):
        rng, bar, pt = self.rng['def2'], self.tune.bar, PART['def2']

        def hit(b0, pos, key, v16):
            t = b0 + pos * SIX + rng.hum(32, 4)
            self.note(t, SIX, pt, key, (v16 >> 4) + rng.spread(4))
        last_roll = -9
        half = bar // 2
        for b in range(INTRO, total_bars - 2):
            b0 = b * bar * SIX
            cad = harm[b][1] if b < len(harm) else False
            hit(b0, 0, DUM, 16 * 50)
            for pos in range(2, bar, 4):
                hit(b0, pos, JINGLE, 16 * (46 if pos == 2 else 40))
            if cad and b - last_roll >= 4 and b < total_bars - 3:
                last_roll = b
                for k, pos in enumerate(range(half, bar)):
                    hit(b0, pos, TEK, 16 * 34 + (16 * 30 * k) // max(1, half - 1))
                    hit(b0, pos, JINGLE, 16 * 26 + (16 * 14 * k) // max(1, half - 1))

    def drone(self, nbars, harm, vel):
        tune, rng = self.tune, self.rng['drone']
        bt = tune.bar * SIX
        seq = [harm[b][0][0] if b < len(harm) and harm[b][1] else 0 for b in range(nbars)]
        b = 0
        while b < nbars:
            r = seq[b]
            n = 1
            while b + n < nbars and seq[b + n] == r and n < 2:
                n += 1
            root = low_pitch(r, tune.mode['final'], 41, 52)
            for p in (root, root + 7):
                t = b * bt + rng.hum(38, 5)
                self.note(t, n * bt - 30, PART['drone'], p, vel + rng.spread(3))
            b += n

    def bass(self, t0):
        tune, rng = self.tune, self.rng['bass']
        bt = tune.bar * SIX
        pat = {'2/4': [(0, 0), (4, 7)], '3/4': [(0, 0), (4, 7), (8, 7)],
               '4/4': [(0, 0), (8, 7)], '7/8': [(0, 0), (4, 7), (8, 0)]}[tune.meter]
        for b, ((r, _), cad) in enumerate(tune.harm):
            root = low_pitch(r, tune.mode['final'], 36, 47)
            for pos, iv in pat:
                p = root + iv if root + iv <= 50 else root + iv - 12
                t = t0 + b * bt + pos * SIX + rng.hum(38, 5)
                self.note(t, 3 * SIX + SIX // 2, PART['bass'], p, (72 if pos == 0 else 58) + rng.spread(3))

    def arrange(self):
        tune, v = self.tune, self.version
        bt = tune.bar * SIX
        passes = PASSES[v]
        nb = tune.bars
        total_bars = INTRO + nb * len(passes) + 1          # + the held ending bar
        end_t = total_bars * bt - 30
        tonic = ((0, tune.mode['scale'][2]), False)
        harm_all = [tonic] * INTRO
        saz_soft = [(6 if inst == 'cello' else 0) if v == 3 else          # the saz under it, how soft
                    10 if (inst == 'clarinet' and v in (1, 5)) or inst == 'female' else None
                    for inst in passes]
        for k, inst in enumerate(passes):
            t0 = (INTRO + k * nb) * bt
            hold = end_t if k == len(passes) - 1 else None
            more = k + 1 < len(passes)          # the next pass, if the same saz part plays there
            if inst == 'sazlead':
                self.saz_lead(t0, hold, t0 + nb * bt if more and passes[k + 1] == 'sazlead' else None)
            else:
                self.lead(inst, t0, hold)
            if saz_soft[k] is not None:
                self.saz(t0, saz_soft[k], hold, t0 + nb * bt if more and saz_soft[k + 1] is not None else None)
            if v >= 3:
                self.bass(t0)
            if v == 2:
                self.counter(t0, 62, 74)
            if (v == 5 and inst == 'sazlead') or inst == 'male':
                self.answer(t0, 62, 74)
            harm_all += tune.harm
        harm_all.append(tonic)
        if v >= 3:
            self.note((total_bars - 1) * bt, bt - 30, PART['bass'], low_pitch(0, tune.mode['final'], 36, 47), 70)
        self.drone(total_bars, harm_all, 46 if v >= 3 else 52)
        for b in range(total_bars):
            self.drums(b * bt, 'end' if b == total_bars - 1 else 'fill' if b == total_bars - 2 else 'beat')
        if v in (3, 4):
            self.def2(total_bars, harm_all)
        self.out.sort(key=lambda n: (n.t, n.part, n.pitch))
        return self.out, total_bars


def arrange(tune, version, seed):
    return Arranger(tune, version, seed).arrange()


# ---------------------------------------------------------------- output
def course_cut(notes):
    """Each note's length as the board plays it: an open course ends where it
    is struck again (the board gives it its voice back)."""
    out, nxt = {}, {}
    for n in sorted(notes, key=lambda n: -n.t):
        key = (n.part, n.swell) if n.swell >= SW_COURSE else None
        out[id(n)] = min(n.dur, nxt[key] - n.t) if key in nxt else n.dur
        if key:
            nxt[key] = n.t
    return out


def write_midi(tune, notes, path):
    """The notes as MIDI, a track a part and one an open course (no swells or
    vibrato: those are the board's)."""
    import mido
    mf = mido.MidiFile(type=1, ticks_per_beat=TPB)
    num, den = map(int, tune.meter.split('/'))
    meta = mido.MidiTrack()
    meta += [mido.MetaMessage('set_tempo', tempo=tune.tempo, time=0),
             mido.MetaMessage('time_signature', numerator=num, denominator=den, time=0)]
    mf.tracks.append(meta)
    dur = course_cut(notes)
    for k, role in enumerate(PARTS):
        ch = 9 if role in ('drums', 'def2') else k if k < 9 else k + 1
        for c in range(1 + (len(COURSES) if role in SAZ else 0)):
            ev = []
            for n in notes:
                track = n.swell - SW_COURSE + 1 if n.swell >= SW_COURSE else 0    # 0: the part's own
                if n.part == k and track == c:
                    ev.append((n.t, 1, mido.Message('note_on', channel=ch, note=n.pitch, velocity=n.vel)))
                    ev.append((n.t + dur[id(n)], 0, mido.Message('note_off', channel=ch, note=n.pitch, velocity=0)))
            if not ev:
                continue
            mt = mido.MidiTrack()
            mt.append(mido.MetaMessage('track_name', name=role if c == 0 else f'{role}-course{c - 1}', time=0))
            now = 0
            for t, o, msg in sorted(ev, key=lambda e: (e[0], e[1])):
                mt.append(msg.copy(time=t - now))
                now = t
            mf.tracks.append(mt)
    mf.save(path)


def tune_of(path, meter):
    notes, tempo = load(path)
    return Tune(notes, tempo, meter, os.path.splitext(os.path.basename(path))[0])


def name_seed(name, version):
    return zlib.crc32(f'{name}-{version}'.encode())


def cmd_events(a):
    tune = tune_of(a.tune, a.meter)
    seed = a.seed if a.seed is not None else name_seed(tune.name, a.version)
    notes, bars = arrange(tune, a.version, seed)
    print(f'# {tune.name} version {a.version} seed {seed}: {tune.meter} pickup-off {tune.off}, '
          f'{bars} bars, {len(notes)} notes')
    for n in notes:
        print(n.line())


def cmd_midi(a):
    tune = tune_of(a.tune, a.meter)
    seed = a.seed if a.seed is not None else name_seed(tune.name, a.version)
    notes, _ = arrange(tune, a.version, seed)
    write_midi(tune, notes, a.out)


# ---------------------------------------------------------------- the checks
def track_notes(tr):
    """A MIDI track's notes: (on, pitch, length, velocity) in ticks."""
    t, on, ns = 0, {}, []
    for m in tr:
        t += m.time
        if m.type == 'note_on' and m.velocity:
            on.setdefault(m.note, []).append((t, m.velocity))
        elif m.type in ('note_on', 'note_off') and on.get(m.note):
            s, v = on[m.note].pop(0)
            ns.append((s, m.note, t - s, v))
    return sorted(ns)


def strikes(path, ref=None):
    """A MIDI file's notes per part. ref: arrange.py, whose render adds the
    saz parts' open courses (arrange.courses): those too, as 'saz-course0' .."""
    import mido
    mf = mido.MidiFile(path)
    out = {}
    for tr in mf.tracks[1:]:
        if not tr or tr[0].type != 'track_name':
            continue
        out[tr[0].name] = track_notes(tr)
        if ref and tr[0].name in SAZ and out[tr[0].name]:
            for k, (iv, _) in enumerate(COURSES):
                out[f'{tr[0].name}-course{k}'] = track_notes(ref.courses(tr, iv))
    return out


SAZ = ('saz', 'sazlead')
ROLES = [r for p in PARTS for r in [p] + ([f'{p}-course{k}' for k in range(len(COURSES))] if p in SAZ else [])]
# how far a stroke may lie from arrange.py's: each side's clamps (a stroke 6 ticks, the
# lead's note 5), and arrange.py's int()
SAZ_DT = {'saz': 2 * 6 + 1, 'sazlead': 2 * (5 + 6) + 1}


def cmd_check(a):
    """Each tune, each version: arrange.py's float MIDI against the twin's notes.
    Per part: the same notes on the same sixteenths, at the same pitches; each
    onset off its sixteenth by no more than arrange.py's own clamp; velocity
    and length, how far apart. The saz's tremolo strokes lie between the
    sixteenths: the same strokes in time order, each near arrange.py's. The
    stroke count: tremolo() as arrange.py's, every length up to 4 bars of 4/4."""
    sys.path.insert(0, os.path.join(LAB, 'arrangements'))
    import arrange as ref
    from dsp import SAZ_COURSES, saz_low_final
    tmp = tempfile.mkdtemp(prefix='arranger-')
    ref.SB_ROLES.update(PARTS)
    bad, per = [], {}
    if [tuple(c) for c in SAZ_COURSES] != list(COURSES) or \
            any(saz_low_final(f) != 43 + (f - 43) % 12 for f in range(12)):
        bad.append(f'open courses {COURSES}, arrange.py\'s {SAZ_COURSES}')
    for path in sorted(glob.glob(os.path.join(a.tunes, '*.mid'))):
        ft = ref.Tune(path)
        tune = tune_of(path, 'rule')
        if (ft.meter['name'], ft.off) != (tune.meter, tune.off):
            bad.append(f'{tune.name}: meter {ft.meter["name"]}:{ft.off} against {tune.meter}:{tune.off}')
        if ft.harm != tune.harm:
            bad.append(f'{tune.name}: harmony differs')
        miss = [x for x in range(1, 4 * 16 * SIX) if ref.tremolo(ft, x) != tremolo(tune.tempo, x)]
        if miss:
            bad.append(f'{tune.name}: tremolo strokes differ, {len(miss)} lengths, the first {miss[0]} ticks')
        mspt = tune.tempo / 1000 / TPB
        for v in PASSES:
            fp = os.path.join(tmp, 'float.mid')
            ref.arrange(ft, v, 104, seed=zlib.crc32(f'{ft.name}-{v}'.encode())).save(fp)
            ip = os.path.join(tmp, 'int.mid')
            write_midi(tune, arrange(tune, v, name_seed(tune.name, v))[0], ip)
            fa = {r: ns for r, ns in strikes(fp, ref).items() if ns}
            ia = strikes(ip)
            if set(fa) != set(ia):
                bad.append(f'{tune.name}-{v}: parts {sorted(fa)} against {sorted(ia)}')
                continue
            key = lambda e: (round(e[0] / SIX), e[1], e[0])
            for role in fa:
                st = per.setdefault(role, dict(n=0, ft=0, it=0, dv=0, sv=0, dd=[]))
                saz = role.split('-')[0]
                if saz in SAZ:           # tremolo strokes lie off the grid: paired in time order
                    f, i = sorted(fa[role]), sorted(ia[role])
                    if [e[1] for e in f] != [e[1] for e in i]:
                        bad.append(f'{tune.name}-{v} {role}: strokes or pitches differ')
                        continue
                    dt = max(abs(x[0] - y[0]) for x, y in zip(f, i))
                    st['ft'] = max(st['ft'], dt)
                    if dt > SAZ_DT[saz]:
                        bad.append(f'{tune.name}-{v} {role}: a stroke {dt} ticks from arrange.py\'s')
                elif [key(e)[:2] for e in sorted(fa[role], key=key)] != \
                        [key(e)[:2] for e in sorted(ia[role], key=key)]:
                    bad.append(f'{tune.name}-{v} {role}: grid or pitches differ')
                    continue
                else:
                    f, i = sorted(fa[role], key=key), sorted(ia[role], key=key)
                for x, y in zip(f, i):
                    st['n'] += 1
                    if saz not in SAZ:
                        st['ft'] = max(st['ft'], abs(x[0] - round(x[0] / SIX) * SIX))
                        st['it'] = max(st['it'], abs(y[0] - round(y[0] / SIX) * SIX))
                    st['dv'] = max(st['dv'], abs(x[3] - y[3]))
                    st['sv'] += y[3] - x[3]
                    st['dd'].append(abs(x[2] - y[2]) * mspt)
    for f in glob.glob(os.path.join(tmp, '*.mid')):
        os.remove(f)
    os.rmdir(tmp)
    ms = 832000 / 1000 / TPB
    print(f'{"part":16s} {"notes":>6s}  {"off the grid, ticks: float":>27s} {"twin":>5s}  '
          f'{"velocity: mean, worst":>21s}  {"length, ms: median, worst":>25s}')
    total = 0
    for role in ROLES:
        if role not in per:
            continue
        st = per[role]
        dd = sorted(st['dd'])
        total += st['n']
        saz = role.split('-')[0] in SAZ
        grid = f'{st["ft"]:27d} {st["it"]:5d}' if not saz else f'{"strokes, at most":>21s} {st["ft"]:2d} off'
        print(f'{role:16s} {st["n"]:6d}  {grid}  {st["sv"] / st["n"]:+13.2f} {st["dv"]:7d}'
              f'  {dd[len(dd) // 2]:17.1f} {dd[-1]:7.1f}')
        if not saz and st['it'] > st['ft']:
            bad.append(f'{role}: {st["it"]} ticks off the grid, arrange.py {st["ft"]}')
    print(f'check: {total} notes, {len(PASSES)} versions of each tune; a tick is {ms:.2f} ms at 72 a minute')
    print(f'check: the saz\'s strokes and open courses in time order, each at most {SAZ_DT["saz"]} '
          f'ticks (saz) or {SAZ_DT["sazlead"]} (lead) from arrange.py\'s')
    if bad:
        print('check: FAIL\n  ' + '\n  '.join(bad))
        sys.exit(1)
    print('check: PASS')


def cmd_table(a):
    """The board's tables: arrange_table.h (the sine)."""
    rows = [', '.join(f'{v:6d}' for v in SIN[k:k + 8]) for k in range(0, 256, 8)]
    body = ',\n    '.join(rows)
    text = f'''// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// Made by 1.labs/22.soundmind/LAB_9---Arranger/arranger.py table: do not edit.
// sin(2 pi k / 256), Q14: the arranger's swells and vibrato (arrange.h).

#ifndef ARRANGE_TABLE_H
#define ARRANGE_TABLE_H

#include <stdint.h>

static const int16_t arr_sin[256] = {{
    {body}}};

#endif  // ARRANGE_TABLE_H
'''
    with open(a.out, 'w', newline='\n') as f:
        f.write(text)
    print(f'table: {a.out}')


def write_tune(tune, path, meter):
    """A tune for arrange_native: tempo, the meter (rule, the model's weights,
    or fixed), the notes."""
    with open(path, 'w') as f:
        f.write(f'tempo {tune.tempo}\n')
        if meter == 'rule':
            f.write('meter rule\n')
        elif meter == 'model':
            import downbeat
            f.write('weights ' + ' '.join(map(str, downbeat.weights())) + '\n')
        else:
            f.write(f'meter {METER_IDS.index(tune.meter)} {tune.off}\n')
        for s, d, p in tune.notes:
            f.write(f'{s} {d} {p}\n')


def cmd_tune(a):
    write_tune(tune_of(a.tune, a.meter), a.out, a.meter)


def cmd_native(a):
    """arrange.h on the PC (arrange_native.c) against the twin: each tune,
    each version, a few seeds; the notes must be the same, line for line;
    then the voice choice, when all the voices are busy (check_take)."""
    import subprocess
    tmp = tempfile.mkdtemp(prefix='arranger-')
    exe = os.path.join(tmp, 'arrange_native')
    inc = os.path.join(LAB, '..', '..', '4.sw', 'examples')
    subprocess.run(['gcc', '-O2', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-I', inc, '-o', exe,
                    os.path.join(HERE, 'arrange_native.c')], check=True)
    runs = notes = 0
    bad = []
    for path in sorted(glob.glob(os.path.join(a.tunes, '*.mid'))):
        meters = ['rule', 'model', '3/4:5', '4/4:3', '7/8:2']
        for meter in meters:
            tune = tune_of(path, meter)
            tp = os.path.join(tmp, 'tune.txt')
            write_tune(tune, tp, meter)
            for v in PASSES:
                for seed in (1, 2, name_seed(tune.name, v)):
                    want = sorted(n.line() for n in arrange(tune, v, seed)[0])
                    out = subprocess.run([exe, tp, str(v), str(seed)], check=True, capture_output=True,
                                         text=True).stdout.splitlines()
                    got = sorted(l for l in out if not l.startswith('#'))
                    runs += 1
                    notes += len(want)
                    if got != want:
                        diff = next((w, g) for w, g in zip(want + [''], got + ['']) if w != g)
                        bad.append(f'{tune.name} {meter} v{v} seed {seed}: {len(want)} notes against '
                                   f'{len(got)}; first: {diff}')
    bad += check_take(exe, tmp)
    for f in os.listdir(tmp):
        os.remove(os.path.join(tmp, f))
    os.rmdir(tmp)
    print(f'native: {runs} arrangements, {notes} notes; arrange.h on the PC against the twin')
    if bad:
        print('native: FAIL\n  ' + '\n  '.join(bad[:10]))
        sys.exit(1)
    print('native: PASS, note for note')


# ---------------------------------------------------------------- the board
RATE_NUM, RATE_DEN = 168750, 7          # the board's sample rate: 108 MHz / 4480
SEMI = (65536, 69433, 73562, 77936, 82570, 87480, 92682, 98193, 104032, 110218, 116772, 123715)
VIB = ((0, 0, 0), (14, 56, 220), (12, 47, 250), (10, 50, 350))  # cents, 1/10 Hz, ms delay
MOD_EVERY = 24                          # samples between two swell and vibrato steps: 1 ms
VOICES_N = 32                           # the chip's voices (arranger.c, arrange.h's ARR_VOICES)
# an open course's swell: its dB under the stroke (whose swell is 100), loudness
# going with the swell squared
COURSE_SWELL = tuple(round(100 * 10 ** (db / 40)) for _, db in COURSES)    # 71, 35, 21


def board_bank(path):
    """BANK.BIN (bank2board.py): the parts (instrument, level), the
    instruments (first zone, zones, release fall), the zones (lo, hi, root,
    0, step0, start, stop, loop start, loop end) and the samples."""
    import struct
    import numpy as np
    d = open(path, 'rb').read()
    ni, nz, np_ = struct.unpack_from('<HHH', d, 4)
    at = 20
    parts = [struct.unpack_from('<BB', d, at + 4 * k) for k in range(np_)]
    at += 4 * np_
    insts = [struct.unpack_from('<HHH', d, at + 8 * k) for k in range(ni)]
    at += 8 * ni
    zones = [struct.unpack_from('<BBBBIIIII', d, at + 24 * k) for k in range(nz)]
    return parts, insts, zones, np.frombuffer(d[:len(d) // 2 * 2], '<i2').astype(int).tolist()


def board_swell(kind, x):
    """arranger.c's swell(): of 127, x 0 to 256 over the note."""
    if kind >= SW_COURSE:
        return COURSE_SWELL[kind - SW_COURSE]
    if kind == SW_STEADY:
        return 104
    if kind == SW_LEAD:
        return 92 + 20 * SIN[min(256, x * 256 // 230) // 2] // 16384
    if kind == SW_FADE:
        return 104 - 34 * x // 256
    if kind == SW_COUNTER:
        return 70 + 30 * SIN[x // 2] // 16384
    if kind == SW_ANSWER:
        return 60 + 50 * SIN[x // 2] // 16384
    return 100


def board_loud(level, sw):
    return (level * sw * sw + 8064) // 16129


def board_sound(bank, inst, key):
    """arranger.c's sound_of(): (start, stop, loop start, loop end), step."""
    _, insts, zones, _ = bank
    z0, nz, _ = insts[inst]
    z = z0
    while z < z0 + nz - 1 and key > zones[z][1]:
        z += 1
    _, _, root, _, step0, start, stop, ls, le = zones[z]
    d = key - root
    r = SEMI[d % 12] << (d // 12) if d >= 0 else SEMI[d % 12] >> -(d // 12)
    loop = (ls, le) if le else (0, 0)
    return (start, stop) + loop, max(1, min(8191, (step0 * r + (1 << 21)) >> 22))


def board_samples(t, tempo):
    return t * tempo * RATE_NUM // (480 * 1000000 * RATE_DEN)


def native_notes(notes, version, seed, tempo, meter, off, bars=0):
    """arrange.h on the PC (arrange_native.c): the notes as dicts."""
    import subprocess
    tmp = tempfile.mkdtemp(prefix='arranger-')
    try:
        exe = os.path.join(tmp, 'arrange_native')
        subprocess.run(['gcc', '-O2', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-I',
                        os.path.join(LAB, '..', '..', '4.sw', 'examples'), '-o', exe,
                        os.path.join(HERE, 'arrange_native.c')], check=True)
        tp = os.path.join(tmp, 'tune.txt')
        with open(tp, 'w') as f:
            f.write(f'tempo {tempo}\nmeter {meter} {off}\nbars {bars}\n')
            f.writelines(f'{s} {d} {p}\n' for s, d, p in notes)
        out = subprocess.run([exe, tp, str(version), str(seed)], check=True, capture_output=True,
                             text=True).stdout.splitlines()
    finally:
        for fn in os.listdir(tmp):
            os.remove(os.path.join(tmp, fn))
        os.rmdir(tmp)
    keys = ('t', 'part', 'pitch', 'vel', 'dur', 'swell', 'vib', 'vib_stop')
    return [dict(zip(keys, [PART[x] if k == 1 else int(x) for k, x in enumerate(line.split())]))
            for line in out if not line.startswith('#')]


# how a note gets its voice (arrange.h's arr_take); from TAKE_FIFTH on, a
# sounding note is cut
TAKE_OWN, TAKE_FREE, TAKE_FIFTH, TAKE_KEY_UP, TAKE_OLDEST = range(5)
FIFTH = SW_COURSE + 2                       # the open fifth: the faintest course


def board_take(vs, n):
    """arrange.h's arr_take(): a voice for note n, and how. vs: the voices
    (key held, on still heard, t_on, t_off, level, part, swell)."""
    if n['swell'] >= SW_COURSE:                 # an open course struck again: its own
        for i, v in enumerate(vs):
            if v.part == n['part'] and v.swell == n['swell']:
                return i, TAKE_OWN
    oldest = up = None
    for i, v in enumerate(vs):
        if not v.key and not v.on:
            return i, TAKE_FREE
        if not v.key and (up is None or v.t_off < vs[up].t_off):
            up = i
        if oldest is None or v.t_on < vs[oldest].t_on:
            oldest = i
    fifths = [i for i, v in enumerate(vs) if v.swell == FIFTH]
    if fifths:                                  # all sound: the quietest fifth, the oldest
        return min(fifths, key=lambda i: (vs[i].level, vs[i].t_on, i)), TAKE_FIFTH
    return (up, TAKE_KEY_UP) if up is not None else (oldest, TAKE_OLDEST)


class BoardVoice:
    """A voice as board_take() reads it."""
    def __init__(self, t_on, key=True, on=True, level=50, part='clarinet', swell=SW_FLAT, t_off=None):
        self.t_on, self.t_off = t_on, t_on + 1000 if t_off is None else t_off
        self.key, self.on, self.level = key, on, level
        self.part, self.swell = PART[part], swell


def take_cases():
    """All the voices busy and one more note: (what, the voices, the note, the
    voice it must get, how)."""
    def busy(**change):                         # all held, the oldest first
        vs = [BoardVoice(10 * i) for i in range(VOICES_N)]
        for i, kw in change.items():
            vs[int(i[1:])] = BoardVoice(**kw)
        return vs
    fifth = dict(part='saz', swell=FIFTH, level=20)
    note = dict(part=PART['clarinet'], swell=SW_FLAT)
    return [
        ('one note more, a fifth sounds: the fifth', busy(v9=dict(t_on=30, **fifth)), note, 9, TAKE_FIFTH),
        ('two fifths: the quieter', busy(v3=dict(t_on=5, part='sazlead', swell=FIFTH, level=30),
                                         v12=dict(t_on=100, part='saz', swell=FIFTH, level=18)),
         note, 12, TAKE_FIFTH),
        ('two fifths as loud: the older', busy(v3=dict(t_on=40, **fifth), v12=dict(t_on=20, **fifth)),
         note, 12, TAKE_FIFTH),
        ('the fifth\'s key up: still the fifth', busy(v5=dict(t_on=1, key=False, t_off=2),
                                                     v9=dict(t_on=30, key=False, **fifth)),
         note, 9, TAKE_FIFTH),
        ('a voice silent: that one', busy(v9=dict(t_on=30, **fifth), v14=dict(t_on=0, key=False, on=False)),
         note, 14, TAKE_FREE),
        ('a fifth struck again: its own', busy(v2=dict(t_on=0, part='sazlead', swell=FIFTH, level=10),
                                              v9=dict(t_on=30, **fifth)),
         dict(part=PART['saz'], swell=FIFTH), 9, TAKE_OWN),
        ('no fifth: the oldest key up', busy(v5=dict(t_on=50, key=False, t_off=60),
                                            v7=dict(t_on=70, key=False, t_off=80)), note, 5, TAKE_KEY_UP),
        ('no fifth, all held: the oldest note', busy(), note, 0, TAKE_OLDEST),
    ]


def check_take(exe, tmp):
    """The voice choice, the twin's and arrange.h's on the PC, when all the
    voices are busy: a sounding fifth goes first."""
    import subprocess
    cases = take_cases()
    path = os.path.join(tmp, 'take.txt')
    with open(path, 'w') as f:
        for _, vs, n, _, _ in cases:
            f.writelines(f'{v.t_on} {v.t_off} {v.level} {int(v.key)} {int(v.on)} {v.part} {v.swell}\n'
                         for v in vs)
            f.write(f'note {n["part"]} {n["swell"]}\n')
    out = subprocess.run([exe, 'take', path], check=True, capture_output=True, text=True).stdout.split('\n')
    bad = []
    for (what, vs, n, want, how), line in zip(cases, out):
        twin, c = board_take(vs, n), tuple(map(int, line.split()))
        if twin != (want, how) or c != (want, how):
            bad.append(f'{what}: voice {want} ({how}), the twin {twin}, arrange.h {c}')
        print(f'take: {what:40s} voice {want:2d}  twin {"ok" if twin == (want, how) else "BAD"}  '
              f'arrange.h {"ok" if c == (want, how) else "BAD"}')
    return bad


def board_run(notes, bank, tempo, taken=None):
    """arranger.c's play() and the chip's voices (wavetable_model.sv), sample
    by sample: the orders it gives and the samples the chip makes. The
    firmware starts each note on its sample, not up to 8 samples late.
    taken: a dict, counts how the notes got their voices (TAKE_*)."""
    parts, insts, _, ram = bank
    notes = sorted(notes, key=lambda n: n['t'])

    class V:
        on = key = False
        k = frac = gain = step = rel = 0
        first = last = ls = le = 0
        t_on = t_off = vib_to = level = swell = vib = pitch = part = 0
        held_step = 0

    vs = [V() for _ in range(VOICES_N)]

    def addr(v, k):
        intro = v.le - v.first
        if not v.le or k < intro:
            return v.first + k
        return v.ls + (k - intro) % (v.le - v.ls)

    orders, out = [], []
    nxt, next_mod, now = 0, 0, 0
    while True:
        for i, v in enumerate(vs):                  # key up
            if v.key and now >= v.t_off:
                v.key = False
                orders.append((now, i, 1, 0, 0, 0))
        while nxt < len(notes) and board_samples(notes[nxt]['t'], tempo) <= now:
            n = notes[nxt]
            nxt += 1
            inst, plevel = parts[n['part']]
            (first, last, ls, le), step = board_sound(bank, inst, n['pitch'])
            i, how = board_take(vs, n)
            if taken is not None:
                taken[how] = taken.get(how, 0) + 1
            v = vs[i]
            v.part = n['part']
            v.t_on, v.t_off = now, now + board_samples(n['dur'], tempo)
            v.vib_to = now + board_samples(n['vib_stop'], tempo)
            v.level = (plevel * n['vel'] * n['vel'] + 8064) // 16129
            v.swell, v.vib, v.held_step = n['swell'], n['vib'], step
            lv = board_loud(v.level, board_swell(v.swell, 0))
            v.on = v.key = True
            v.k = v.frac = 0
            v.step, v.gain, v.rel = step, lv * 257, insts[inst][2]
            v.first, v.last, v.ls, v.le = first, last, ls, le
            orders.append((now, i, 0, step, lv, first))
        if now >= next_mod:                         # swell and vibrato
            for i, v in enumerate(vs):
                if not v.key or ((v.swell <= SW_STEADY or v.swell >= SW_COURSE) and v.vib == 0):
                    continue
                ln = v.t_off - v.t_on
                x = min(256, (now - v.t_on) * 256 // ln if ln else 0)
                step = v.held_step
                if v.vib:
                    frm = v.t_on + VIB[v.vib][2] * RATE_NUM // (1000 * RATE_DEN)
                    if frm <= now < v.vib_to:
                        ms = (now - frm) * 1000 * RATE_DEN // RATE_NUM
                        amp = VIB[v.vib][0] * min(ms, 350)
                        sine = SIN[(VIB[v.vib][1] * ms * 256 // 10000) & 255]
                        c16 = int(amp * sine / (350 * 1024))      # C: toward 0
                        step += (step * c16 * 606) >> 24
                lv = board_loud(v.level, board_swell(v.swell, x))
                v.step, v.gain = step, lv * 257
                orders.append((now, i, 2, step, lv, 0))
            next_mod = now + MOD_EVERY
        total = 0                                   # the sample
        for v in vs:
            if not v.on:
                continue
            adv = v.frac + v.step
            m = adv >> 10
            rem = m + 2 if v.le else v.last - v.first - v.k
            end = False
            if rem < m + 2:
                if rem < 2:
                    v.on = False
                    continue
                end = True
            s0, s1 = ram[addr(v, v.k)], ram[addr(v, v.k + 1)]
            total += ((s0 + (((s1 - s0) * v.frac + 512) >> 10)) * v.gain) >> 16
            v.k += m
            v.frac = adv & 1023
            if not v.key:
                v.gain = max(v.gain - v.rel, 0)
            if end or (not v.key and v.gain == 0):
                v.on = False
        out.append(max(-32767, min(32767, total)))
        now += 1
        if nxt == len(notes) and not any(v.on or v.key for v in vs):
            return orders, out


def board_tune(seed):
    """step 7's tune for a seed (gumbel.py tune: the board's own, checked
    by step 7's bench), as (start, length, pitch) in sixteenths."""
    import subprocess
    codes = subprocess.run([sys.executable, '-B', os.path.join(LAB, 'LAB_7---GumbelDraw', 'gumbel.py'),
                            'tune', str(seed)], check=True, capture_output=True, text=True).stdout
    return from_codes(' '.join(f'{max(1, int(p))}.{d}' for p, d in
                               (t.split('.') for t in codes.split())))


def cmd_render(a):
    """A tune as the board plays it, with the whole bank: step 7's tune,
    the downbeat model's meter, arrange.h's notes, the firmware's voices."""
    import wave
    import downbeat
    notes = board_tune(a.seed)
    m, off = downbeat.predict(notes)
    arr = native_notes(notes, a.version, a.seed, a.tempo, METER_IDS.index(m), off)
    _, out = board_run(arr, board_bank(a.bank), a.tempo)
    with wave.open(a.out, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(round(RATE_NUM / RATE_DEN))
        w.writeframes(b''.join(int(s).to_bytes(2, 'little', signed=True) for s in out))
    print(f'render: seed {a.seed} version {a.version}, {m} off {off}, {len(arr)} notes, '
          f'{len(out) * RATE_DEN / RATE_NUM:.1f} s: {a.out}')


def cmd_bench(a):
    """tb_lab_22_9's run against the PC: the board's weights are
    downbeat.py's on the same songs, its meter the model's, its tune
    gumbel.py's, and each note it played is arrange.h's note
    (arrange_native.c), as board_run starts it: the same recording,
    step and level, at most 1 ms later."""
    import re
    import downbeat
    log = open(os.path.join(a.out, 'tb_lab_22_9.log')).read()
    cfg = dict(re.findall(r'(\w+) (\d+)', open(os.path.join(a.out, 'sd', 'ARRANGE.TXT')).read()))
    w = [int(x) for x in re.search(r'arranger: weights (.*)', log).group(1).split()]
    codes = re.search(r'arranger: tune (.*)', log).group(1)
    m = re.search(r'arranger: seed (\d+) version (\d+) tempo (\d+) meter (\d+) off (\d+)', log)
    seed, version, tempo, meter, off = map(int, m.groups())
    t0 = int(re.search(r'arranger: starts at sample (\d+)', log).group(1))
    bad = []
    songs = downbeat.songs()[:int(cfg.get('songs', 9999))]
    want_w = downbeat.train(songs)
    if w != want_w:
        bad.append(f'weights {w}, downbeat.py {want_w}')
    notes = from_codes(codes)
    if notes != board_tune(seed):
        bad.append('the tune is not gumbel.py\'s')
    pm, poff = downbeat.predict(notes, w)
    if (METER_IDS.index(pm), poff) != (meter, off):
        bad.append(f'meter {meter} off {off}, the model {pm} {poff}')
    bank = board_bank(os.path.join(a.out, 'sd', 'BANK.BIN'))
    arr = native_notes(notes, version, seed, tempo, meter, off, int(cfg.get('bars', 0)))
    want, _ = board_run(arr, bank, tempo)
    base = 0x100000 // 2                                  # arranger.c's BANK_AT, in samples
    # notes on one sample may take their voices in another order: matched by sound
    free = [(t, step, lv, first + base) for t, v, what, step, lv, first in want if what == 0]
    plays = []
    for line in open(os.path.join(a.out, 'orders.txt')):
        tick, v, what, step, lv, first = map(int, line.split()[:6])
        if what == 0:
            plays.append((tick - t0, step, lv, first))
    n_want, worst = len(free), 0
    for got in plays:
        k = next((k for k, exp in enumerate(free)
                  if exp[1:] == got[1:] and 0 <= got[0] - exp[0] <= 24), None)
        if k is None:
            bad.append(f'a note at sample {got[0]}: step {got[1]}, level {got[2]}, recording '
                       f'{got[3]}: not the PC\'s')
            continue
        worst = max(worst, got[0] - free.pop(k)[0])
    if free:
        bad.append(f'{len(free)} of the PC\'s notes not played, the first {free[0]}')
    print(f'bench: {len(songs)} songs learned, weights as downbeat.py\'s: {w == want_w}; '
          f'meter {METER_IDS[meter]} off {off}, as the model')
    print(f'bench: {len(plays)} notes played, {n_want} by the PC; each at '
          f'most {worst} samples ({worst * 1000 * RATE_DEN / RATE_NUM:.2f} ms) late')
    if bad:
        print('bench: FAIL\n  ' + '\n  '.join(bad[:10]))
        sys.exit(1)
    print('bench: PASS')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sp = ap.add_subparsers(dest='cmd', required=True)
    for name in ('events', 'midi', 'tune'):
        p = sp.add_parser(name)
        p.add_argument('tune')
        if name != 'tune':
            p.add_argument('version', type=int)
        if name != 'events':
            p.add_argument('out')
        p.add_argument('--seed', type=int)
        p.add_argument('--meter', default='model', help='rule (arrange.py\'s), model (the downbeat model), or M:OFF')
    p = sp.add_parser('check')
    p.add_argument('tunes', nargs='?', default=os.path.join(LAB, 'arrangements', 'tunes'))
    p = sp.add_parser('native')
    p.add_argument('tunes', nargs='?', default=os.path.join(LAB, 'arrangements', 'tunes'))
    p = sp.add_parser('bench')
    p.add_argument('out', nargs='?', default=os.path.join(HERE, '2.sim', 'output'))
    p = sp.add_parser('render')
    p.add_argument('seed', type=int)
    p.add_argument('version', type=int)
    p.add_argument('out')
    p.add_argument('--bank', default='BANK.BIN')
    p.add_argument('--tempo', type=int, default=832000)
    p = sp.add_parser('table')
    p.add_argument('out', nargs='?', default=os.path.normpath(os.path.join(LAB, '..', '..', '4.sw', 'examples', 'arrange_table.h')))
    a = ap.parse_args()
    {'events': cmd_events, 'midi': cmd_midi, 'tune': cmd_tune, 'check': cmd_check, 'native': cmd_native,
     'table': cmd_table, 'bench': cmd_bench, 'render': cmd_render}[a.cmd](a)


if __name__ == '__main__':
    main()
