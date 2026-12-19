#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19, part 8: the firmware's MIDI and VGM players (4.sw/examples/
# sb_player.c) on the PC. From a .MID or .VGM file, the OPL3 writes the
# firmware makes, in order, each with its time: the bench checks the CPU's
# writes against this list. Python 3, stdlib only; the MIDI file's chunks
# and variable-length numbers as 4.sw/music/mid2c.py reads them.
#
#   usage: sb_player_ref.py --bank GENMIDI.OP2 --rate <Hz> -o <out> <file>
#
# <out>: one write a line, "<us> <register> <data>": the time from the
# song's start in microseconds (the event's: the write comes a little
# later), the register 0..1ff and the byte in hex.
#
# The same as the firmware, step by step: 6 four-op voices (pairs of
# channels 0-5, 9-14) for the patches with two voices, 6 two-op ones
# (channels 6-8, 15-17), the first free or the oldest; the levels, the pan,
# the F-numbers from the OPL3's rate (--rate, csr.i2s.rate).

import argparse
import struct
import sys

OP_OFF = [0, 1, 2, 8, 9, 10, 16, 17, 18]
NOTE_MHZ = [8176, 8662, 9177, 9723, 10301, 10913, 11562, 12250, 12978, 13750, 14568, 15434]
VOICE_CHAN = [0, 1, 2, 9, 10, 11, 6, 7, 8, 15, 16, 17]


def ch_reg(c):
    return (0x100 if c >= 9 else 0) + c % 9


def op_reg(c, car):
    return (0x100 if c >= 9 else 0) + OP_OFF[c % 9] + (3 if car else 0)


class Player:
    def __init__(self, bank, rate):
        if bank[:8] != b"#OPL_II#" or len(bank) != 11908:
            sys.exit("sb_player_ref: not a GENMIDI.OP2 bank")
        self.bank, self.rate = bank, rate
        self.out = []  # (us, reg, data)
        self.now = 0

    def opl(self, reg, v):
        self.out.append((self.now, reg, v & 0xFF))

    # A0 and B0 (no key) of a note
    def note_freq(self, n):
        n = max(0, min(127, n))
        f = NOTE_MHZ[n % 12] << (n // 12)
        fnum, b = 1023, 0
        while b < 8:
            x = (f << (20 - b)) // (self.rate * 1000)
            if x < 1024:
                fnum = x
                break
            b += 1
        if b == 8:
            b = 7
        return (b << 10) | fnum

    def init(self):
        for r, v in ((0x105, 1), (0x104, 0x3F), (0x001, 0x20), (0x008, 0), (0x0BD, 0)):
            self.opl(r, v)
        for c in range(18):
            self.opl(0xB0 + ch_reg(c), 0)
            self.opl(0x40 + op_reg(c, 0), 0x3F)
            self.opl(0x40 + op_reg(c, 1), 0x3F)
        self.voice = [dict(busy=0, ch=0, key=0, chan=c, b0=0, age=0) for c in VOICE_CHAN]
        self.midi = [dict(program=0, volume=100, pan=64) for _ in range(16)]
        self.notes = 0

    def voice_off(self, v):
        self.opl(0xB0 + ch_reg(v["chan"]), v["b0"] >> 8)
        v["busy"] = 0

    def voice_get(self, four):
        lo = 0 if four else 6
        old = self.voice[lo]
        for v in self.voice[lo:lo + 6]:
            if not v["busy"]:
                return v
            if v["age"] < old["age"]:
                old = v
        return old

    @staticmethod
    def level(ksl_tl, loud):
        a = ((127 - loud) * (127 - loud)) >> 8
        tl = (ksl_tl & 0x3F) + a
        return (ksl_tl & 0xC0) | min(tl, 63)

    def op_set(self, r, at, scaled, loud):
        b = self.bank
        for k, base in enumerate((0x20, 0x60, 0x80, 0xE0)):
            self.opl(base + r, b[at + k])
        kl = (b[at + 4] & 0xC0) | (b[at + 5] & 0x3F)
        self.opl(0x40 + r, self.level(kl, loud) if scaled else kl)

    def note_on(self, ch, key, vel):
        b = self.bank
        if ch == 9:
            if key < 35 or key > 81:
                return
            ins = 128 + key - 35
        else:
            ins = self.midi[ch]["program"]
        at = 8 + 36 * ins
        flags = b[at] | b[at + 1] << 8
        four = (flags & 4) != 0
        off = struct.unpack_from("<h", b, at + 18)[0]
        n = (b[at + 3] if flags & 1 else key) + off
        loud = vel * self.midi[ch]["volume"] // 127
        p = self.midi[ch]["pan"]
        pan = 0x10 if p < 48 else (0x20 if p > 80 else 0x30)
        v = self.voice_get(four)
        if v["busy"]:
            self.voice_off(v)
        c = v["chan"]
        v1, v2 = at + 4, at + 20
        fb1, fb2 = b[v1 + 6], b[v2 + 6]
        if four:
            am = bool(fb1 & 1) and bool(fb2 & 1)
            self.op_set(op_reg(c, 0), v1, am, loud)
            self.op_set(op_reg(c, 1), v1 + 7, True, loud)
            self.op_set(op_reg(c + 3, 0), v2, am, loud)
            self.op_set(op_reg(c + 3, 1), v2 + 7, True, loud)
            self.opl(0xC0 + ch_reg(c), (fb1 & 0x0E) | (1 if am else 0) | pan)
            self.opl(0xC0 + ch_reg(c + 3), (fb2 & 0x0E) | 1 | pan)
        else:
            self.op_set(op_reg(c, 0), v1, bool(fb1 & 1), loud)
            self.op_set(op_reg(c, 1), v1 + 7, True, loud)
            self.opl(0xC0 + ch_reg(c), (fb1 & 0x0F) | pan)
        f = self.note_freq(n)
        v["b0"] = ((f >> 8) & 0x1F) << 8 | (f & 0xFF)
        self.opl(0xA0 + ch_reg(c), f & 0xFF)
        self.opl(0xB0 + ch_reg(c), 0x20 | ((f >> 8) & 0x1F))
        self.notes += 1
        v.update(busy=1, ch=ch, key=key, age=self.notes)

    def note_off(self, ch, key):
        for v in self.voice:
            if v["busy"] and v["ch"] == ch and v["key"] == key:
                self.voice_off(v)

    def all_off(self, ch):
        for v in self.voice:
            if v["busy"] and v["ch"] == ch:
                self.voice_off(v)

    #------------------------------------------------------------------
    def midi_file(self, d):
        if d[:4] != b"MThd":
            sys.exit("sb_player_ref: not a Standard MIDI File")
        hlen = int.from_bytes(d[4:8], "big")
        fmt, ntrk, div = (int.from_bytes(d[8 + 2 * k:10 + 2 * k], "big") for k in range(3))
        if fmt > 1 or div & 0x8000 or div == 0:
            sys.exit("sb_player_ref: type 0 or 1, ticks per quarter note only")
        trk, p = [], 8 + hlen
        while len(trk) < ntrk and len(trk) < 16 and p + 8 <= len(d):
            n = int.from_bytes(d[p + 4:p + 8], "big")
            if d[p:p + 4] == b"MTrk":
                trk.append(dict(pos=p + 8, end=p + 8 + n, tick=0, status=0, done=False))
                self.next_tick(d, trk[-1])
            p += 8 + n
        self.init()
        tempo, base_tick, base_us = 500000, 0, 0
        while True:
            live = [t for t in trk if not t["done"]]
            if not live:
                break
            t = min(live, key=lambda t: t["tick"])  # the first of equal ones
            at = base_us + (t["tick"] - base_tick) * tempo // div
            self.now = at
            b = d[t["pos"]]
            if b & 0x80:
                t["pos"] += 1
            else:
                b = t["status"]
            if b == 0xFF:
                typ = d[t["pos"]]
                t["pos"] += 1
                n = self.varlen(d, t)
                if typ == 0x51 and n == 3:
                    base_us, base_tick = at, t["tick"]
                    tempo = int.from_bytes(d[t["pos"]:t["pos"] + 3], "big")
                t["pos"] += n
                if typ == 0x2F:
                    t["done"] = True
                    continue
            elif b in (0xF0, 0xF7):
                t["pos"] += self.varlen(d, t)
            else:
                ch, hi = b & 0x0F, b & 0xF0
                d1, d2 = d[t["pos"]], 0
                t["pos"] += 1
                t["status"] = b
                if hi not in (0xC0, 0xD0):
                    d2 = d[t["pos"]]
                    t["pos"] += 1
                if hi == 0x90 and d2:
                    self.note_on(ch, d1, d2)
                elif hi in (0x80, 0x90):
                    self.note_off(ch, d1)
                elif hi == 0xC0:
                    self.midi[ch]["program"] = d1
                elif hi == 0xB0:
                    if d1 == 7:
                        self.midi[ch]["volume"] = d2
                    elif d1 == 10:
                        self.midi[ch]["pan"] = d2
                    elif d1 == 121:
                        self.midi[ch].update(volume=100, pan=64)
                    elif d1 == 123:
                        self.all_off(ch)
            self.next_tick(d, t)
        for v in self.voice:
            if v["busy"]:
                self.voice_off(v)

    @staticmethod
    def varlen(d, t):
        v = 0
        while True:
            b = d[t["pos"]]
            t["pos"] += 1
            v = (v << 7) | (b & 0x7F)
            if not (b & 0x80) or t["pos"] >= t["end"]:
                return v

    def next_tick(self, d, t):
        if t["pos"] >= t["end"]:
            t["done"] = True
        else:
            t["tick"] += self.varlen(d, t)

    #------------------------------------------------------------------
    def vgm_file(self, d):
        u32 = lambda a: int.from_bytes(d[a:a + 4], "little")
        if d[:4] != b"Vgm ":
            sys.exit("sb_player_ref: not a VGM file")
        ver, loop, data = u32(8), u32(0x1C), 0x40
        if ver >= 0x150 and u32(0x34):
            data = 0x34 + u32(0x34)
        p, samples, loops = data, 0, 1 if loop else 0
        while p < len(d):
            c = d[p]
            p += 1
            if c in (0x5A, 0x5E, 0x5F):
                self.now = samples * 1000000 // 44100
                self.opl((0x100 if c == 0x5F else 0) | d[p], d[p + 1])
                p += 2
            elif c == 0x61:
                samples += d[p] | d[p + 1] << 8
                p += 2
            elif c == 0x62:
                samples += 735
            elif c == 0x63:
                samples += 882
            elif c & 0xF0 == 0x70:
                samples += (c & 0x0F) + 1
            elif c == 0x66:
                if not loops:
                    break
                loops -= 1
                p = 0x1C + loop
            elif c == 0x67:
                p += 6 + u32(p + 2)
            elif 0x30 <= c <= 0x3F:
                p += 1
            elif 0x40 <= c <= 0x5F or 0xA0 <= c <= 0xBF:
                p += 2
            elif 0xC0 <= c <= 0xDF:
                p += 3
            elif c >= 0xE0:
                p += 4
            else:
                break


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bank", required=True)
    ap.add_argument("--rate", type=int, required=True)
    ap.add_argument("-o", required=True)
    ap.add_argument("file")
    a = ap.parse_args()
    pl = Player(open(a.bank, "rb").read(), a.rate)
    d = open(a.file, "rb").read()
    if a.file.upper().endswith(".VGM"):
        pl.vgm_file(d)
    else:
        pl.midi_file(d)
    with open(a.o, "w") as f:
        for t, r, v in pl.out:
            f.write(f"{t} {r:03x} {v:02x}\n")
    print(f"sb_player_ref: {a.file}: {len(pl.out)} OPL3 writes, the last at {pl.now} us")


if __name__ == "__main__":
    main()
