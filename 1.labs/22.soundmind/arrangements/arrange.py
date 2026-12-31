#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Lab 22 listening test: a one-line tune for a small sevdah ensemble.

  arrange.py midi   IN_DIR OUT_DIR [--saz PROG] [--sb ROLES] [--versions 1,2,3]
                                                  arrangements of each tune; notes on stdout
  arrange.py render OUT_DIR SF2 [SF2..]           FluidSynth per part, mixed by MIX -> build/flac, levels.txt
  arrange.py saztest OUT_DIR SF2 SAZ_SAMPLE       compare GM plucked sounds with a real saz

Work files go to build/ beside this script.

The lead plays the tune's notes as given; only timing (a few ms), loudness,
legato and vibrato are added; the voices also breathe, slide and turn (sing).
Programs are 0-based (mido), GM 1-based in comments.
"""
import argparse, glob, math, os, random, subprocess, sys, zlib

import mido

BUILD = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'build')

SIX = 120                  # ticks a sixteenth
TPB = 4 * SIX
NAMES = 'C C# D Eb E F F# G Ab A Bb B'.split()
DEG = ['1', 'b2', '2', 'b3', '3', '4', '#4', '5', 'b6', '6', 'b7', '7']

# role: channel, program, CC7 volume, CC10 pan, CC91 reverb, CC93 chorus
ROLES = {
    'clarinet': (0, 71, 112, 64, 50, 0),    # GM 72 Clarinet
    'cello':    (1, 42, 112, 64, 56, 6),    # GM 43 Cello, as the lead
    'female':   (7, 52, 112, 64, 60, 0),    # GM 53 Choir Aahs: the female voice
    'male':     (8, 53, 112, 64, 60, 0),    # GM 54 Voice Oohs: the male voice
    'sazlead':  (6, 104, 112, 64, 40, 0),   # GM 105 Sitar (set by --saz), as the lead
    'saz':      (2, 104, 70, 44, 34, 0),    # GM 105 Sitar (set by --saz)
    'clar2':    (5, 71, 90, 84, 50, 0),     # GM 72 Clarinet, a second voice
    'drone':    (3, 42, 64, 76, 44, 0),     # GM 43 Cello
    'bass':     (4, 32, 82, 60, 20, 0),     # GM 33 Acoustic Bass
    'drums':    (9, 0, 76, 56, 30, 0),      # GM kit, channel 10
    'def2':     (9, 0, 76, 56, 30, 0),      # a second def player, same channel and setup
}
GM_NAME = {71: 'clarinet (GM 72)', 104: 'sitar (GM 105)',
           24: 'nylon guitar (GM 25)', 25: 'steel guitar (GM 26)', 105: 'banjo (GM 106)',
           106: 'shamisen (GM 107)', 42: 'cello (GM 43)', 32: 'acoustic bass (GM 33)'}

# def: dum = low conga + a soft kick for weight, tek = muted high conga + a breath of tambourine
DUM, DUM_LOW, TEK, JINGLE = 64, 35, 62, 54

# lab22-sevdah.sf2 (build.py): role -> (bank, program). Bank 8 keeps the GM program
# numbers, bank 9 has the cello's held layer alone (the drone); the def kit is drum bank 128, program 100, keyed to DUM, DUM_LOW, TEK, JINGLE.
SB = {'clarinet': (8, 71), 'cello': (8, 42), 'female': (8, 52), 'male': (8, 53), 'saz': (8, 105),
      'sazlead': (8, 105), 'clar2': (8, 71), 'drone': (9, 42), 'bass': (8, 32), 'drums': (0, 100),
      'def2': (0, 100)}
SB_ROLES = set()            # set by --sb
SB_NAME = {'clarinet': 'clarinet (sgossner)', 'cello': 'cello (sgossner)', 'female': 'female voice (VocalSet f5)',
           'male': 'male voice (VocalSet m5)', 'saz': 'saz (fcerim baglama)', 'sazlead': 'saz (fcerim baglama)',
           'clar2': 'clarinet (sgossner)', 'drone': 'cello, held (sgossner)', 'bass': 'ud (hammondman)',
           'drums': 'def kit (ajneye daf, bendir, pjcohen tambourine)', 'def2': 'def kit, second player'}

# mix: each part's RMS against the lead's, dB (render)
MIX = {'clarinet': 0, 'cello': 0, 'female': 0, 'male': 0, 'sazlead': 0, 'saz': -5, 'clar2': -7,
       'drums': -7, 'bass': -10, 'drone': -15}
LEADS = ('clarinet', 'cello', 'female', 'male', 'sazlead')
# a lead's octave against the print: the saz, the cello and the male voice an octave down
OCT = {'cello': -12, 'male': -12}
CLAR_LOW = 50       # D3: the clarinet's lowest note (written E3 on a B-flat clarinet)


def lead_shift(role, notes):
    """A lead's octave against the print. The clarinet plays an octave down, in its dark
    low register, when the whole tune then stays at D3 or above; else as printed."""
    if role == 'clarinet':
        return -12 if min(p for _, _, p in notes) - 12 >= CLAR_LOW else 0
    return OCT.get(role, 0)
VOICES = ('female', 'male')
# parts mixed as one group: member -> (group, dB against the group's first part)
GROUP = {'def2': ('drums', -3)}

MODES = {(1, 4): 'hijaz-like', (1, 3): 'Phrygian-like (Kurdi)',
         (2, 3): 'minor-like (Bayati/Nihavend)', (2, 4): 'major-like (Rast)'}

# meter: bar in sixteenths, accent of a position, prior (the library is mostly 2/4)
METERS = {'2/4': (8, {0: 1, 4: .5}, .12),
          '3/4': (12, {0: 1, 4: .5, 8: .5}, 0),
          '4/4': (16, {0: 1, 8: .7, 4: .45, 12: .45}, .03),
          '7/8': (14, {0: 1, 4: .5, 8: .5}, -.05)}   # aksak 2+2+3 eighths


# ---------------------------------------------------------------- analysis
def load(path):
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
    scale = [0, sec, thi, fourth, 7, sixth, sev]
    if (sec, thi) == (2, 3):
        name = 'minor-like, Dorian 6th' if sixth == 9 else 'minor-like (Nihavend), b6'
    hist = ' '.join(f'{DEG[i]}:{h[i]}' for i in range(12) if h[i])
    return dict(final=fin, name=name, scale=scale, hist=hist)


def accent(w, pos):
    return w.get(pos, .15 if pos % 2 == 0 else 0)


def find_meter(notes):
    end = notes[-1][0] + notes[-1][1]
    tot = sum(d for s, d, p in notes)
    best = None
    for name, (bar, w, prior) in METERS.items():
        for off in range(bar):
            sc = sum(d * accent(w, (s + off) % bar) for s, d, p in notes) / tot
            fs = (notes[-1][0] + off) % bar
            sc += .25 if fs == 0 else .1 if accent(w, fs) >= .5 else 0
            sc += .1 if (end + off) % bar == 0 else 0
            sc += prior
            if best is None or sc > best[0] + 1e-9:
                best = (sc, name, bar, off)
    return dict(name=best[1], bar=best[2], off=best[3], score=round(best[0], 3))


def chords_of(scale):
    """Triads stacked from the mode's own notes, perfect fifth only."""
    out = []
    for deg in (0, 3, 6, 4, 1, 5):      # 1, 4, 7, 5, 2, 6
        r, t, f = scale[deg], scale[(deg + 2) % 7], scale[(deg + 4) % 7]
        if (f - r) % 12 == 7 and (t - r) % 12 in (3, 4):
            out.append((r, (t - r) % 12))
    return out


def phrases(notes):
    """Phrase id per note: a line ends on a long note (>= 6 sixteenths)."""
    ids, k = [], 0
    for i, (s, d, p) in enumerate(notes):
        ids.append(k)
        if d >= 6 and i < len(notes) - 1:
            k += 1
    return ids


class Tune:
    def __init__(self, path):
        self.name = os.path.splitext(os.path.basename(path))[0]
        self.notes, self.tempo = load(path)
        self.mode = find_mode(self.notes)
        self.meter = find_meter(self.notes)
        self.bar = self.meter['bar']
        self.off = self.meter['off']
        end = self.notes[-1][0] + self.notes[-1][1]
        self.bars = -(-(end + self.off) // self.bar)
        self.chords = chords_of(self.mode['scale'])
        self.harm = self.harmony()

    def harmony(self):
        """A chord a bar, from the melody notes in it; tonic at the end."""
        bar, out, prev = self.bar, [], (0, self.mode['scale'][2])
        fin_bar = (self.notes[-1][0] + self.off) // bar
        long_end = set()
        for s, d, p in self.notes[:-1]:
            if d >= 6:
                long_end.add((s + self.off) // bar)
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
                    wgt = ov * (1.5 if a % bar == 0 or a < lo else 1)
                    rel = (p - self.mode['final']) % 12
                    sc += wgt if rel in pcs else -.6 * wgt
                sc += 1.5 if ch[0] == 0 else 0
                sc += .4 if ch == prev else 0
                if best is None or sc > best[0]:
                    best = (sc, ch)
            prev = best[1]
            cad = b in long_end or b == fin_bar - 1
            out.append((prev, cad))
        return out


# ---------------------------------------------------------------- events
# a voice's second channel: its notes take turns on two, so each note bends on its own
ALT = {'female': 12, 'male': 13}


class Track:
    def __init__(self, role, prog=None):
        self.role = role
        ch, p, vol, pan, rev, cho = ROLES[role]
        self.ch = ch
        self.prog = prog if prog is not None else p
        bank = 0
        if role in SB_ROLES:
            bank, self.prog = SB[role]
        self.ev = []
        self.chs = (ch, ALT[role]) if role in ALT else (ch,)
        self.setup = []
        for c in self.chs:
            self.setup += [mido.Message('control_change', channel=c, control=cc, value=v)
                           for cc, v in ((0, bank), (7, vol), (10, pan), (91, rev), (93, cho), (11, 100),
                                         (101, 0), (100, 0), (6, 2), (38, 0))]
            self.setup.append(mido.Message('program_change', channel=c, program=self.prog))

    def note(self, t, dur, pitch, vel, ch=None):
        ch = self.ch if ch is None else ch
        t = max(0, int(t))
        dur = max(20, int(dur))
        vel = max(1, min(127, int(vel)))
        self.ev.append((t, 1, mido.Message('note_on', channel=ch, note=pitch, velocity=vel)))
        self.ev.append((t + dur, 0, mido.Message('note_off', channel=ch, note=pitch, velocity=0)))

    def cc(self, t, c, v, ch=None):
        self.ev.append((max(0, int(t)), 0, mido.Message('control_change', channel=self.ch if ch is None else ch,
                                                        control=c, value=max(0, min(127, int(v))))))

    def bend(self, t, v, ch=None):
        self.ev.append((max(0, int(t)), 0, mido.Message('pitchwheel', channel=self.ch if ch is None else ch,
                                                        pitch=max(-8192, min(8191, int(v))))))


def hum(rng, sd=2.4, lim=5):
    """A few ms of timing play: sd 2.4 ticks = 4 ms, clamp 5 ticks = 9 ms."""
    return max(-lim, min(lim, rng.gauss(0, sd)))


def ms(x, tempo):
    return x * 1000 * TPB / tempo


def lead(tr, tune, t0, rng, hold_end=None, xrng=None):
    """The tune as given, with phrase/beat loudness, legato, CC11 swells and vibrato.
    The voices sing it (sing): xrng draws their breaths, slides and turns."""
    if tr.role in VOICES:
        return sing(tr, tune, t0, rng, hold_end, xrng)
    notes, bar, off = tune.notes, tune.bar, tune.off
    w = METERS[tune.meter['name']][1]
    ph = phrases(notes)
    plen = {k: ph.count(k) for k in set(ph)}
    pidx = {}
    med = sorted(p for s, d, p in notes)[len(notes) // 2]
    bowed, sung = tr.role == 'cello', tr.role in VOICES
    sh = lead_shift(tr.role, notes)
    base = 78 if bowed else 80
    on = [t0 + (s + off) * SIX + (hum(rng) if i else 0) for i, (s, d, p) in enumerate(notes)]
    for i, (s, d, p) in enumerate(notes):
        k = ph[i]
        j = pidx.get(k, 0)
        pidx[k] = j + 1
        pos = (s + off) % bar
        v = base + 12 * math.sin(math.pi * (j + .5) / plen[k])
        v += 7 if pos == 0 else 3 if accent(w, pos) >= .5 else -4 if pos % 2 else 0
        v += .6 * (p - med) + (3 if d >= 4 else 0) + rng.uniform(-3, 3)
        last = i == len(notes) - 1
        if last:
            v -= 3
        start = on[i]
        nominal = t0 + (s + off + d) * SIX
        if last and hold_end:
            end = hold_end
        elif not last and notes[i + 1][0] == s + d:
            end = on[i + 1] + (16 if notes[i + 1][2] != p else -24)   # legato / re-tongue
        else:
            end = nominal - 12
        # loudness inside the note: swell on long notes, steady on short
        length = end - start
        if d >= 4 or (last and hold_end):
            n = max(2, int(length // 40))
            for q in range(n + 1):
                x = q / n
                e = 92 + 20 * math.sin(math.pi * min(1, x / .9)) if not (last and hold_end) \
                    else 104 - 34 * x
                tr.cc(start + x * length - (1 if q == 0 else 0), 11, e)
        else:
            tr.cc(start - 1, 11, 104)
        tr.bend(start - 1, 0)
        tr.note(start, length, p + sh, v)
        # vibrato: cello and voices on notes >= a quarter, clarinet light on longer ones
        dmin, width, rate, delay = (4, 28, 5.6, .22) if bowed else (4, 24, 5.4, .25) if sung \
            else (6, 10, 5.0, .35)
        if bowed and 'cello' in SB_ROLES:
            width = 14          # the bank's cello samples carry their own vibrato
        if d >= dmin or (last and hold_end):
            spt = tune.tempo / TPB / 1e6           # seconds a tick
            t = start + delay / spt
            stop = (end if last else on[i + 1]) - 6
            ph0 = 0
            while t < stop:
                age = (t - start) * spt - delay
                amp = width * min(1, age / .35)
                tr.bend(t, amp / 200 * 8191 * math.sin(2 * math.pi * rate * age + ph0))
                t += 10
            tr.bend(stop, 0)


# ---------------------------------------------------------------- the singers
# A sung phrase: about 2.5 to 5 s, at most 6.5 s on one breath.
PHRASE_S = (2.5, 5.0, 6.5)
BREATH_S = (0.15, 0.40)     # the rest a breath takes from a phrase's last note
CENTS = 8191 / 200          # pitch bend steps a cent (bend range: 2 semitones)
# Each voice: CC11 and velocity, floor and span over a phrase; a phrase's strength, floor
# and how much its height adds. alive: the male's extras, for a line that sounded bowed:
# a vibrato that wanders, a scoop into notes, long notes that swell and fade, a level
# that shimmers. He also sings with more contrast, phrase to phrase and within one.
STYLE = {'female': dict(cc=(78, 40), vel=(70, 26), phrase=(.6, .25), alive=False),
         'male': dict(cc=(56, 66), vel=(62, 40), phrase=(.35, .5), alive=True)}


class Wander:
    """Smooth noise, -1 to 1: a random knot every step seconds, a cosine between them."""

    def __init__(self, r, step):
        self.r, self.step, self.k = r, step, []

    def __call__(self, x):
        i, f = divmod(max(0, x) / self.step, 1)
        i = int(i)
        while len(self.k) < i + 2:
            self.k.append(self.r.uniform(-1, 1))
        w = .5 - .5 * math.cos(math.pi * f)
        return self.k[i] * (1 - w) + self.k[i + 1] * w


def breaths(tune):
    """Where a singer breathes: the index of each phrase's last note (the tune's last too).
    Each phrase lasts about PHRASE_S; it ends best on a long note that ends on the bar
    line, worst on a sixteenth. Dynamic programming over the notes."""
    notes, bar, off = tune.notes, tune.bar, tune.off
    six = tune.tempo / TPB / 1e6 * SIX                      # seconds a sixteenth
    lo, hi, most = PHRASE_S

    def point(i):               # the cost of a breath after note i
        s, d, p = notes[i]
        e = (s + d + off) % bar
        c = {1: 8, 2: 4, 3: 3, 4: 1.5, 5: 1.5, 6: .5}.get(d, 0)
        return c + (-1 if e == 0 else 0 if e == bar // 2 else 2 if e % 2 == 0 else 4)

    def length(i, j):           # notes i..j as one phrase, s
        L = (notes[j][0] + notes[j][1] - notes[i][0]) * six
        return 100 + L if L > most else max(0, lo - L) * 3 + max(0, L - hi) * 6

    n = len(notes)
    best, back = [0] + [math.inf] * n, [0] * (n + 1)     # best[j]: notes[:j], a breath after j-1
    for j in range(1, n + 1):
        for i in range(j):
            c = best[i] + length(i, j - 1) + (point(j - 1) if j < n else 0)
            if c < best[j]:
                best[j], back[j] = c, i
    ends, j = [], n
    while j:
        ends.append(j - 1)
        j = back[j]
    return sorted(ends)


def neighbour(scale, p, up):
    """The mode's next tone above (up) or below p, in semitones; None if over a tone away."""
    for k in (1, 2):
        if (p + (k if up else -k)) % 12 in scale:
            return k
    return None


def knots(curve, x):
    """A bend curve of (seconds, cents) knots, straight between them, at x seconds."""
    if x <= curve[0][0]:
        return curve[0][1]
    for (a, u), (b, v) in zip(curve, curve[1:]):
        if x <= b:
            return u + (v - u) * (x - a) / (b - a)
    return curve[-1][1]


def sing(tr, tune, t0, rng, hold_end, xr):
    """A singer's line: the tune note for note, in phrases of one breath each.
    Breaths: each phrase's last note gives up 0.15 to 0.4 s to a rest.
    Dynamics: CC11 and velocity rise to the phrase's highest note and fall to its end;
    higher phrases sing louder, the soft layer at a phrase's edges, the loud at its peak.
    Ornaments, drawn from xr: a slide into some notes, a grace note or a turn from the
    mode's own tones on long ones, a small fall into a breath. All pitch bend: the notes
    stay the tune's. Vibrato on long notes grows after 0.3 s, deepest at a phrase's peak.
    rng: the same draws as lead()'s, so the other parts stay as they were.
    STYLE gives each voice its dynamics; the male's extras draw from their own jr."""
    st = STYLE[tr.role]
    jr = random.Random(f'{tune.name} {tr.role}')
    notes, bar, off = tune.notes, tune.bar, tune.off
    w = METERS[tune.meter['name']][1]
    spt = tune.tempo / TPB / 1e6                          # seconds a tick
    sh = lead_shift(tr.role, notes)
    med = sorted(p for s, d, p in notes)[len(notes) // 2]
    scale = {(tune.mode['final'] + x) % 12 for x in tune.mode['scale']}
    on = [t0 + (s + off) * SIX + (hum(rng) if i else 0) for i, (s, d, p) in enumerate(notes)]
    nominal = [t0 + (s + off + d) * SIX for s, d, p in notes]
    held = bool(hold_end)
    ends = breaths(tune)
    # each note's end: a breath, a held last note, or legato into the next
    end = []
    for i, (s, d, p) in enumerate(notes):
        last = i == len(notes) - 1
        if last and held:
            end.append(hold_end)
        elif i in ends:
            gap = min(max(.32 * d * SIX * spt * xr.uniform(.85, 1.15), BREATH_S[0]), BREATH_S[1])
            # at least half the note sings; note() floors the length: the rest grows by < 1 tick
            end.append(max(on[i] + d * SIX // 2, nominal[i] - gap / spt))
        else:
            end.append(on[i + 1] + (16 if notes[i + 1][2] != p else -24))   # legato / re-sing
    # the phrases: first and last note, peak time, strength (higher phrases louder,
    # the song's middle a little more)
    lo_p, hi_p = min(p for _, _, p in notes), max(p for _, _, p in notes)
    spans, a = [], 0
    for k, b in enumerate(ends):
        top = max(range(a, b + 1), key=lambda i: (notes[i][2], notes[i][1]))
        ta, tb = on[a], end[b] if not (b == len(notes) - 1 and held) else nominal[b]
        xp = min(.75, max(.3, (on[top] - ta) / max(1, tb - ta)))
        g0, gh = st['phrase']
        g = g0 + gh * (notes[top][2] - lo_p) / max(1, hi_p - lo_p) \
            + .15 * math.sin(math.pi * (k + .5) / len(ends)) + xr.uniform(-.04, .04)
        spans.append((a, b, ta, tb, xp, min(1, g), top))
        a = b + 1
    span_of = {i: k for k, (a, b, *_) in enumerate(spans) for i in range(a, b + 1)}

    def arc(k, t):
        """0 to 1 over phrase k: from 0.25 up to its peak, down to 0 at its end."""
        a, b, ta, tb, xp, g, top = spans[k]
        x = min(1, max(0, (t - ta) / max(1, tb - ta)))
        if x < xp:
            return .25 + .75 * (.5 - .5 * math.cos(math.pi * x / xp))
        return .5 + .5 * math.cos(math.pi * (x - xp) / (1 - xp))

    def level(k, t):
        return st['cc'][0] + st['cc'][1] * spans[k][5] * arc(k, t)

    # expression: the phrase curve on both channels, a swell on long notes
    shimmer = Wander(jr, .18)
    tick = on[0] - 1
    stop = hold_end if held else end[-1]
    while tick < stop:
        i = max(j for j in range(len(notes)) if on[j] - 1 <= tick)
        k = span_of[i]
        e = level(k, min(tick, spans[k][3]))
        d = notes[i][1]
        if d >= 4 and tick < end[i]:
            u = min(1, (tick - on[i]) / max(1, end[i] - on[i]))
            if st['alive']:                              # up for a third of the note, then a fade
                e += 7 * math.sin(math.pi / 2 * min(1, u / .35)) - 14 * max(0, u - .35) / .65
            else:
                e += 6 * math.sin(math.pi * u)
        if st['alive']:
            e += 3 * shimmer((tick - on[0]) * spt)
        if i == len(notes) - 1 and held:                 # the last note dies away
            e *= 1 - .33 * min(1, (tick - on[i]) / max(1, hold_end - on[i]))
        for c in tr.chs:
            tr.cc(tick, 11, e, c)
        nxt = [on[j] - 1 for j in range(len(notes)) if on[j] - 1 > tick]   # and at each onset
        tick = min([tick + 40] + nxt[:1])
    for i, (s, d, p) in enumerate(notes):
        k = span_of[i]
        a, b, ta, tb, xp, g, top = spans[k]
        ch = tr.chs[i % len(tr.chs)]
        last = i == len(notes) - 1
        pos = (s + off) % bar
        v = st['vel'][0] + st['vel'][1] * g * arc(k, on[i])
        v += 8 if pos == 0 else 4 if accent(w, pos) >= .5 else -5 if pos % 2 else 0
        v += .4 * (p - med) + (3 if d >= 4 else 0) + rng.uniform(-3, 3) - (3 if last else 0)
        # the bend curve: (seconds from the onset, cents)
        curve = [(0, 0)]
        iv = p - notes[i - 1][2] if i else 0
        prev_breath = i == 0 or i - 1 in ends
        slide = not prev_breath and d >= 2 and 1 <= abs(iv) <= 5 and \
            xr.random() < (.25 if abs(iv) <= 2 else .4)
        orn = not slide and i and d >= 4 and xr.random() < (.5 if i == top else .3)
        if slide:                                        # most of the way from the last note
            depth = -math.copysign(min(75 * abs(iv), 150), iv)
            T = .06 + .015 * min(abs(iv), 2)
            curve = [(x * T, depth * (1 - x) ** 2) for x in (0, .25, .5, .75, 1)]
        elif orn:
            up, dn = neighbour(scale, p, True), neighbour(scale, p, False)
            if d >= 6 and up and dn and xr.random() < .5:            # a turn: above, on, below, on
                curve = [(0, 100 * up), (.06, 100 * up), (.085, 0), (.13, 0), (.155, -100 * dn),
                         (.2, -100 * dn), (.225, 0)]
            else:                                        # a grace note: from above, unless just sung
                side = up if up and iv != -up else -dn if dn else None
                if side:
                    curve = [(0, 100 * side), (.075, 100 * side), (.11, 0)]
        elif st['alive'] and d >= 2 and jr.random() < (.8 if prev_breath else .45):   # a scoop from below
            dip, T = jr.uniform(25, 45), jr.uniform(.07, .11)
            curve = [(x * T, -dip * (1 - x) ** 2) for x in (0, .25, .5, .75, 1)]
        start = on[i]
        length = end[i] - start
        dur_s = length * spt
        fall = i in ends and not (last and held) and dur_s > .3 and xr.random() < .5
        vib = d >= 4 or (last and held)
        vdepth = min(40, 16 + 16 * arc(k, start) + (8 if i in ends else 0))
        rate = 5.2 + xr.uniform(-.3, .3)
        stop = end[i] if i in ends or last else on[i + 1]
        wrate, wdepth = Wander(jr, .4), Wander(jr, .5)     # the male's: rate and depth wander
        ph, last_x = 0, .3
        t = start - 1
        while True:
            x = max(0, (t - start) * spt)
            c = knots(curve, x)
            if vib and x > .3:
                age = x - .3
                if st['alive']:                          # +-12 % rate, +-45 % width, at most 45 cents
                    ph += 2 * math.pi * rate * (1 + .06 * min(1, age)) * (1 + .12 * wrate(age)) * (x - last_x)
                    last_x = x
                    c += min(45, vdepth * (1 + .45 * wdepth(age))) * min(1, age / .45) * math.sin(ph)
                else:
                    c += vdepth * min(1, age / .45) * math.sin(2 * math.pi * rate * (1 + .06 * min(1, age)) * age)
            if fall and x > dur_s - .12:
                c -= 35 * (x - (dur_s - .12)) / .12
            tr.bend(t, c * CENTS, ch)
            if t >= stop:
                break
            t = min(stop, t + (4 if x < .25 or (fall and x > dur_s - .15) else 10))
        tr.note(start, length, p + sh, v, ch)


TREM = 12           # saz tremolo strokes a second: real players measure 10 to 14


def tremolo(tune, ticks):
    """How many strokes a tremolo of `ticks` gets: TREM a second, at least one."""
    return max(1, round(ticks * tune.tempo / TPB / 1e6 * TREM))


def strokes(tr, hits, end, pitch):
    """One note's strokes, hits [(tick, velocity)]: each rings until the next one
    starts (the string sounds until the plectrum strikes it again), the last until end."""
    ts = [max(0, int(t)) for t, _ in hits] + [int(end)]
    for k, (_, v) in enumerate(hits):
        tr.note(ts[k], ts[k + 1] - ts[k], pitch, v)


def saz(tr, tune, t0, rng, soft=0, hold_end=None):
    """The tune an octave down, light; a tremolo on notes of a quarter or longer."""
    w = METERS[tune.meter['name']][1]
    for i, (s, d, p) in enumerate(tune.notes):
        a = t0 + (s + tune.off) * SIX
        last = i == len(tune.notes) - 1
        if d >= 4 and not (last and hold_end):
            n = tremolo(tune, d * SIX)
            step = d * SIX / n
            hits = []
            for k in range(n):
                j = int(k * step // SIX)                   # the sixteenth it falls in
                down = (s + tune.off + j) % tune.bar == 0 and (k == 0 or int((k - 1) * step // SIX) < j)
                v = (60 if k == 0 else 50 if k % 2 == 0 else 43) + (5 if down else 0)
                hits.append((a + k * step + hum(rng, 3, 6), v - soft + rng.uniform(-3, 3)))
            strokes(tr, hits, a + d * SIX - 14, p - 12)
        else:
            pos = (s + tune.off) % tune.bar
            v = 54 + (6 if pos == 0 else 2 if accent(w, pos) >= .5 else 0)
            dur = (hold_end - a) if (last and hold_end) else d * SIX - 14
            tr.note(a + hum(rng, 3, 6), dur, p - 12, v - soft + rng.uniform(-3, 3))


def saz_lead(tr, tune, t0, rng, hold_end=None):
    """The saz as the lead: the tune note for note, an octave down (saz music is written an
    octave up). A note of a quarter or longer trembles (TREM strokes a second), the first
    stroke loudest; the last note trembles to the end, dying away."""
    w = METERS[tune.meter['name']][1]
    ph = phrases(tune.notes)
    plen = {k: ph.count(k) for k in set(ph)}
    pidx = {}
    for i, (s, d, p) in enumerate(tune.notes):
        k = ph[i]
        j = pidx.get(k, 0)
        pidx[k] = j + 1
        a = t0 + (s + tune.off) * SIX + (hum(rng) if i else 0)
        pos = (s + tune.off) % tune.bar
        v = 78 + 8 * math.sin(math.pi * (j + .5) / plen[k]) + (7 if pos == 0 else 3 if accent(w, pos) >= .5 else 0)
        last = i == len(tune.notes) - 1
        held = last and hold_end
        length = max(d * SIX, hold_end - a) if held else d * SIX
        n = tremolo(tune, length) if d >= 4 or held else 1
        step = length / n
        hits = []
        for q in range(n):
            vq = v if q == 0 else v - (14 if q % 2 else 8)
            if held:
                vq -= 30 * q / n
            hits.append((a + q * step + (hum(rng, 3, 6) if q else 0), vq + rng.uniform(-3, 3)))
        strokes(tr, hits, a + length - 14, p - 12)


def chord_tone(tune, ch, lo, hi, prefer=1):
    """A tone of chord ch (root, third) in lo..hi: the third (prefer 1), the fifth (2) or the root (0)."""
    iv = (0, ch[1], 7)[prefer]
    return low_pitch((ch[0] + iv) % 12, tune.mode['final'], lo, hi)


def counter(tr, tune, t0, harm, rng, lo, hi, vel=56):
    """A second voice: a held chord tone a bar, its third (the root at a cadence), in lo..hi;
    soft swells. It plays no tune notes: the lead keeps the tune."""
    bt = tune.bar * SIX
    prev = None
    for b, (ch, cad) in enumerate(harm):
        p = chord_tone(tune, ch, lo, hi, 0 if cad else 1)
        if prev is not None and abs(p - prev) > 7:          # stay near the last tone
            p += -12 if p > prev else 12
            if not lo <= p <= hi:
                p = chord_tone(tune, ch, lo, hi, 2)
        prev = p
        a = t0 + b * bt + hum(rng)
        length = bt - 24
        steps = max(2, int(length // 60))
        for q in range(steps + 1):
            x = q / steps
            tr.cc(a + x * length - (1 if q == 0 else 0), 11, 70 + 30 * math.sin(math.pi * x))
        tr.note(a, length, p, vel + rng.uniform(-3, 3))


def answer(tr, tune, t0, rng, lo, hi):
    """The clarinet answering the saz: while the lead holds a phrase's long note, a swell on
    the tone a sixth below it (a tone of the mode), up and away. Only between the lead's
    phrases; the tune itself stays with the lead."""
    scale = [(tune.mode['final'] + x) % 12 for x in tune.mode['scale']]
    for i, (s, d, p) in enumerate(tune.notes[:-1]):
        if d < 6:
            continue
        q = p - 8
        while q % 12 not in scale:
            q -= 1
        while q < lo:
            q += 12
        while q > hi:
            q -= 12
        a = t0 + (s + tune.off + 1) * SIX + hum(rng)
        length = (d - 1) * SIX - 30
        steps = max(2, int(length // 40))
        for k in range(steps + 1):
            x = k / steps
            tr.cc(a + x * length - (1 if k == 0 else 0), 11, 60 + 50 * math.sin(math.pi * x))
        tr.note(a, length, q, 62 + rng.uniform(-3, 3))


def drums(tr, meter, b0, kind, rng):
    """One bar of def at bar start b0. kind: beat, fill, end."""
    bar = METERS[meter][0]
    def hit(pos, key, v, dur=SIX):
        tr.note(b0 + pos * SIX + hum(rng, 2, 4), dur, key, v + rng.uniform(-4, 4))
    def dum(pos, v):
        hit(pos, DUM, v)
        hit(pos, DUM_LOW, v * .35)
    def tek(pos, v):
        hit(pos, TEK, v)
        hit(pos, JINGLE, v * .38)
    if kind == 'end':
        dum(0, 80)
        hit(0, JINGLE, 34)
        return
    if kind == 'fill':
        dum(0, 74)
        start = bar // 2
        for k in range(start, bar):
            tek(k, 40 + 30 * (k - start) / max(1, bar - start - 1))
        return
    pat = {'2/4': [(0, 'd', 74), (4, 't', 56), (6, 't', 42)],
           '3/4': [(0, 'd', 74), (4, 't', 54), (8, 't', 50), (10, 't', 34)],
           '4/4': [(0, 'd', 74), (4, 't', 54), (8, 't', 48), (12, 't', 54), (14, 't', 36)],
           '7/8': [(0, 'd', 74), (4, 't', 54), (8, 't', 52), (11, 't', 36)]}[meter]
    for pos, kd, v in pat:
        (dum if kd == 'd' else tek)(pos, v)


def def2(tr, meter, total_bars, harm, rng):
    """The second def player, from the tune's entry to the fill: a soft dum under the first
    player's, jingle strokes on the off-beat eighths, and a short tek roll into some
    phrase ends (a cadence bar, at most one every 4 bars)."""
    bar = METERS[meter][0]
    def hit(b0, pos, key, v):
        tr.note(b0 + pos * SIX + hum(rng, 2, 4), SIX, key, v + rng.uniform(-4, 4))
    last_roll = -9
    for b in range(INTRO, total_bars - 2):
        b0 = b * bar * SIX
        cad = harm[b][1] if b < len(harm) else False
        hit(b0, 0, DUM, 50)
        for pos in range(2, bar, 4):                     # off-beat eighths
            hit(b0, pos, JINGLE, 46 if pos == 2 else 40)
        if cad and b - last_roll >= 4 and b < total_bars - 3:
            last_roll = b
            for k, pos in enumerate(range(bar // 2, bar)):
                hit(b0, pos, TEK, 34 + 30 * k / max(1, bar // 2 - 1))
                hit(b0, pos, JINGLE, 26 + 14 * k / max(1, bar // 2 - 1))


def low_pitch(rel, final, lo, hi):
    pc = (final + rel) % 12
    p = lo + (pc - lo) % 12
    return p if p <= hi else p - 12


def drone(tr, tune, t0, nbars, harm, rng, tonic_only=False, vel=50):
    """Cello drone, root + fifth, re-bowed every 2 bars; moves to the chord root at cadences."""
    bt = tune.bar * SIX
    fin = tune.mode['final']
    seq = []
    for b in range(nbars):
        (r, _), cad = harm[b] if b < len(harm) else ((0, 0), False)
        seq.append(r if cad and not tonic_only else 0)
    b = 0
    while b < nbars:
        r = seq[b]
        n = 1
        while b + n < nbars and seq[b + n] == r and n < 2:
            n += 1
        root = low_pitch(r, fin, 41, 52)
        for p in (root, root + 7):
            tr.note(t0 + b * bt + hum(rng), n * bt - 30, p, vel + rng.uniform(-3, 3))
        b += n


def bass(tr, tune, t0, harm, rng):
    bt = tune.bar * SIX
    fin = tune.mode['final']
    pat = {'2/4': [(0, 0), (4, 7)], '3/4': [(0, 0), (4, 7), (8, 7)],
           '4/4': [(0, 0), (8, 7)], '7/8': [(0, 0), (4, 7), (8, 0)]}[tune.meter['name']]
    for b, ((r, _), cad) in enumerate(harm):
        root = low_pitch(r, fin, 36, 47)
        for pos, iv in pat:
            p = root + iv if root + iv <= 50 else root + iv - 12
            tr.note(t0 + b * bt + pos * SIX + hum(rng), 3.5 * SIX, p, (72 if pos == 0 else 58) + rng.uniform(-3, 3))


# ---------------------------------------------------------------- arrangement
VERSIONS = {1: ('clarinet', 'clarinet lead, saz under it, cello drone, def'),
            2: ('cello', 'cello lead (an octave down), a second clarinet voice over it, cello drone, def'),
            3: ('ensemble', 'clarinet, then cello lead; saz, two def players, ud bass, cello drone'),
            4: ('saz', 'saz lead, ud bass, two def players, cello drone'),
            5: ('saz-clarinet', 'saz lead, the clarinet answering; then clarinet lead, saz under it; '
                                'ud bass, def, cello drone'),
            6: ('voices', 'female voice, then male voice (an octave down), sung on "a"; saz under the '
                          'female voice, the clarinet answering the male; ud bass, def, cello drone')}
# each version: its leads in turn, and the parts it adds (3: the ensemble's own)
PASSES = {1: ['clarinet'], 2: ['cello'], 3: ['clarinet', 'cello'], 4: ['sazlead'], 5: ['sazlead', 'clarinet'],
          6: ['female', 'male']}
INTRO = 2


def arrange(tune, version, saz_prog, seed):
    rng = random.Random(seed)
    bar, bt = tune.bar, tune.bar * SIX
    rng2 = random.Random(seed + 7)       # the second voices: their own draws, the other parts unchanged
    rng3 = random.Random(seed + 13)      # the singers' breaths, slides and turns
    passes = PASSES[version]
    tracks = {r: Track(r, saz_prog if r == 'sazlead' else None) for r in passes}
    tracks['drone'] = Track('drone')
    tracks['drums'] = Track('drums')
    if version in (1, 3, 5, 6):
        tracks['saz'] = Track('saz', saz_prog)
    if version >= 3:
        tracks['bass'] = Track('bass')
    if version in (3, 4):
        tracks['def2'] = Track('def2')
    if version in (2, 5, 6):
        tracks['clar2'] = Track('clar2')
    nb = tune.bars
    total_bars = INTRO + nb * len(passes) + 1          # + the held ending bar
    end_t = total_bars * bt - 30
    harm_all = [((0, tune.mode['scale'][2]), False)] * INTRO
    for k, inst in enumerate(passes):
        t0 = (INTRO + k * nb) * bt
        last = k == len(passes) - 1
        hold = end_t if last else None
        if inst == 'sazlead':
            saz_lead(tracks[inst], tune, t0, rng, hold)
        else:
            lead(tracks[inst], tune, t0, rng, hold, rng3)
        if version == 3:
            saz(tracks['saz'], tune, t0, rng, soft=6 if inst == 'cello' else 0, hold_end=hold)
        elif (inst == 'clarinet' and version in (1, 5)) or inst == 'female':
            saz(tracks['saz'], tune, t0, rng2, soft=10, hold_end=hold)
        if version >= 3:
            bass(tracks['bass'], tune, t0, tune.harm, rng)
        if version == 2:
            counter(tracks['clar2'], tune, t0, tune.harm, rng2, 62, 74)    # over the cello
        if (version == 5 and inst == 'sazlead') or inst == 'male':
            answer(tracks['clar2'], tune, t0, rng2, 62, 74)
        harm_all += tune.harm
    harm_all.append(((0, tune.mode['scale'][2]), False))
    # ending bar: bass root held
    if version >= 3:
        tracks['bass'].note((total_bars - 1) * bt, bt - 30, low_pitch(0, tune.mode['final'], 36, 47), 70)
    drone(tracks['drone'], tune, 0, total_bars, harm_all, rng, vel=46 if version >= 3 else 52)
    for b in range(total_bars):
        kind = 'end' if b == total_bars - 1 else 'fill' if b == total_bars - 2 else 'beat'
        drums(tracks['drums'], tune.meter['name'], b * bt, kind, rng)
    if 'def2' in tracks:
        def2(tracks['def2'], tune.meter['name'], total_bars, harm_all, random.Random(seed + 1))
    return write_midi(tune, tracks, end_t + 2400)   # 2400 ticks = 4 s for the reverb tail


def write_midi(tune, tracks, end_tick):
    num, den = map(int, tune.meter['name'].split('/'))
    mf = mido.MidiFile(type=1, ticks_per_beat=TPB)
    meta = mido.MidiTrack()
    meta += [mido.MetaMessage('track_name', name=tune.name, time=0),
             mido.MetaMessage('set_tempo', tempo=tune.tempo, time=0),
             mido.MetaMessage('time_signature', numerator=num, denominator=den, time=0),
             mido.MetaMessage('end_of_track', time=end_tick)]
    mf.tracks.append(meta)
    for role, tr in tracks.items():
        mt = mido.MidiTrack()
        mt.append(mido.MetaMessage('track_name', name=role, time=0))
        mt += tr.setup
        now = 0
        for t, order, msg in sorted(tr.ev, key=lambda e: (e[0], e[1])):
            mt.append(msg.copy(time=t - now))
            now = t
        mt.append(mido.MetaMessage('end_of_track', time=max(0, end_tick - now)))
        mf.tracks.append(mt)
    return mf


def chord_name(tune, ch):
    r, third = ch
    return NAMES[(tune.mode['final'] + r) % 12] + ('m' if third == 3 else '')


def cmd_midi(a):
    SB_ROLES.update(r for r in a.sb.split(',') if r)
    os.makedirs(a.out, exist_ok=True)
    lines = []
    for path in sorted(glob.glob(os.path.join(a.inp, '*.mid'))):
        tune = Tune(path)
        m, me = tune.mode, tune.meter
        harm = ' '.join(chord_name(tune, h[0]) + ('*' if h[1] else '') for h in tune.harm)
        print(f'{tune.name}: final {NAMES[m["final"]]}, {m["name"]}, scale '
              f'{" ".join(NAMES[(m["final"] + x) % 12] for x in m["scale"])} [{m["hist"]}]; '
              f'{me["name"]} pickup {me["off"]} sixteenths (score {me["score"]}), {tune.bars} bars; '
              f'chords {harm}')
        for v in map(int, a.versions.split(',')):
            tag, desc = VERSIONS[v]
            mf = arrange(tune, v, a.saz, seed=zlib.crc32(f"{tune.name}-{v}".encode()))
            fn = f'{tune.name}-{v}-{tag}'
            mf.save(os.path.join(a.out, fn + '.mid'))
            if 'saz' not in SB_ROLES:
                desc = desc.replace('saz', 'saz = ' + GM_NAME.get(a.saz, str(a.saz)), 1)
            lines.append(f'{fn}.flac  {tune.name}, version {v}: {desc}; mode {m["name"]} on '
                         f'{NAMES[m["final"]]} ({" ".join(NAMES[(m["final"] + x) % 12] for x in m["scale"])}); '
                         f'meter {me["name"]}, pickup {me["off"]}/16; {mf.length:.1f} s')
    hdr = ['Lab 22 listening test: each tune arranged for a small sevdah ensemble (arrange.py).',
           'Lead plays the tune note for note (only timing of a few ms, loudness, legato, vibrato and a held last note added; '
           'the voices also breathe between phrases, slide and turn).',
           'Intro: 2 bars of def + cello drone. Versions 3, 5 and 6 play the tune twice: 3 clarinet, then cello; '
           '5 saz, then clarinet; 6 female, then male voice. The saz, the cello and the male voice play the tune '
           'an octave below the print; the clarinet lead too, when the tune then stays at D3 or above.',
           'Rendered with FluidSynth (gain 0.6, its reverb and chorus, 48 kHz) on the bank given, normalised to -1 dBFS peak.',
           'Programs: clarinet GM 72, cello GM 43 (lead and drone), voices GM 53 and 54, acoustic bass GM 33, '
           f'saz = {GM_NAME.get(a.saz, a.saz)}; def = low conga + soft kick (dum), muted high conga + soft tambourine (tek).', '']
    print('\n'.join(hdr + lines))


# ---------------------------------------------------------------- render
def fluid(sf2s, mid, wav):
    """sf2s: FluidSynth looks in the last one loaded first."""
    subprocess.run(['fluidsynth', '-ni', '-q', '-g', '0.6', '-r', '48000', '-R', '1', '-C', '1',
                    '-o', 'synth.reverb.room-size=0.55', '-o', 'synth.reverb.damp=0.35',
                    '-o', 'synth.reverb.width=0.8', '-o', 'synth.reverb.level=0.55',
                    '-o', 'synth.chorus.level=1.2', '-o', 'synth.chorus.depth=6',
                    '-o', 'audio.file.format=float', '-F', wav, *sf2s, mid],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def stats(x):
    import numpy as np
    mono = x if x.ndim == 1 else x.mean(axis=1)
    peak = float(np.abs(x).max()) or 1e-9
    # RMS over the louder half of 50 ms frames, so silence does not count
    n = 2400
    fr = np.sqrt(np.mean(mono[:len(mono) // n * n].reshape(-1, n) ** 2, axis=1))
    act = np.sort(fr)[len(fr) // 2:]
    rms = float(np.sqrt(np.mean(act ** 2))) or 1e-9
    return 20 * math.log10(peak), 20 * math.log10(rms)


def courses(trk, off):
    """The saz's open courses for one saz track: at each stroke the course `off` semitones
    above the low final (the final: the track's last note), struck as hard, ringing until
    the next stroke."""
    from dsp import saz_low_final
    hits, now = {}, 0
    for m in trk:
        now += m.time
        if m.type == 'note_on' and m.velocity > 0:
            hits[now] = max(hits.get(now, 0), m.velocity)
            ch, last = m.channel, m.note
    key = saz_low_final(last % 12) + off
    ts = sorted(hits)
    ev = []
    for i, t in enumerate(ts):
        end = ts[i + 1] if i + 1 < len(ts) else t + 4 * TPB
        ev += [(t, 1, mido.Message('note_on', channel=ch, note=key, velocity=hits[t])),
               (end - 1, 0, mido.Message('note_off', channel=ch, note=key, velocity=0))]
    out = mido.MidiTrack([m.copy(time=0) for m in trk if m.type in ('track_name', 'control_change',
                                                                      'program_change')])
    now = 0
    for t, _, m in sorted(ev, key=lambda e: e[:2]):
        out.append(m.copy(time=t - now))
        now = t
    return out


# bowed parts: their bank, and the bank of the same cello ringing on (build.py)
RING = {'cello': (8, 10), 'drone': (9, 11)}


def ringing(trk, banks, legato=40):
    """A bowed part as a cellist plays it: a note the bow leaves (no note starts in its last
    `legato` ticks: a rest, a new bow, the end) rings on as a real string does, on the
    bank's ringing preset; a note the next one takes over legato stops at once."""
    now, ev, on = 0, [], {}
    for m in trk:
        now += m.time
        ev.append([now, m])
    starts = sorted(t for t, m in ev if m.type == 'note_on' and m.velocity)
    ends = {}
    for i, (t, m) in enumerate(ev):
        if m.type == 'note_on' and m.velocity:
            on[m.note] = i
        elif m.type in ('note_on', 'note_off') and m.note in on:
            ends[on.pop(m.note)] = t
    out, now = mido.MidiTrack(), 0
    for i, (t, m) in enumerate(ev):
        if i in ends:
            lifted = not any(ends[i] - legato < s <= ends[i] for s in starts)
            for c in (mido.Message('control_change', channel=m.channel, control=0,
                                   value=banks[1] if lifted else banks[0]),
                      mido.Message('program_change', channel=m.channel, program=42)):
                out.append(c.copy(time=t - now))
                now = t
        out.append(m.copy(time=t - now))
        now = t
    return out


def cmd_render(a):
    """Each part rendered alone (its own reverb and chorus: both linear, so the sum is the
    mix; the saz parts get their open courses struck along, dsp.SAZ_COURSES, and their open
    strings ringing along, dsp.sympathetic; a cello note the bow leaves rings on, RING),
    set to MIX dB against the lead, summed, normalised to -1 dBFS peak."""
    import numpy as np, soundfile as sf
    from concurrent.futures import ThreadPoolExecutor
    from dsp import sympathetic, SAZ_COURSES
    tmp = os.path.join(BUILD, 'render')
    os.makedirs(tmp, exist_ok=True)
    rows = []
    for mid in sorted(glob.glob(os.path.join(a.out, f'*{a.only}*.mid'))):
        base = os.path.splitext(os.path.basename(mid))[0]
        mf = mido.MidiFile(mid)
        jobs = []
        for i, trk in enumerate(mf.tracks[1:], 1):
            role = trk[0].name if trk and trk[0].type == 'track_name' else str(i)
            sm = mido.MidiFile(type=1, ticks_per_beat=mf.ticks_per_beat)
            on_bank = role in RING and any(m.type == 'control_change' and m.control == 0
                                           and m.value == RING[role][0] for m in trk)
            sm.tracks += [mf.tracks[0], ringing(trk, RING[role]) if on_bank else trk]
            sp = os.path.join(tmp, f'{base}-{role}.mid')
            sm.save(sp)
            jobs.append((role, sp, sp[:-4] + '.wav'))
            if role in ('saz', 'sazlead'):
                for k, (off, _) in enumerate(SAZ_COURSES):
                    cm = mido.MidiFile(type=1, ticks_per_beat=mf.ticks_per_beat)
                    cm.tracks += [mf.tracks[0], courses(trk, off)]
                    cp = os.path.join(tmp, f'{base}-{role}-course{k}.mid')
                    cm.save(cp)
                    jobs.append((f'{role}-course{k}', cp, cp[:-4] + '.wav'))
        with ThreadPoolExecutor(8) as ex:
            list(ex.map(lambda j: fluid(a.sf2, j[1], j[2]), jobs))
        stems = {}
        for role, sp, sw in jobs:
            s, sr = sf.read(sw)
            if '-course' in role:                # a saz's open course: into its part
                part, k = role.split('-course')
                n = max(len(s), len(stems[part]))
                stems[part] = (np.pad(stems[part], ((0, n - len(stems[part])), (0, 0)))
                               + 10 ** (SAZ_COURSES[int(k)][1] / 20) * np.pad(s, ((0, n - len(s)), (0, 0))))
                continue
            stems[role] = s
            if role in ('saz', 'sazlead'):       # the saz's open strings ring along
                stems[role] = sympathetic(s, sr)
        n = max(len(s) for s in stems.values())
        for r in stems:
            stems[r] = np.pad(stems[r], ((0, n - len(stems[r])), (0, 0)))
        st = {r: stats(s) for r, s in stems.items()}
        lead = max(st[r][1] for r in st if r in LEADS)
        gain = {r: lead + MIX.get(r, -12) - st[r][1] for r in st if r not in GROUP}
        grp = {}
        for r, (g, rel) in GROUP.items():           # a group: its members against the first,
            if r in st and g in st:                 # then the sum set to the first's MIX level
                rg = {g: 0.0, r: st[g][1] + rel - st[r][1]}
                _, rms = stats(sum(10 ** (rg[m] / 20) * stems[m] for m in rg))
                for m in rg:
                    gain[m] = lead + MIX[g] - rms + rg[m]
                grp[g] = [g, r]
        raw = sum(stems.values())
        rpk, _ = stats(raw)
        y = sum(10 ** (gain[r] / 20) * stems[r] for r in stems)
        pk, _ = stats(y)
        norm = -1.0 - pk
        y *= 10 ** (norm / 20)
        os.makedirs(os.path.join(BUILD, 'flac'), exist_ok=True)
        flac = os.path.join(BUILD, 'flac', base + '.flac')     # not in git: the player keeps MP3s
        sf.write(flac, y, sr, subtype='PCM_24', format='FLAC')
        z, _ = sf.read(flac)
        fpk, frms = stats(z)
        mlen = mf.length
        clip = int((np.abs(z) >= 0.9999).sum())
        stem = [f'{r} {st[r][1] + gain[r] + norm:5.1f}/{st[r][0] + gain[r] + norm:5.1f} ({gain[r]:+.1f} dB)'
                for r in stems]
        for g, ms in grp.items():
            _, rms = stats(sum(10 ** (gain[m] / 20) * stems[m] for m in ms))
            stem.append(f'{"+".join(ms)} {rms + norm:5.1f}')
        _, lrms = stats(sum(10 ** (gain[m] / 20) * stems[m] for m in stems if m in LEADS))
        stem.append(f'lead (both) {lrms + norm:5.1f}')
        rows.append(f'{base:28s} len {len(z) / sr:5.1f} s (MIDI {mlen:5.1f}), unmixed peak {rpk:5.1f} dBFS, '
                    f'out peak {fpk:5.1f} RMS {frms:5.1f}, clipped {clip}; stems RMS/peak (mix gain): '
                    + ', '.join(stem))
        print(rows[-1], flush=True)
        for p in glob.glob(os.path.join(tmp, base + '-*')):
            os.remove(p)
    with open(os.path.join(a.out, 'levels.txt'), 'w') as f:
        f.write('\n'.join(rows) + '\n')
    os.rmdir(tmp)


# ---------------------------------------------------------------- saz choice
def features(x, sr, f0):
    import numpy as np
    x = x if x.ndim == 1 else x.mean(axis=1)
    env = np.sqrt(np.convolve(x ** 2, np.ones(480) / 480, 'same'))
    i0 = int(env.argmax())
    pk = env[i0]
    below = np.nonzero(env[i0:] < pk * 0.1)[0]
    t20 = (below[0] / sr) if len(below) else len(env[i0:]) / sr
    seg = x[i0 + int(.03 * sr): i0 + int(.33 * sr)]
    seg = seg * np.hanning(len(seg))
    spec = np.abs(np.fft.rfft(seg, 1 << 17))
    fr = np.fft.rfftfreq(1 << 17, 1 / sr)
    harm = []
    for k in range(1, 13):
        band = (fr > f0 * k * .97) & (fr < f0 * k * 1.03)
        harm.append(20 * np.log10(spec[band].max() + 1e-12) if band.any() else -120)
    harm = np.array(harm) - max(harm)
    cen = float((spec * fr).sum() / spec.sum()) / f0
    return dict(t20=t20, harm=np.maximum(harm, -60), cen=cen)


def f0_of(x, sr):
    import numpy as np
    x = x if x.ndim == 1 else x.mean(axis=1)
    i0 = int(np.abs(x).argmax())
    seg = x[i0 + 2000: i0 + 2000 + 8192]
    ac = np.correlate(seg, seg, 'full')[len(seg) - 1:]
    lo, hi = int(sr / 1000), int(sr / 70)
    lag = lo + int(ac[lo:hi].argmax())
    return sr / lag


def cmd_saztest(a):
    import numpy as np, soundfile as sf
    ref, rsr = sf.read(a.sample)
    f0 = f0_of(ref, rsr)
    midi = int(round(69 + 12 * math.log2(f0 / 440)))
    f0 = 440 * 2 ** ((midi - 69) / 12)
    fr = features(ref, rsr, f0)
    print(f'real saz: f0 {f0:.1f} Hz (MIDI {midi}), decay to -20 dB {fr["t20"]:.2f} s, '
          f'centroid {fr["cen"]:.1f} x f0, harmonics {np.round(fr["harm"][:8]).astype(int).tolist()}')
    tmp = os.path.join(BUILD, 'saz')
    os.makedirs(tmp, exist_ok=True)
    res = []
    for prog in (104, 24, 25, 105, 106):
        mf = mido.MidiFile(type=0, ticks_per_beat=TPB)
        t = mido.MidiTrack()
        t += [mido.Message('program_change', program=prog, time=0),
              mido.Message('note_on', note=midi, velocity=80, time=10),
              mido.Message('note_off', note=midi, velocity=0, time=TPB * 6),
              mido.MetaMessage('end_of_track', time=TPB)]
        mf.tracks.append(t)
        mp = os.path.join(tmp, f'{prog}.mid')
        mf.save(mp)
        wp = mp[:-4] + '.wav'
        subprocess.run(['fluidsynth', '-ni', '-q', '-r', '48000', '-R', '0', '-C', '0',
                        '-o', 'audio.file.format=float', '-F', wp, a.sf2, mp],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        x, sr = sf.read(wp)
        f = features(x, sr, f0)
        d = (np.abs(f['harm'] - fr['harm']).mean() / 10 + abs(math.log(f['t20'] / fr['t20']))
             + abs(math.log(f['cen'] / fr['cen'])))
        res.append((d, prog))
        print(f'{GM_NAME[prog]:22s} decay {f["t20"]:.2f} s, centroid {f["cen"]:.1f} x f0, '
              f'harmonics {np.round(f["harm"][:8]).astype(int).tolist()}, distance {d:.2f}')
    for p in glob.glob(os.path.join(tmp, '*')):
        os.remove(p)
    os.rmdir(tmp)
    best = min(res)[1]
    print(f'closest: {GM_NAME[best]} (program {best})')


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sp = ap.add_subparsers(dest='cmd', required=True)
    p = sp.add_parser('midi'); p.add_argument('inp'); p.add_argument('out')
    p.add_argument('--saz', type=int, default=104)
    p.add_argument('--sb', default='', help='roles on lab22-sevdah.sf2, e.g. clarinet,cello,female,male,saz,sazlead,clar2,drone,bass,drums')
    p.add_argument('--versions', default='1,2,3,4,5,6',
                   help='1 clarinet, 2 cello, 3 ensemble, 4 saz, 5 saz and clarinet, 6 voices')
    p = sp.add_parser('render'); p.add_argument('out'); p.add_argument('sf2', nargs='+')
    p.add_argument('--only', default='', help='render only the MIDI files whose name has this')
    p = sp.add_parser('saztest'); p.add_argument('out'); p.add_argument('sf2'); p.add_argument('sample')
    a = ap.parse_args()
    {'midi': cmd_midi, 'render': cmd_render, 'saztest': cmd_saztest}[a.cmd](a)


if __name__ == '__main__':
    main()
