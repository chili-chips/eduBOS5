#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19's test music for the OPL3: register writes with their timing.
# Python 3, stdlib only.
#
#   usage: make_vgm.py [--check] [-o <dir>]
#
# Writes into <dir> (default: this folder):
#   opl3-test.vgm       a VGM file (YMF262, 14.31818 MHz), for any VGM player
#   opl3-test.INIT.vh   the same, as the ROM of vgm_player.sv
#   opl3-test.sections  the sections' numbers and names, for the bench
# --check: write nothing; exit 1 if a file differs from what it would be.
#
# The music: a short test of each part of the chip (one section each), then
# four bars of a sevdalinka from 4.sw/music/library, public domain.
#
# The ROM: one 18-bit word per entry, kind in [17:16]:
#   0, 1  write: bank 0 or 1, register [15:8], data [7:0]
#   2     wait: [15:0] samples (49 716 Hz), 1 or more
#   3     mark: section [15:0]; 0xffff: the end, start again
# The player writes at most WR_MAX registers between two samples.

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
sys.path.insert(0, os.path.join(REPO, "4.sw", "music"))
import mid2c  # noqa: E402  (the MIDI reader of the firmware's tables)

RATE = 14318181.818 / 288  # 49 715.909 Hz
VGM_RATE = 44100
WR_MAX = 32  # register writes between two samples
SONG = os.path.join(REPO, "4.sw", "music", "library", "kuhac-1-0075-ali-djepjen-srma-jelek.mid")
BARS = 4
END = 0xFFFF

# operator offsets of the 2-op channels 0 to 8 (bank 0 or 1): modulator, carrier
OPS = [(0x00, 0x03), (0x01, 0x04), (0x02, 0x05), (0x08, 0x0B), (0x09, 0x0C),
       (0x0A, 0x0D), (0x10, 0x13), (0x11, 0x14), (0x12, 0x15)]


class Tune:
    def __init__(self):
        self.t = 0  # now, in samples
        self.ev = []  # (time, kind, a, b)
        self.names = []
        self.n_now = 0  # writes at time t

    def w(self, reg, data, bank=0):
        if self.n_now == WR_MAX:
            self.wait(1)
        self.ev.append((self.t, bank, reg, data))
        self.n_now += 1

    def wait(self, samples):
        if samples > 0:
            self.t += samples
            self.n_now = 0

    def sec(self, s):
        self.wait(round(s * RATE))

    def mark(self, name):
        self.ev.append((self.t, 3, len(self.names), 0))
        self.names.append(name)

    # an operator: AM, VIB, EGT (sustain), KSR, MULT; KSL, TL; AR, DR; SL, RR; WS
    def op(self, o, bank=0, am=0, vib=0, egt=1, ksr=0, mult=1, ksl=0, tl=0,
           ar=15, dr=0, sl=0, rr=15, ws=0):
        self.w(0x20 + o, am << 7 | vib << 6 | egt << 5 | ksr << 4 | mult, bank)
        self.w(0x40 + o, ksl << 6 | tl, bank)
        self.w(0x60 + o, ar << 4 | dr, bank)
        self.w(0x80 + o, sl << 4 | rr, bank)
        self.w(0xE0 + o, ws, bank)

    # a channel: outputs (bits D C B A), feedback, connection
    def ch(self, c, bank=0, out=0x3, fb=0, cnt=0):
        self.w(0xC0 + c, out << 4 | fb << 1 | cnt, bank)

    def key(self, c, hz, on, bank=0):
        block, fnum = fnum_of(hz)
        self.w(0xA0 + c, fnum & 0xFF, bank)
        self.w(0xB0 + c, on << 5 | block << 2 | fnum >> 8, bank)


def fnum_of(hz):
    """The OPL3's F-number and block: f = fnum x 49 716 / 2^(20 - block)."""
    for block in range(8):
        fnum = round(hz * (1 << (20 - block)) / RATE)
        if fnum < 1024:
            return block, fnum
    raise ValueError(hz)


def midi_hz(key):
    return 440.0 * 2 ** ((key - 69) / 12)


def silent_mod(t, o, bank=0):
    """A modulator that never sounds: attack rate 0 keeps it off."""
    t.op(o, bank, ar=0, tl=63)


def clear(t):
    """OPL3 mode, every register of both banks 0 (TL 63: quiet)."""
    t.w(0x05, 0x01, 1)
    for bank in (0, 1):
        t.w(0x04 if bank else 0x08, 0x00, bank)
        for base in (0x20, 0x60, 0x80, 0xE0):
            for o in range(0x16):
                if (o & 7) < 6:
                    t.w(base + o, 0, bank)
        for o in range(0x16):
            if (o & 7) < 6:
                t.w(0x40 + o, 0x3F, bank)
        for base in (0xA0, 0xB0, 0xC0):
            for c in range(9):
                t.w(base + c, 0, bank)
    t.w(0x01, 0x20)  # WSE: all waveforms
    t.w(0xBD, 0x00)


def tests(t):
    m, c = OPS[0]
    a4 = 440.0

    t.mark("init")
    clear(t)
    t.sec(0.02)

    # 1. one operator, each waveform: the carrier alone, the modulator off
    t.mark("waveforms")
    t.ch(0, out=0x3, cnt=1)
    silent_mod(t, m)
    for ws in range(8):
        t.op(c, ar=13, dr=4, sl=3, rr=8, ws=ws)
        t.key(0, a4, 1)
        t.sec(0.12)
        t.key(0, a4, 0)
        t.sec(0.04)

    # 2. FM: a modulator bends the carrier's phase
    t.mark("fm-pair")
    t.ch(0, out=0x3, cnt=0)
    t.op(m, mult=2, tl=24, ar=15, dr=3, sl=4, egt=0, rr=6)
    t.op(c, mult=1, ar=14, dr=2, sl=2, rr=6)
    for hz in (a4, 330.0):
        t.key(0, hz, 1)
        t.sec(0.15)
        t.key(0, hz, 0)
        t.sec(0.03)

    # 3. feedback: the modulator alone (CNT 1), its output back to its phase
    t.mark("feedback")
    t.op(c, ar=0, tl=63)
    t.op(m, mult=1, tl=0, ar=15, sl=0, rr=8)
    for fb in (0, 2, 4, 6, 7):
        t.ch(0, out=0x3, fb=fb, cnt=1)
        t.key(0, 220.0, 1)
        t.sec(0.08)
        t.key(0, 220.0, 0)
        t.sec(0.02)

    # 4. key scaling: a high note, KSL and KSR on, fast decay
    t.mark("ksl-ksr")
    t.ch(0, out=0x3, cnt=1)
    silent_mod(t, m)
    t.op(c, ksr=1, ksl=3, ar=12, dr=7, sl=6, egt=0, rr=9)
    t.key(0, 1760.0, 1)
    t.sec(0.12)
    t.key(0, 1760.0, 0)
    t.sec(0.04)

    # 5. vibrato and tremolo, the deep ones
    t.mark("vib-trem")
    t.w(0xBD, 0xC0)
    t.op(c, am=1, vib=1, ar=15, rr=10)
    t.key(0, a4, 1)
    t.sec(0.5)
    t.key(0, a4, 0)
    t.w(0xBD, 0x00)
    t.sec(0.04)

    # 6. 4 operators: channels 0 and 3 as one, the four connections
    t.mark("4op")
    m3, c3 = OPS[3]
    t.w(0x04, 0x01, 1)
    t.op(m, mult=1, tl=20, ar=15, rr=8)
    t.op(c, mult=2, tl=18, ar=15, rr=8)
    t.op(m3, mult=3, tl=22, ar=15, rr=8)
    t.op(c3, mult=1, tl=0, ar=14, dr=3, sl=2, rr=8)
    for cnt0, cnt3 in ((0, 0), (1, 0), (0, 1), (1, 1)):
        t.ch(0, out=0x3, fb=3, cnt=cnt0)
        t.ch(3, out=0x3, cnt=cnt3)
        t.key(0, 262.0, 1)
        t.sec(0.12)
        t.key(0, 262.0, 0)
        t.sec(0.03)
    t.w(0x04, 0x00, 1)

    # 7. the outputs: A, B, A+B, C, D, all four (the OPL3 has four)
    t.mark("outputs")
    t.ch(0, out=0x1, cnt=1)
    silent_mod(t, m)
    t.op(c, ar=15, rr=12)
    t.key(0, a4, 1)
    for out in (0x1, 0x2, 0x3, 0x4, 0x8, 0xF):
        t.ch(0, out=out, cnt=1)
        t.sec(0.06)
    t.key(0, a4, 0)
    t.ch(0, out=0x3, cnt=1)
    t.sec(0.03)

    # 8. rhythm: channels 6, 7, 8 as five drums
    t.mark("rhythm")
    t.w(0xBD, 0x20)
    m6, c6 = OPS[6]
    m7, c7 = OPS[7]
    m8, c8 = OPS[8]
    t.ch(6, out=0x3, fb=4, cnt=0)
    t.ch(7, out=0x3)
    t.ch(8, out=0x3)
    t.op(m6, ar=15, dr=6, tl=10, egt=0, rr=7)
    t.op(c6, ar=15, dr=5, egt=0, rr=7)
    t.op(m7, ar=15, dr=8, egt=0, rr=8, tl=2)   # hi-hat
    t.op(c7, ar=15, dr=7, egt=0, rr=7, tl=2)   # snare
    t.op(m8, ar=15, dr=5, egt=0, rr=6, tl=4)   # tom
    t.op(c8, ar=15, dr=8, egt=0, rr=8, tl=4)   # cymbal
    t.key(6, 60.0, 0)
    t.key(7, 380.0, 0)
    t.key(8, 260.0, 0)
    for bit in (0x10, 0x08, 0x04, 0x02, 0x01, 0x1F):
        t.w(0xBD, 0x20 | bit)
        t.sec(0.10)
        t.w(0xBD, 0x20)
        t.sec(0.02)
    t.w(0xBD, 0x00)

    # 9. OPL2 mode: NEW 0; a note on channel 0, waveform 1 (WSE)
    t.mark("opl2")
    t.w(0x05, 0x00, 1)
    t.ch(0, out=0x3, cnt=1)
    silent_mod(t, m)
    t.op(c, ar=14, dr=3, sl=2, rr=8, ws=1)
    t.key(0, a4, 1)
    t.sec(0.15)
    t.key(0, a4, 0)
    t.sec(0.04)
    t.w(0x05, 0x01, 1)


def song(t):
    div, tracks = mid2c.read_midi(SONG)
    tones, tempos, sigs, _ = mid2c.melody(div, tracks, SONG)
    tempo = tempos[0][1] if tempos else 500000
    num, den = (sigs[0][1], sigs[0][2]) if sigs else (4, 4)
    end = BARS * num * div * 4 // den
    s_tick = tempo / div / 1e6 * RATE  # samples a tick

    t.mark("sevdalinka")
    # a reed-like voice on channels 0 and 1, by turns: a note rings out
    # while the next one starts
    for ch in (0, 1):
        m, c = OPS[ch]
        t.ch(ch, out=0x3, fb=5, cnt=0)
        t.op(m, mult=1, tl=26, ar=13, dr=2, sl=3, rr=7, vib=1)
        t.op(c, mult=1, tl=0, ar=12, dr=1, sl=2, rr=7, vib=1, am=1)
    t.w(0xBD, 0x40)
    tick, ch, start = 0, 0, t.t
    keys = [None, None]
    for key, ticks in tones:
        if tick >= end:
            break
        ticks = min(ticks, end - tick)
        if key:
            if keys[ch]:
                t.key(ch, keys[ch], 0)
            keys[ch] = midi_hz(key)
            t.key(ch, keys[ch], 1)
            ch ^= 1
        tick += ticks
        t.wait(start + round(tick * s_tick) - t.t)
    for c in (0, 1):
        if keys[c]:
            t.key(c, keys[c], 0)
    t.w(0xBD, 0x00)
    t.sec(0.3)


def build():
    t = Tune()
    tests(t)
    song(t)
    t.ev.append((t.t, 3, END, 0))
    return t


def rom(t):
    words, now = [], 0
    for time, kind, a, b in t.ev:
        while time > now:
            n = min(time - now, 0xFFFF)
            words.append(2 << 16 | n)
            now += n
        if kind == 3:
            words.append(3 << 16 | a)
        else:
            words.append(kind << 16 | a << 8 | b)
    return words


def vh(words, names):
    # the header, split so that REUSE does not read it as this file's
    lines = ["// SPDX-" "FileCopyrightText: 2026 Chili.CHIPS", "//",
             "// SPDX-" "License-Identifier: BSD-3-Clause", "",
             "// Generated by make_vgm.py: the ROM of vgm_player.sv, lab 19's test music.",
             "// [17:16] 0, 1: write bank 0, 1, register [15:8], data [7:0]; 2: wait",
             "// [15:0] samples; 3: mark, section [15:0] (ffff: the end).",
             f"// {len(words)} words; sections: " + ", ".join(names), ""]
    lines += [f"rom[{i}] = 18'h{w:05x};" for i, w in enumerate(words)]
    return "\n".join(lines) + "\n"


def vgm(t):
    body, now = bytearray(), 0
    for time, kind, a, b in t.ev:
        target = round(time * VGM_RATE / RATE)
        while target > now:
            n = min(target - now, 0xFFFF)
            body += bytes([0x61, n & 0xFF, n >> 8])
            now += n
        if kind in (0, 1):
            body += bytes([0x5E + kind, a, b])
    body.append(0x66)
    h = bytearray(0x100)
    h[0:4] = b"Vgm "
    h[4:8] = (0x100 + len(body) - 4).to_bytes(4, "little")    # EOF offset
    h[8:12] = (0x151).to_bytes(4, "little")                   # version 1.51
    h[0x18:0x1C] = now.to_bytes(4, "little")                   # total samples
    h[0x34:0x38] = (0x100 - 0x34).to_bytes(4, "little")       # data offset
    h[0x5C:0x60] = (14318180).to_bytes(4, "little")           # YMF262 clock
    return bytes(h + body)


def main():
    check = "--check" in sys.argv
    out = HERE
    if "-o" in sys.argv:
        out = sys.argv[sys.argv.index("-o") + 1]
    t = build()
    words = rom(t)
    files = {
        "opl3-test.vgm": vgm(t),
        "opl3-test.INIT.vh": vh(words, t.names).encode(),
        "opl3-test.sections": "".join(f"{i} {n}\n" for i, n in enumerate(t.names)).encode(),
    }
    bad = 0
    for name, data in files.items():
        p = os.path.join(out, name)
        if check:
            old = open(p, "rb").read() if os.path.exists(p) else b""
            if old != data:
                print(f"make_vgm.py: {p} is out of date")
                bad = 1
        else:
            with open(p, "wb") as f:
                f.write(data)
    if not check:
        print(f"make_vgm.py: {len(words)} ROM words, {t.t} samples "
              f"({t.t / RATE:.2f} s), {len(t.names)} sections")
    return bad


if __name__ == "__main__":
    sys.exit(main())
