#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Standard MIDI Files (.mid, type 0 or 1) to C tables for the firmware's
# sequencer (5.build/sw/examples/synth.h: seq_next()). Python 3, stdlib only.
#
#   usage: mid2c.py [--check] -o <out.h> <file.mid>...
#
# A score per file, named after the file (sto-cu-majko.mid: sto_cu_majko):
#   static const note_t <name>_notes[] = {{note, len}, ...};
#   static const score_t <name> = {"<title>", <name>_notes, <count>, <unit_us>};
# note: the MIDI note number (60 = C4), 0 a rest, 255 (TIE) the note before
# held on; len: in units of unit_us microseconds, 1 to 255. The unit is the
# greatest common divisor of all lengths, in ticks (one tempo) or in ms (the
# tempo changes during the tune). A longer note goes on with TIE entries.
# The title: the melody track's name (else the file's first name), in ASCII
# (Bosnian letters: s for š, dj for đ, ...).
#
# The melody: the first track with notes on a channel other than 10 (the
# drums), and of it only that channel. A note that starts before the last
# one has ended cuts it off (a mono synth: the last note wins). Velocity,
# program, controllers, pitch bend and lyrics are ignored. The time before
# the first note and after the last (to the track's end) are rests.
#
# Rejected (an error, exit 1): a type 2 file, SMPTE time division, no melody
# notes, notes that start together (a chord), note number 0.
#
# --check: write nothing; exit 1 if <out.h> differs from what it would be
# (the build's check that the generated header is up to date).

import math
import os
import re
import sys
import unicodedata

TIE = 255
NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]


class MidiError(Exception):
    pass


def varlen(d, i):
    v = 0
    while True:
        b = d[i]
        i += 1
        v = (v << 7) | (b & 0x7F)
        if b < 0x80:
            return v, i


def read_track(d):
    """The track's events, (tick, kind, data): ('on', ch, key, vel),
    ('off', ch, key), ('tempo', us), ('name', bytes), ('timesig', num, den),
    ('end',)."""
    ev, t, i, status = [], 0, 0, 0
    while i < len(d):
        dt, i = varlen(d, i)
        t += dt
        b = d[i]
        if b == 0xFF:  # meta
            typ = d[i + 1]
            n, i = varlen(d, i + 2)
            data = d[i:i + n]
            i += n
            if typ == 0x51 and n == 3:
                ev.append((t, "tempo", int.from_bytes(data, "big")))
            elif typ == 0x03:
                ev.append((t, "name", data))
            elif typ == 0x58 and n >= 2:
                ev.append((t, "timesig", data[0], 1 << data[1]))
            elif typ == 0x2F:
                ev.append((t, "end"))
                break
            continue
        if b in (0xF0, 0xF7):  # sysex
            n, i = varlen(d, i + 1)
            i += n
            continue
        if b & 0x80:
            status = b
            i += 1
        elif status == 0:
            raise MidiError("running status without a status byte")
        hi, ch = status & 0xF0, status & 0x0F
        nbytes = 1 if hi in (0xC0, 0xD0) else 2
        a = d[i:i + nbytes]
        i += nbytes
        if hi == 0x90 and a[1] > 0:
            ev.append((t, "on", ch, a[0], a[1]))
        elif hi in (0x80, 0x90):
            ev.append((t, "off", ch, a[0]))
    if not ev or ev[-1][1] != "end":
        ev.append((t, "end"))
    return ev


def read_midi(path):
    d = open(path, "rb").read()
    if d[:4] != b"MThd":
        raise MidiError("not a Standard MIDI File")
    hlen = int.from_bytes(d[4:8], "big")
    fmt, ntrk, div = (int.from_bytes(d[8 + 2 * k:10 + 2 * k], "big") for k in range(3))
    if fmt == 2:
        raise MidiError("type 2 (independent patterns): only type 0 or 1")
    if div & 0x8000:
        raise MidiError("SMPTE time division: only ticks per quarter note")
    tracks, i = [], 8 + hlen
    while len(tracks) < ntrk and i + 8 <= len(d):
        n = int.from_bytes(d[i + 4:i + 8], "big")
        if d[i:i + 4] == b"MTrk":
            tracks.append(read_track(d[i + 8:i + 8 + n]))
        i += 8 + n
    return div, tracks


def ascii_title(raw):
    s = raw.decode("utf-8", errors="replace")
    s = s.replace("đ", "dj").replace("Đ", "Dj")
    s = unicodedata.normalize("NFKD", s)
    return "".join(c for c in s if ord(c) < 128 and c.isprintable()).strip()


def melody(div, tracks, path):
    """[(note, ticks)] with 0 for a rest, the tempo map, the time
    signatures, the title."""
    tempos = sorted((e[0], e[2]) for tr in tracks for e in tr if e[1] == "tempo")
    sigs = sorted((e[0], e[2], e[3]) for tr in tracks for e in tr if e[1] == "timesig")
    names = [e[2] for tr in tracks for e in tr if e[1] == "name"]
    for tr in tracks:
        ons = [e for e in tr if e[1] == "on" and e[2] != 9]
        if ons:
            break
    else:
        raise MidiError("no melody notes (none outside channel 10)")
    ch = ons[0][2]
    tname = [e[2] for e in tr if e[1] == "name"]
    title = ascii_title((tname or names or [os.path.basename(path).encode()])[0])
    end = max(e[0] for e in tr)
    notes = []  # [start, key, stop]
    for e in tr:
        if e[1] not in ("on", "off") or e[2] != ch:
            continue
        t = e[0]
        if e[1] == "on":
            if e[3] == 0:
                raise MidiError(f"note number 0 at tick {t}: 0 is the rest code")
            if notes and notes[-1][0] == t:
                raise MidiError(f"two notes start at tick {t} (a chord): one melody only")
            if notes and notes[-1][2] is None:
                notes[-1][2] = t  # the new note cuts the last one off
            notes.append([t, e[3], None])
        elif notes and notes[-1][1] == e[3] and notes[-1][2] is None:
            notes[-1][2] = t
    if notes[-1][2] is None:
        notes[-1][2] = end
    out, t = [], 0
    for start, key, stop in notes:
        if start > t:
            out.append((0, start - t))
        if stop > start:
            out.append((key, stop - start))
        t = max(t, stop)
    if end > t:
        out.append((0, end - t))
    return out, tempos, sigs, title


def us_at(tick, tempos, div):
    """Microseconds from the start to a tick, through the tempo map."""
    us, last, tempo = 0.0, 0, 500000  # 120 a quarter until the first tempo
    for t, v in tempos:
        if t >= tick:
            break
        us += (t - last) * tempo / div
        last, tempo = t, v
    return us + (tick - last) * tempo / div


def score(path):
    div, tracks = read_midi(path)
    tones, tempos, sigs, title = melody(div, tracks, path)
    starts, t = [], 0
    for _, ticks in tones:
        starts.append(t)
        t += ticks
    first = [v for tt, v in tempos if tt <= starts[0]]
    one_tempo = len({v for tt, v in tempos if tt > 0} | set(first[-1:])) <= 1
    if one_tempo:
        tempo = first[-1] if first else (tempos[0][1] if tempos else 500000)
        unit = math.gcd(*(ticks for _, ticks in tones))
        unit_us = round(unit * tempo / div)
        lens = [ticks // unit for _, ticks in tones]
        how = f"{unit} ticks at {tempo} us a quarter, {div} ticks a quarter"
    else:  # tempo changes: lengths in ms
        ms = [round(us_at(s + n, tempos, div) / 1000) - round(us_at(s, tempos, div) / 1000)
              for s, (_, n) in zip(starts, tones)]
        unit = math.gcd(*(m for m in ms if m > 0)) or 1
        unit_us = unit * 1000
        lens = [m // unit for m in ms]
        how = f"{unit} ms (tempo changes: lengths rounded to 1 ms)"
    out = []
    for (key, _), n, s in zip(tones, lens, starts):
        first_entry = True
        while n > 0:
            k = min(n, 255)
            out.append((key if first_entry or key == 0 else TIE, k, s if first_entry else None))
            first_entry = False
            n -= k
    return title, out, unit_us, how, sigs, div


def note_name(key):
    if key == 0:
        return "-"
    if key == TIE:
        return "~"
    return f"{NAMES[key % 12]}{key // 12 - 1}"


def bar_starts(sigs, div, total):
    """The ticks where bars begin, from the time signatures (4/4 if none)."""
    bars, t = set(), 0
    sigs = sigs or [(0, 4, 4)]
    if sigs[0][0] > 0:
        sigs = [(0, 4, 4)] + sigs
    for k, (st, num, den) in enumerate(sigs):
        t = st
        nxt = sigs[k + 1][0] if k + 1 < len(sigs) else total + 1
        bar = num * div * 4 // den
        while t < nxt and bar > 0:
            bars.add(t)
            t += bar
    return bars


def c_name(path):
    n = re.sub(r"[^0-9a-zA-Z]+", "_", os.path.splitext(os.path.basename(path))[0]).strip("_")
    return ("s_" + n if n[:1].isdigit() else n).lower()


def emit(paths):
    # REUSE-IgnoreStart (the generated file's header, not this file's)
    lines = [
        "// SPDX-FileCopyrightText: 2026 Chili.CHIPS",
        "//",
        "// SPDX-License-Identifier: BSD-3-Clause",
        # REUSE-IgnoreEnd
        "",
        "// Generated by 5.build/sw/music/mid2c.py from the .mid files of",
        "// 5.build/sw/music (make -C 5.build music). Do not edit: edit the .mid",
        "// files and generate it again. Include after synth.h (note_t, score_t).",
        "// A note: {MIDI note number (60 = C4; 0 a rest, TIE held on), length in",
        "// units}; a score: {title, notes, count, unit in us}. A line a bar.",
        "",
        "#ifndef MUSIC_SCORES_H",
        "#define MUSIC_SCORES_H",
    ]
    for path in paths:
        try:
            title, notes, unit_us, how, sigs, div = score(path)
        except (MidiError, IndexError, ValueError) as e:
            raise MidiError(f"{path}: {e}") from e
        name = c_name(path)
        units = sum(n for _, n, _ in notes)
        lines += [
            "",
            f"// {os.path.basename(path)}: \"{title}\", {len(notes)} notes, "
            f"{units * unit_us / 1e6:.2f} s;",
            f"// a unit: {unit_us} us ({how})",
            f"static const note_t {name}_notes[] = {{",
        ]
        bars = bar_starts(sigs, div, max((s for _, _, s in notes if s is not None), default=0))
        row, names = [], []

        def flush():
            if row:
                lines.append("    " + " ".join(row) + "  // " + " ".join(names))
                row.clear()
                names.clear()

        for key, n, start in notes:
            if start in bars or len(row) == 8:
                flush()
            row.append(f"{{{key}, {n}}},")
            names.append(note_name(key))
        flush()
        lines += ["};",
                  f"static const score_t {name} = {{\"{title}\", {name}_notes, "
                  f"{len(notes)}, {unit_us}}};"]
    lines += ["", "#endif  // MUSIC_SCORES_H", ""]
    return "\n".join(lines)


def main():
    args = sys.argv[1:]
    check = "--check" in args
    if check:
        args.remove("--check")
    if len(args) < 3 or args[0] != "-o":
        sys.exit("usage: mid2c.py [--check] -o <out.h> <file.mid>...")
    out, paths = args[1], args[2:]
    try:
        text = emit(paths)
    except (MidiError, OSError) as e:
        sys.exit(f"mid2c: {e}")
    if check:
        old = open(out, encoding="utf-8").read() if os.path.exists(out) else ""
        if old != text:
            sys.exit(f"mid2c: {out} is not up to date with the .mid files: "
                     "make -C 5.build music")
        print(f"mid2c: {out} up to date ({len(paths)} scores)")
        return 0
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print(f"mid2c: {out}, {len(paths)} scores")
    return 0


if __name__ == "__main__":
    sys.exit(main())
