#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 19, part 8: the bench's microSD card. Python 3, stdlib only.
#
#   usage: make_sd.py <out dir>
#
# Into <out dir>:
#   TEST.MID   a Standard MIDI File, type 1, three tracks: the tempo (and a
#              change), chords on a two-voice patch (4-op), a bass line on
#              a one-voice patch (2-op), drums; more notes than voices of
#              each kind (the oldest is taken); running status, note-on
#              with velocity 0, volume, pan
#   TEST.VGM   a VGM 1.71 file for the YMF262: 5E, 5F, 5A writes, the waits
#              61, 62, 63, 7n, a loop and 66; a GD3 tag after the data
#   FX.RAW     8-bit unsigned PCM, 22050 Hz: a falling chirp
#   files.lst  the list for sd_card_model's FILES: these and GENMIDI.OP2,
#              each with its hex file (*.hex, a byte a line)

import math
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BANK = os.path.join(HERE, "..", "4.sdcard", "GENMIDI.OP2")


def vlq(n):
    b = [n & 0x7F]
    n >>= 7
    while n:
        b.insert(0, 0x80 | (n & 0x7F))
        n >>= 7
    return bytes(b)


def track(events):
    """events: (tick, bytes) in any order of ticks; a delta each, and the
    status byte left out where the event before has the same (running
    status)."""
    out, t, status = b"", 0, 0
    for tick, data in sorted(events, key=lambda e: e[0]):
        if data[0] == status and status < 0xF0:
            data = data[1:]
        else:
            status = data[0]
        out += vlq(tick - t) + data
        t = tick
    out += vlq(0) + b"\xff\x2f\x00"
    return b"MTrk" + len(out).to_bytes(4, "big") + out


def test_mid():
    q = 96  # ticks a quarter note
    t0 = [(0, b"\xff\x51\x03" + (125000).to_bytes(3, "big")),  # 480 bpm
          (4 * q, b"\xff\x51\x03" + (100000).to_bytes(3, "big"))]
    # chords: program 0 (two voices: 4-op), 7 notes at once on 6 voices
    t1 = [(0, b"\xc0\x00"), (0, b"\xb0\x07\x64"), (0, b"\xb0\x0a\x28")]
    for k, key in enumerate((60, 64, 67, 72)):
        t1.append((0, bytes([0x90, key, 0x60 + 4 * k])))
        t1.append((2 * q, bytes([0x80, key, 0x40])))
    t1.append((q, b"\xc1\x30"))  # strings (two voices) on channel 2
    for k, key in enumerate((55, 59, 62)):
        t1.append((q, bytes([0x91, key, 0x50])))
        t1.append((3 * q, bytes([0x91, key, 0x00])))  # note-on, velocity 0
    t1.append((5 * q, b"\xb0\x7b\x00"))
    # the bass: a one-voice patch (2-op), with running status; drums on 10
    t2 = [(0, b"\xc2\x20"), (0, b"\xb2\x0a\x70")]
    for k in range(8):
        key = 36 + (k % 4) * 5
        t2.append((k * q // 2, bytes([0x92, key, 0x70])))
        t2.append((k * q // 2 + q // 3, bytes([0x92, key, 0x00])))
    for k, key in enumerate((36, 38, 42, 42, 36, 38, 46, 49)):
        t2.append((k * q // 2, bytes([0x99, key, 0x64])))
        t2.append((k * q // 2 + q // 4, bytes([0x89, key, 0x00])))
    # eight 2-op notes at once (channel 4, one-voice patch): two taken
    t2.append((5 * q, b"\xc4\x20"))
    for k in range(8):
        t2.append((5 * q + k, bytes([0x94, 40 + k, 0x50])))
        t2.append((6 * q, bytes([0x84, 40 + k, 0x00])))
    hdr = b"MThd" + (6).to_bytes(4, "big") + (1).to_bytes(2, "big") + (3).to_bytes(2, "big")
    hdr += q.to_bytes(2, "big")
    return hdr + track(t0) + track(t1) + track(t2)


def test_vgm():
    w = bytearray()

    def opl(port, reg, val):
        w.extend(bytes([0x5E if port == 0 else 0x5F, reg, val]))

    # a 2-op voice on channel 0 (bank 0) and channel 0 of bank 1
    opl(1, 0x05, 0x01)  # OPL3 mode
    for port in (0, 1):
        for reg, val in ((0x20, 0x01), (0x23, 0x01), (0x40, 0x10), (0x43, 0x00),
                         (0x60, 0xF2), (0x63, 0xF2), (0x80, 0x54), (0x83, 0x54),
                         (0xC0, 0x31), (0xA0, 0x98)):
            opl(port, reg, val)
    loop_at = len(w)
    opl(0, 0xB0, 0x31)  # key on
    w.extend(b"\x61" + (2205).to_bytes(2, "little"))  # 50 ms
    opl(1, 0xB0, 0x2D)
    w.extend(b"\x62")  # 1/60 s
    w.extend(bytes([0x5A, 0xA0, 0x81]))  # a YM3812 write: bank 0
    w.extend(b"\x63")  # 1/50 s
    opl(0, 0xB0, 0x11)  # key off
    w.extend(bytes([0x7F, 0x70, 0x75]))  # 16 + 1 + 6 samples
    opl(1, 0xB0, 0x0D)
    w.extend(b"\x61" + (1500).to_bytes(2, "little"))
    w.extend(b"\x66")
    gd3 = "".join(s + "\0" for s in ("Lab 19 part 8", "", "", "", "", "", "", "",
                                      "", "", "")).encode("utf-16-le")
    gd3 = b"Gd3 " + (0x100).to_bytes(4, "little") + len(gd3).to_bytes(4, "little") + gd3
    hdr = bytearray(0x100)
    hdr[0:4] = b"Vgm "
    data = 0x100
    eof = data + len(w) + len(gd3)
    hdr[0x04:0x08] = (eof - 4).to_bytes(4, "little")
    hdr[0x08:0x0C] = (0x171).to_bytes(4, "little")
    hdr[0x14:0x18] = (data + len(w) - 0x14).to_bytes(4, "little")  # GD3
    total = 2 * 2205 + 735 + 882 + 17 + 7 + 1500
    hdr[0x18:0x1C] = total.to_bytes(4, "little")  # samples, without the loop
    hdr[0x1C:0x20] = (data + loop_at - 0x1C).to_bytes(4, "little")
    hdr[0x20:0x24] = (total - 0).to_bytes(4, "little")
    hdr[0x34:0x38] = (data - 0x34).to_bytes(4, "little")
    hdr[0x5C:0x60] = (14318180).to_bytes(4, "little")  # YMF262
    return bytes(hdr) + bytes(w) + gd3


def fx_raw():
    n, rate = 2000, 22050
    out, ph = bytearray(), 0.0
    for i in range(n):
        f = 2000.0 - 1500.0 * i / n
        ph += 2 * math.pi * f / rate
        a = 100.0 * (1.0 - i / n)
        out.append(max(0, min(255, int(round(128 + a * math.sin(ph))))))
    return bytes(out)


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: make_sd.py <out dir>")
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    files = {"TEST.MID": test_mid(), "TEST.VGM": test_vgm(), "FX.RAW": fx_raw(),
             "GENMIDI.OP2": open(BANK, "rb").read()}
    with open(os.path.join(d, "files.lst"), "w") as lst:
        for name, data in files.items():
            with open(os.path.join(d, name), "wb") as f:
                f.write(data)
            hexf = os.path.join(d, name + ".hex")
            with open(hexf, "w") as f:
                f.write("".join(f"{b:02x}\n" for b in data))
            lst.write(f"{name} {hexf} {len(data)}\n")
            print(f"make_sd: {name}, {len(data)} bytes")


if __name__ == "__main__":
    main()
