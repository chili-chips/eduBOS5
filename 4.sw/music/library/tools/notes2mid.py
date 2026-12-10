#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Song notation (.txt) to a one-track MIDI file (.mid); stdlib only.

  python3 notes2mid.py [--check] SONG.txt ... [-o DIR]

A song file: header lines "key: value", then "notes:" and the tune, bar by
bar, as printed (a key signature applies to every note; an accidental lasts
to the end of its bar, as in print).

Header keys: title, first_line, collector, collection, volume, number, page,
place, final (the last note: the mode's centre), singer, source,
tempo_text, bpm (beats a minute), beat (the beat's note value: 4 a quarter,
8 an eighth, 4. a dotted quarter), key (e.g. "Bb minor", "D major", "2b
minor", "0 major": the MIDI key signature), signature (optional: the printed
signature when it is not the key's, e.g. Kuhač's minor with its leading
note, "f# d#"), time (the first bar's), pickup (yes: the first bar may be
short), notes_text (free text: fermatas, what was left out). All but bpm,
beat, key, time and pickup go into the file as text events.

The tune, tokens apart by blanks:
  c5:4      pitch (letter, accidental # b n x bb, octave; C4 = middle C),
            length (1 2 4 8 16 32, dots after: 4. 8..)
  r:8       a rest
  ~:4       tied on: the pitch before, longer by this length
  ^         after a length: a fermata (the note is held twice as long, by
            halving the tempo for it: the bar grid stays)
  |         bar line; |: and :| repeats; [1 and [2 open first and second
            endings (an ending lasts up to its :| or a "]")
  [3/4]     a new time signature, at the start of a bar
  (3 ... )  a triplet: three notes in the time of two; (5:4 ... ) etc.
  "text"    a comment, ignored
  # ...     a whole line: a comment

--check: parse and check only (bar lengths, range), write nothing.
Every written file is read back and its notes compared with the song's.
"""

import os
import re
import struct
import sys
from fractions import Fraction as F

PPQ = 480
LOW, HIGH = 60, 84  # C4 .. C6: outside it, a warning

STEP = {"c": 0, "d": 2, "e": 4, "f": 5, "g": 7, "a": 9, "b": 11}
SHARPS = "fcgdaeb"
FLATS = "beadgcf"
MAJOR = {"C": 0, "G": 1, "D": 2, "A": 3, "E": 4, "B": 5, "F#": 6, "C#": 7,
         "F": -1, "Bb": -2, "Eb": -3, "Ab": -4, "Db": -5, "Gb": -6, "Cb": -7}
ACC = {"": None, "#": 1, "x": 2, "b": -1, "bb": -2, "n": 0}


class SongError(Exception):
    pass


def parse_key(text):
    """'Bb minor', '2b minor', '3# major' -> (sharps, minor)."""
    parts = text.split()
    tonic, mode = parts[0], (parts[1] if len(parts) > 1 else "major")
    minor = mode.lower().startswith("min")
    m = re.fullmatch(r"(\d)([#b])", tonic)
    if m:
        sf = int(m.group(1)) * (1 if m.group(2) == "#" else -1)
    elif tonic == "0":
        sf = 0
    else:
        t = tonic[0].upper() + tonic[1:]
        if minor:  # the relative major, a minor third up
            def pcl(k):
                return (STEP[k[0].lower()] + {"#": 1, "b": -1, "": 0}[k[1:]]) % 12
            pc = (pcl(t) + 3) % 12
            sf = min((MAJOR[k] for k in MAJOR if pcl(k) == pc), key=abs)
        else:
            sf = MAJOR[t]
    return sf, minor


def key_alter(sf):
    alt = {}
    if sf > 0:
        for ch in SHARPS[:sf]:
            alt[ch] = 1
    for ch in FLATS[:-sf if sf < 0 else 0]:
        alt[ch] = -1
    return alt


def parse_len(text):
    m = re.fullmatch(r"(1|2|4|8|16|32|64)(\.*)", text)
    if not m:
        raise SongError(f"bad length '{text}'")
    base = F(1, int(m.group(1)))  # of a whole note
    val, add = base, base
    for _ in m.group(2):
        add /= 2
        val += add
    return val


def read_song(path):
    head, body, in_notes = {}, [], False
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            if in_notes:
                body.append(line.split("#", 1)[0] if line.lstrip().startswith("#") else line)
                continue
            s = line.strip()
            if not s or s.startswith("#"):
                continue
            if s == "notes:":
                in_notes = True
                continue
            k, _, v = s.partition(":")
            head[k.strip()] = v.strip()
    for k in ("title", "collector", "bpm", "beat", "key", "time"):
        if k not in head:
            raise SongError(f"{path}: no '{k}:'")
    return head, " ".join(body)


def tokenize(body):
    body = re.sub(r'"[^"]*"', " ", body)
    body = body.replace("|:", " |: ").replace(":|", " :| ")
    body = re.sub(r"(?<![:\s])\|(?![:])", " | ", body)
    return body.split()


def compile_song(head, body, where=""):
    """-> bars: list of dict(time, events[(kind, pitch|None, length, fermata)],
    ending, rep_start, rep_end); length in whole notes."""
    sf, _ = parse_key(head["key"])
    kalt = key_alter(sf)
    if head.get("signature"):
        kalt = {}
        for s in head["signature"].split():
            m = re.fullmatch(r"([a-g])([#b])", s)
            if not m:
                raise SongError(f"{where}: bad signature '{s}'")
            kalt[m.group(1)] = 1 if m.group(2) == "#" else -1
    time = tuple(int(x) for x in head["time"].split("/"))
    bars, cur = [], None
    tup = None  # (num, den)
    last_pitch = None
    pending_start = False
    ending = None

    def new_bar():
        nonlocal cur
        cur = {"time": time, "events": [], "ending": ending, "rep_start": pending_start,
               "rep_end": False, "acc": {}}
        bars.append(cur)

    new_bar()
    for tok in tokenize(body):
        if tok in ("|", "|:", ":|", "||"):
            if tok == ":|":
                cur["rep_end"] = True
                ending = None
            if cur["events"] or tok == ":|":
                pending_start = tok == "|:"
                if cur["events"]:
                    new_bar()
                cur["rep_start"] = cur["rep_start"] or pending_start
            else:
                cur["rep_start"] = cur["rep_start"] or tok == "|:"
            pending_start = False
            continue
        if tok == "]":
            ending = None
            cur["ending"] = None if not cur["events"] else cur["ending"]
            continue
        m = re.fullmatch(r"\[(\d)", tok)
        if m:
            ending = int(m.group(1))
            cur["ending"] = ending
            continue
        m = re.fullmatch(r"\[(\d+)/(\d+)\]", tok)
        if m:
            time = (int(m.group(1)), int(m.group(2)))
            cur["time"] = time
            continue
        m = re.fullmatch(r"\((\d+)(?::(\d+))?", tok)
        if m:
            n = int(m.group(1))
            d = int(m.group(2)) if m.group(2) else {2: 3, 3: 2, 5: 4, 6: 4, 7: 4}[n]
            tup = (n, d)
            continue
        if tok == ")":
            tup = None
            continue
        m = re.fullmatch(r"(r|~|[a-g](?:bb|b|#|x|n)?\d):([0-9.]+)(\^?)", tok)
        if not m:
            raise SongError(f"{where}: bad token '{tok}' in bar {len(bars)}")
        p, ln, ferm = m.group(1), parse_len(m.group(2)), bool(m.group(3))
        if tup:
            ln = ln * tup[1] / tup[0]
        if p == "r":
            cur["events"].append(["rest", None, ln, ferm])
        elif p == "~":
            if last_pitch is None:
                raise SongError(f"{where}: tie with no note before, bar {len(bars)}")
            cur["events"].append(["tie", last_pitch, ln, ferm])
        else:
            letter, acc, octv = p[0], p[1:-1], int(p[-1])
            k = (letter, octv)
            if ACC[acc] is not None:
                cur["acc"][k] = ACC[acc]
            alt = cur["acc"].get(k, kalt.get(letter, 0))
            midi = 12 * (octv + 1) + STEP[letter] + alt
            last_pitch = midi
            cur["events"].append(["note", midi, ln, ferm])
    if not cur["events"]:
        bars.pop()
    return bars


def check_bars(bars, head, where):
    errs, warns = [], []
    pickup = head.get("pickup", "no").lower().startswith("y")
    lens = []
    for i, b in enumerate(bars):
        want = F(b["time"][0], b["time"][1])
        got = sum(e[2] for e in b["events"])
        lens.append((got, want))
        if got != want:
            first, last = i == 0, i == len(bars) - 1
            if pickup and (first or last) and got < want:
                continue
            if b.get("rep_end") and got < want and pickup:
                continue
            errs.append(f"{where}: bar {i + 1}: {got} of {want}")
        for e in b["events"]:
            if e[0] == "note" and not LOW <= e[1] <= HIGH:
                warns.append(f"{where}: bar {i + 1}: pitch {e[1]} outside C4..C6")
    if pickup and len(bars) > 1:
        a, last = lens[0][0], lens[-1][0]
        if lens[0][0] < lens[0][1] and lens[-1][0] < lens[-1][1] and a + last != lens[0][1]:
            warns.append(f"{where}: pickup {a} + last bar {last} != a bar")
    return errs, warns


def unroll(bars):
    """Expand repeats and endings into play order."""
    order, i, start, done = [], 0, 0, set()
    while i < len(bars):
        b = bars[i]
        if b["rep_start"]:
            start = i
        passno = 2 if (start in done) else 1
        if b["ending"] is not None and b["ending"] != passno:
            i += 1
            continue
        order.append(b)
        if b["rep_end"] and start not in done:
            done.add(start)
            i = start
            # the first bar of a repeat is not a new start the second time
            continue
        i += 1
    return order


def vlq(n):
    out = [n & 0x7F]
    n >>= 7
    while n:
        out.append(0x80 | (n & 0x7F))
        n >>= 7
    return bytes(reversed(out))


def meta(t, data):
    return b"\xff" + bytes([t]) + vlq(len(data)) + data


def beat_value(head):
    return parse_len(head["beat"])  # whole notes


def to_events(head, bars):
    """-> (abs-tick events, notes[(start, dur, pitch)])."""
    bpm = float(head["bpm"])
    # MIDI tempo: microseconds a quarter
    qpm = bpm * float(beat_value(head) * 4)
    us = round(60_000_000 / qpm)
    sf, minor = parse_key(head["key"])
    ev = []  # (tick, order, bytes)
    for k, label in (("title", 0x03),):
        ev.append((0, 0, meta(label, head[k].encode("utf-8"))))
    ev.append((0, 1, meta(0x02, head.get("copyright", "Melody public domain; transcription 2026 Chili.CHIPS, BSD-3-Clause").encode("utf-8"))))
    for k in ("first_line", "collector", "collection", "volume", "number", "page", "place", "final", "signature",
              "singer", "source", "tempo_text", "notes_text"):
        if head.get(k):
            ev.append((0, 2, meta(0x01, f"{k}: {head[k]}".encode("utf-8"))))
    ev.append((0, 3, meta(0x51, us.to_bytes(3, "big"))))
    ev.append((0, 3, meta(0x59, struct.pack("bB", sf, 1 if minor else 0))))
    ev.append((0, 4, b"\xc0\x00"))  # program 0, channel 1
    tick, last_time, notes = 0, None, []
    open_note = None  # [start, dur, pitch]
    for b in unroll(bars):
        if b["time"] != last_time:
            n, d = b["time"]
            ev.append((tick, 3, meta(0x58, bytes([n, d.bit_length() - 1, 24, 8]))))
            last_time = b["time"]
        for kind, p, ln, ferm in b["events"]:
            t = int(ln * 4 * PPQ)
            if ln * 4 * PPQ != t:
                raise SongError(f"length {ln} is not a whole number of ticks")
            if kind == "tie":
                if open_note is None or open_note[2] != p:
                    raise SongError("tie to a different note")
                open_note[1] += t
            else:
                if open_note:
                    notes.append(tuple(open_note))
                    open_note = None
                if kind == "note":
                    open_note = [tick, t, p]
            if ferm:
                ev.append((tick, 3, meta(0x51, (us * 2).to_bytes(3, "big"))))
                ev.append((tick + t, 3, meta(0x51, us.to_bytes(3, "big"))))
            tick += t
    if open_note:
        notes.append(tuple(open_note))
    for s, d, p in notes:
        ev.append((s + d, 5, bytes([0x80, p, 0])))   # off before on at the same tick
        ev.append((s, 6, bytes([0x90, p, 80])))
    ev.sort(key=lambda e: (e[0], e[1]))
    return ev, tick, notes


def write_mid(path, ev, end):
    trk, now = b"", 0
    for t, _, data in ev:
        trk += vlq(t - now) + data
        now = t
    trk += vlq(max(0, end - now)) + meta(0x2F, b"")
    with open(path, "wb") as fh:
        fh.write(b"MThd" + struct.pack(">IHHH", 6, 0, 1, PPQ))
        fh.write(b"MTrk" + struct.pack(">I", len(trk)) + trk)


def read_mid(path):
    """-> notes[(start, dur, pitch)], metas{type: [data]}; format 0, one track."""
    data = open(path, "rb").read()
    assert data[:4] == b"MThd"
    pos = 8 + struct.unpack(">I", data[4:8])[0]
    assert data[pos:pos + 4] == b"MTrk"
    ln = struct.unpack(">I", data[pos + 4:pos + 8])[0]
    p, end, tick, run = pos + 8, pos + 8 + ln, 0, 0
    on, notes, metas = {}, [], {}

    def rvlq():
        nonlocal p
        v = 0
        while True:
            c = data[p]
            p += 1
            v = (v << 7) | (c & 0x7F)
            if not c & 0x80:
                return v
    while p < end:
        tick += rvlq()
        st = data[p]
        if st == 0xFF:
            t = data[p + 1]
            p += 2
            n = rvlq()
            metas.setdefault(t, []).append((tick, data[p:p + n]))
            p += n
            continue
        if st & 0x80:
            run = st
            p += 1
        hi = run & 0xF0
        if hi in (0xC0, 0xD0):
            p += 1
            continue
        a, b = data[p], data[p + 1]
        p += 2
        if hi == 0x90 and b > 0:
            on[a] = tick
        elif hi in (0x80, 0x90):
            s = on.pop(a)
            notes.append((s, tick - s, a))
    notes.sort()
    return notes, metas


def main(argv):
    check_only = "--check" in argv
    args = [a for a in argv if a != "--check"]
    out = None
    if "-o" in args:
        i = args.index("-o")
        out = args[i + 1]
        del args[i:i + 2]
    bad = 0
    for path in args:
        name = os.path.splitext(os.path.basename(path))[0]
        try:
            head, body = read_song(path)
            bars = compile_song(head, body, name)
            errs, warns = check_bars(bars, head, name)
            for w in warns:
                print("warning:", w)
            if errs:
                for e in errs:
                    print("error:", e)
                bad += 1
                continue
            ev, end, notes = to_events(head, bars)
            lo = min(n[2] for n in notes)
            hi = max(n[2] for n in notes)
            print(f"{name}: {len(bars)} bars, {len(notes)} notes, {lo}..{hi}")
            if check_only:
                continue
            dst = os.path.join(out or os.path.dirname(path), name + ".mid")
            write_mid(dst, ev, end)
            back, _ = read_mid(dst)
            if back != sorted(notes):
                print(f"error: {name}: notes read back differ")
                bad += 1
        except (SongError, KeyError, ValueError) as e:
            print(f"error: {name}: {e}")
            bad += 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
