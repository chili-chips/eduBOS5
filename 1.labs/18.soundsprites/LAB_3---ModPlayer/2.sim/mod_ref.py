#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 18, part 3: mod_player.c's twin, the MOD player in Python. From a
# .MOD file it lists every order the firmware gives the wave table. Python
# 3, stdlib only.
#
#   usage: mod_ref.py [--rate Hz] -o OUT SONG.MOD
#
# OUT.orders  an order a line:
#             sample what voice step level first last loop_start loop_end
#             sample: from the song's first tick; what: 0 play, 1 stop, 2
#             change; addresses in samples of the SDRAM
# OUT.pcm     the recordings in 16 bits, a sample a line, from PCM on

import argparse

PCM = 0x400000 // 2     # the recordings in the SDRAM, in samples
PAULA = 3546895         # Hz
SINE = [0, 24, 49, 74, 97, 120, 141, 161, 180, 197, 212, 224, 235, 244, 250, 253,
        255, 253, 250, 244, 235, 224, 212, 197, 180, 161, 141, 120, 97, 74, 49, 24]


def limit(v, lo, hi):
    return max(lo, min(hi, v))


def shorter(period, up):
    """The period `up` semitones higher (a part of one for a finetune)."""
    if up == 0:
        return period
    bits = 16 if up > 0 else 15
    k = min(65535, round(2 ** bits * 2 ** (-up / 12)))
    return (period * k + (1 << (bits - 1))) >> bits


class Song:
    def __init__(self, data):
        if data[1080:1084] not in (b"M.K.", b"M!K!", b"FLT4", b"4CHN"):
            raise SystemExit("not a 4-channel MOD")
        self.order = list(data[952:952 + data[950]])
        npat = max(data[952:1080]) + 1
        self.pat = data[1084:1084 + 1024 * npat]
        self.samples = [dict(fine=0, vol=0, at=(PCM - 4, PCM, 0, 0))]
        self.pcm, at = [], 1084 + 1024 * npat
        for i in range(31):
            h = data[20 + 30 * i:50 + 30 * i]
            words = [int.from_bytes(h[k:k + 2], "big") * 2 for k in (22, 26, 28)]
            size, loop, llen = words
            body = data[at:at + size]
            at += size
            first = PCM + len(self.pcm)
            self.pcm += [((b ^ 0x80) - 0x80) * 256 for b in body]
            ls = le = 0
            if llen > 2 and loop + 2 <= len(body):
                ls, le = first + loop, first + min(loop + llen, len(body))
            fine = h[24] & 15
            self.samples.append(dict(fine=fine - 16 if fine > 7 else fine, vol=min(64, h[25]),
                                     at=(first, first + len(body), ls, le)))

    def cells(self, pos, row):
        a = 1024 * self.order[pos] + 16 * row
        for c in range(4):
            b = self.pat[a + 4 * c:a + 4 * c + 4]
            yield (b[0] & 0x10) | b[2] >> 4, (b[0] & 15) << 8 | b[1], b[2] & 15, b[3]


class Channel:
    def __init__(self):
        self.sample = self.vol = self.period = self.target = 0
        self.porta = self.speed = self.depth = self.place = self.offset = 0
        self.fx = self.arg = 0
        self.new = False
        self.sent = None


def play(song, rate):
    """The orders, each with its time in samples."""
    out = []
    whole, part = 0, 0  # the time: samples, and 1 / (2 bpm) of one
    speed, bpm, pos, row = 6, 125, 0, 0
    chans = [Channel() for _ in range(4)]
    while pos < len(song.order):
        jump = None
        tick = 0
        while tick < speed:
            for c, (sample, period, fx, arg) in zip(chans, song.cells(pos, row)):
                hi, lo = arg >> 4, arg & 15
                slide = hi if hi else -lo
                if tick == 0:
                    c.fx, c.arg = fx, arg
                    if sample:
                        c.sample, c.vol = sample, song.samples[sample]["vol"]
                    if fx == 9 and arg:
                        c.offset = 256 * arg
                    if period:
                        p = limit(shorter(period, song.samples[c.sample]["fine"] / 8), 113, 856)
                        if fx in (3, 5):
                            c.target = p
                        else:
                            c.period, c.place, c.new = p, 0, True
                    if fx == 3 and arg:
                        c.porta = arg
                    elif fx == 4:
                        c.speed, c.depth = hi or c.speed, lo or c.depth
                    elif fx == 0xB:
                        jump = (arg, 0)
                    elif fx == 0xC:
                        c.vol = min(64, arg)
                    elif fx == 0xD:
                        jump = (jump[0] if jump else pos + 1, 10 * hi + lo)
                    elif fx == 0xE and hi in (1, 2):
                        c.period = limit(c.period + (lo if hi == 2 else -lo), 113, 856)
                    elif fx == 0xE and hi in (0xA, 0xB):
                        c.vol = limit(c.vol + (lo if hi == 0xA else -lo), 0, 64)
                    elif fx == 0xF and arg >= 32:
                        bpm = arg
                    elif fx == 0xF and arg:
                        speed = arg
                else:
                    if fx in (1, 2):
                        c.period = limit(c.period + (arg if fx == 2 else -arg), 113, 856)
                    elif fx in (3, 5) and c.target:
                        c.period += limit(c.target - c.period, -c.porta, c.porta)
                    elif fx in (4, 6):
                        c.place = (c.place + c.speed) % 64
                    elif fx == 0xE and hi == 0xC and tick == lo:
                        c.vol = 0
                    if fx in (5, 6, 0xA):
                        c.vol = limit(c.vol + slide, 0, 64)
            for v, c in enumerate(chans):
                if c.period == 0:
                    continue
                p = c.period
                if c.fx == 0 and c.arg:
                    p = shorter(p, (0, c.arg >> 4, c.arg & 15)[tick % 3])
                if c.fx in (4, 6):
                    d = SINE[c.place % 32] * c.depth >> 7
                    p += -d if c.place >= 32 else d
                step = (PAULA * 1024 // rate + p // 2) // p
                if c.new:
                    first, last, ls, le = song.samples[c.sample]["at"]
                    if c.fx == 9:
                        first += c.offset
                    if first + 2 > last:
                        first, last, ls, le = song.samples[0]["at"]
                    out.append((whole, 0, v, step, c.vol, first, last, ls, le))
                elif (step, c.vol) != c.sent:
                    out.append((whole, 2, v, step, c.vol, 0, 0, 0, 0))
                c.new, c.sent = False, (step, c.vol)
            part += 5 * rate
            whole, part = whole + part // (2 * bpm), part % (2 * bpm)
            tick += 1
        if jump:
            if jump[0] <= pos:
                break
            pos, row = jump[0], jump[1] if jump[1] < 64 else 0
        else:
            row += 1
            if row == 64:
                pos, row = pos + 1, 0
    out += [(whole, 1, v, 0, 0, 0, 0, 0, 0) for v in range(4)]
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rate", type=int, default=24107)
    ap.add_argument("-o", required=True)
    ap.add_argument("song")
    a = ap.parse_args()
    with open(a.song, "rb") as f:
        song = Song(f.read())
    orders = play(song, a.rate)
    with open(a.o + ".orders", "w") as f:
        f.writelines(" ".join(map(str, o)) + "\n" for o in orders)
    with open(a.o + ".pcm", "w") as f:
        f.writelines(f"{v}\n" for v in song.pcm)
    print(f"mod_ref: {a.song}: {len(orders)} orders, the last at sample {orders[-1][0]}; "
          f"{len(song.pcm)} samples of recordings")


if __name__ == "__main__":
    main()
