#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 7, the bonus: how fast can the FPGA talk to the PC through the
# board's BL616? The chip streams packets (lab_7_pkg: seq, 55 AA FF, sum);
# this script starts the stream, reads it, checks every byte, and prints
# bytes/s. It sweeps the stream's pacing: bursts of B packets, gaps of G.
#
#   python uart-speed.py --port COM4 --baud 2000000       # the sweep
#   python uart-speed.py --port COM4 --baud 2000000 --burst 8 --gap 12
#   python uart-speed.py --check-hex 2.sim/output/stream.hex   # the bench's bytes
#
# --baud must be the bitstream's UART_BAUD. Needs pyserial (pip install
# pyserial). On Windows, the board's UART is the second of its two COM
# ports. Linux: /dev/ttyUSB1.
#
# Mind the BL616: while the FPGA sends, keep reading. A bridge that nobody
# reads can hang (UART and JTAG) until the board is unplugged. So this
# script always sends Ctrl-C and reads until the line is quiet.

import argparse
import sys
import time

CMD_STREAM = 0x02  # Ctrl-B, then burst and gap
CMD_STOP = 0x03    # Ctrl-C
PKT = 8            # bytes a packet

# the sweep: (burst, gap) in packets; the line runs B / (B + G) of the time
SWEEP = [(8, 0), (8, 2), (8, 4), (8, 8), (8, 12), (8, 16), (8, 24), (8, 40),
         (1, 1), (32, 32), (128, 128), (0, 0)]


def packet(seq):
    b = [(seq >> (8 * k)) & 0xFF for k in range(4)] + [0x55, 0xAA, 0xFF]
    return bytes(b + [(-sum(b)) & 0xFF])


def check(data):
    """Read a stream back. Returns (packets good, packets lost, junk bytes).
    A packet whose bytes do not add up is junk: the reader slides one byte
    and looks for the next good packet. A jump in seq counts the lost ones."""
    good = lost = junk = 0
    want = 0
    i = 0
    while i + PKT <= len(data):
        p = data[i:i + PKT]
        if sum(p) & 0xFF == 0 and p[4:7] == b"\x55\xAA\xFF":
            seq = int.from_bytes(p[:4], "little")
            if seq < want:  # a packet from the past cannot be: junk
                junk += PKT
            else:
                lost += seq - want
                good += 1
                want = seq + 1
            i += PKT
        else:
            junk += 1
            i += 1
    junk += len(data) - i
    return good, lost, junk


def stream(ser, burst, gap, seconds):
    """One run: start, read for the given seconds, stop, read to quiet."""
    ser.reset_input_buffer()
    ser.write(bytes([CMD_STREAM, burst, gap]))
    data = bytearray()
    t0 = t1 = None
    end = time.perf_counter() + seconds
    while time.perf_counter() < end:
        c = ser.read(65536)
        if c:
            now = time.perf_counter()
            t0 = t0 or now
            t1 = now
            data += c
    ser.write(bytes([CMD_STOP]))
    return drain(ser, data, t0, t1)


def drain(ser, data=None, t0=None, t1=None):
    """Read until the line is quiet for 0.3 s. Returns (bytes, seconds)."""
    data = data if data is not None else bytearray()
    quiet = time.perf_counter() + 0.3
    while time.perf_counter() < quiet:  # the rest, then nothing for 0.3 s
        c = ser.read(65536)
        if c:
            data += c
            t1 = time.perf_counter()
            quiet = t1 + 0.3
    return bytes(data), (t1 - t0) if t0 and t1 and t1 > t0 else 0.0


def main():
    ap = argparse.ArgumentParser(description="Lab 7: FPGA-to-PC speed through the BL616")
    ap.add_argument("--port", help="the board's UART: COM4, /dev/ttyUSB1")
    ap.add_argument("--baud", type=int, default=115200, help="the bitstream's UART_BAUD")
    ap.add_argument("--burst", type=int, help="packets a burst, 0..255 (0: 256); no sweep")
    ap.add_argument("--gap", type=int, default=0, help="idle packets after a burst, 0..255")
    ap.add_argument("--seconds", type=float, default=3.0, help="each run")
    ap.add_argument("--check-hex", help="check a stream from the bench instead (one byte a line)")
    a = ap.parse_args()

    if a.check_hex:
        with open(a.check_hex) as f:
            data = bytes(int(x, 16) for x in f.read().split())
        good, lost, junk = check(data)
        ok = good > 0 and lost == 0 and junk == 0 and data == b"".join(map(packet, range(good)))
        print(f"{a.check_hex}: {good} packets, {lost} lost, {junk} junk bytes: "
              f"{'PASS' if ok else 'FAIL'}")
        return 0 if ok else 1

    if not a.port:
        ap.error("--port, or --check-hex")
    import serial  # pyserial; only the board needs it
    ser = serial.Serial(a.port, a.baud, timeout=0.02)
    if hasattr(ser, "set_buffer_size"):  # Windows: a big driver buffer
        ser.set_buffer_size(rx_size=1 << 20)
    line = a.baud / 10  # bytes/s of the line, 8N1
    runs = [(a.burst, a.gap)] if a.burst is not None else SWEEP
    print(f"{a.port} at {a.baud} baud: the line carries {line / 1000:.1f} kB/s at most")
    print(" burst  gap   offered   got kB/s   packets   lost  junk  ")
    best = None
    try:
        ser.write(bytes([CMD_STOP]))  # a stream left running from before: stop it
        drain(ser)
        for burst, gap in runs:
            b = burst or 256
            offer = line * b / (b + gap)
            data, secs = stream(ser, burst, gap, a.seconds)
            good, lost, junk = check(data)
            rate = len(data) / secs / 1000 if secs else 0.0
            ok = good > 0 and lost == 0 and junk == 0
            print(f" {b:5} {gap:4} {offer / 1000:8.1f} {rate:10.1f} {good:9} {lost:6} {junk:5}"
                  f"  {'ok' if ok else 'LOSS'}")
            if ok and (best is None or rate > best[0]):
                best = (rate, b, gap)
    finally:
        ser.write(bytes([CMD_STOP]))
        drain(ser)
        ser.close()
    if best:
        print(f"max error-free: {best[0]:.1f} kB/s (burst {best[1]}, gap {best[2]})")
    else:
        print("no run came back error-free")
    return 0


if __name__ == "__main__":
    sys.exit(main())
