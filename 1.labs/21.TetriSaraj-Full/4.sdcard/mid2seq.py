#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 21: a .mid file into a .SEQ, the song that song_seq.sv plays.
#
#   mid2seq.py <song.mid> <out.SEQ> --bank GENMIDI.OP2 [--program n] [--title s]
#
# The PC does the slow part once: tempo, instruments, which note goes to
# which channel. What is left for the chip is a list: wait, then write.
#
# The file: 32 bytes of title (ASCII, zeros after it), then the events, 32
# bits each, low byte first:
#   [31:20] wait, ms after the event before
#   [19:18] 0 OFF, 1 ON, 2 REG, 3 END
#   [16:8]  the channel, 0 to 8 (REG: the OPL3's register)
#   [7:0]   the note, 60 = C4 (REG: the data)
#
# A song's instruments are its first events, plain register writes, so the
# chip needs no bank. A voice of an instrument takes a channel; a chord takes
# one a note, up to 9. The drums (MIDI channel 10) are left out.

import argparse
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "..", "4.sw", "music"))
import mid2c  # noqa: E402

OFF, ON, REG, END = range(4)
CHANNELS = 9
OP1 = [0, 1, 2, 8, 9, 10, 16, 17, 18]  # each channel's first operator; its second: + 3
GAP_MS = 5       # a key goes up this long before the note's end
WAIT_MAX = 4095


def voices(bank, program):
    """An instrument's voices: [16 bytes, the note offset]."""
    at = 8 + 36 * program
    n = 2 if struct.unpack_from("<H", bank, at)[0] & 4 else 1
    out = []
    for v in range(n):
        p = bank[at + 4 + 16 * v:at + 20 + 16 * v]
        out.append((p, struct.unpack_from("<h", p, 14)[0]))
    return out


def patch(chan, p):
    """The register writes that put voice p on a channel."""
    w = []
    for op, d in ((OP1[chan], p[0:6]), (OP1[chan] + 3, p[7:13])):
        w += [(0x20 + op, d[0]), (0x60 + op, d[1]), (0x80 + op, d[2]), (0xE0 + op, d[3]),
              (0x40 + op, (d[4] & 0xC0) | (d[5] & 0x3F))]
    return w + [(0xC0 + chan, (p[6] & 0x0F) | 0x30)]


def notes_of(path, program):
    """[start ms, end ms, key, program], the song's length in ms, its title."""
    div, tracks = mid2c.read_midi(path)
    tempos = sorted((e[0], e[2]) for tr in tracks for e in tr if e[1] == "tempo")
    names = [e[2] for tr in tracks for e in tr if e[1] == "name"]
    ms = lambda tick: round(mid2c.us_at(tick, tempos, div) / 1000)  # noqa: E731
    out, end = [], 0
    for tr in tracks:
        on = {}
        for e in tr:
            end = max(end, e[0])
            if e[1] in ("on", "off") and e[2] != 9:
                start = on.pop((e[2], e[3]), None)
                if start is not None and e[0] > start:
                    out.append((ms(start), ms(e[0]), e[3], program))
                if e[1] == "on":
                    on[e[2], e[3]] = e[0]
    title = mid2c.ascii_title(names[0]) if names else ""
    return sorted(out), ms(end), title


def convert(notes, end, bank):
    """The events, [ms, kind, number, data], in time."""
    ev = [(0, 0, REG, r, d) for r, d in ((0x105, 1), (0x104, 0), (0x001, 0x20), (0x0BD, 0))]
    free = [-1] * CHANNELS   # when each channel's note ends
    has = [None] * CHANNELS  # the voice on it
    cut = 0
    for t0, t1, key, program in notes:
        for v, (p, offset) in enumerate(voices(bank, program)):
            ready = [c for c in range(CHANNELS) if free[c] <= t0]
            if not ready:
                cut += 1
                continue
            same = [c for c in ready if has[c] == (program, v)]
            c = min(same or ready, key=lambda c: free[c])
            if has[c] != (program, v):
                has[c] = (program, v)
                ev += [(t0, 1, REG, r, d) for r, d in patch(c, p)]
            off = t1 - GAP_MS if t1 - t0 > 2 * GAP_MS else (t0 + t1) // 2
            ev.append((t0, 2, ON, c, max(0, min(107, key + offset))))
            ev.append((off, 0, OFF, c, 0))
            free[c] = t1
    ev.sort(key=lambda e: e[:2])  # at one time: keys up, then patches, then keys down
    return [(e[0], *e[2:]) for e in ev] + [(end, END, 0, 0)], cut


def encode(events):
    out, now = b"", 0
    for t, kind, num, dat in events:
        while t - now > WAIT_MAX:  # a long silence: a write that changes nothing
            out += struct.pack("<I", WAIT_MAX << 20 | REG << 18 | 0x01 << 8 | 0x20)
            now += WAIT_MAX
        out += struct.pack("<I", (t - now) << 20 | kind << 18 | num << 8 | dat)
        now = t
    return out


def make(mid, out, bank, program, title=None):
    notes, end, name = notes_of(mid, program)
    events, cut = convert(notes, end, bank)
    title = (title or name)[:31]
    data = title.encode("ascii", "replace").ljust(32, b"\0") + encode(events)
    with open(out, "wb") as f:
        f.write(data)
    print(f"{os.path.basename(out)}: {title}: {len(notes)} notes, {len(events)} events, "
          f"{end / 1000:.1f} s, {len(data)} bytes" + (f"; {cut} left out" if cut else ""))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("mid")
    ap.add_argument("out")
    ap.add_argument("--bank", required=True)
    ap.add_argument("--program", type=int, default=0)
    ap.add_argument("--title")
    a = ap.parse_args()
    make(a.mid, a.out, open(a.bank, "rb").read(), a.program, a.title)
