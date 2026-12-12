# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The console echo of the hello firmware (4.sw/main.c): blocks of
# text out, the same back, many times.
#
# usage: python3 loopback.UART.py [--port /dev/ttyUSB1] [--blocks 100] [--length 60]
#   --length at most 64: the UART Rx FIFO (more may overflow it)

import argparse
import sys

import serial

ap = argparse.ArgumentParser(description='eduSOC console echo test')
ap.add_argument('--port', default='/dev/ttyUSB1')
ap.add_argument('--blocks', type=int, default=100)
ap.add_argument('--length', type=int, default=60)
a = ap.parse_args()
if not 1 <= a.length <= 64:
    ap.error('--length: 1 to 64 (the UART Rx FIFO)')

block = bytes((ord('A') + i % 26) for i in range(a.length))
with serial.Serial(a.port, 115200, timeout=1) as ser:
    ser.reset_input_buffer()
    for i in range(a.blocks):
        ser.write(block)
        got = ser.read(len(block))
        if got != block:
            sys.exit(f'block {i + 1}: sent {block!r}, got {got!r}')
print(f'{a.blocks} blocks of {a.length} bytes echoed')

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
