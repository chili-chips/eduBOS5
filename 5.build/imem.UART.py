# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Load a firmware image into a running eduSOC over the UART, no new
# bitstream: the UART holds the CPU in reset, writes IMEM word by word, and
# lets the CPU go; it starts at address 0 (2.rtl/1.lib/uart.sv, IMPR).
#
#   SOP, IMPR, length in words (low, high byte), then each word, low byte
#   first; the FPGA answers each word with ACK, and at the end with the sum
#   of every byte after IMPR (8 bits). EOP ends the session.
#
# usage: python3 imem.UART.py [--port /dev/ttyUSB1] [--imem-bytes 16384] [sw_build/main.bin]
# Needs pyserial. The Tang Nano 20K's BL616 shows two serial ports: use the
# UART one (on Linux, usually the second: /dev/ttyUSB1).

import argparse
import sys
import time

import serial

C_SOP, C_EOP, C_IMPR, C_ACK, C_TOUT = 0x12, 0x14, 0x05, 0x06, 0x07

ap = argparse.ArgumentParser(description='Load a program into eduSOC IMEM over the UART')
ap.add_argument('--port', default='/dev/ttyUSB1', help='serial port (Windows: COMn)')
ap.add_argument('--imem-bytes', type=int, default=16384, help='IMEM size (soc_pkg.sv IMEM_BYTES)')
ap.add_argument('bin', nargs='?', default='sw_build/main.bin', help='the image (objcopy -O binary)')
a = ap.parse_args()

data = open(a.bin, 'rb').read()
data += bytes(-len(data) % 4)
words = len(data) // 4
if not 0 < words <= a.imem_bytes // 4:
    sys.exit(f'{a.bin}: {words} words; IMEM holds {a.imem_bytes // 4}')

port = serial.Serial(a.port, 115200, timeout=3)  # above the FPGA's 2.1 s timeout
port.write(bytes([C_SOP]))
time.sleep(0.05)          # the console output queued before SOP goes out first: drop it
port.reset_input_buffer()
port.write(bytes([C_IMPR, words & 0xff, words >> 8]))
csum = (words & 0xff) + (words >> 8)
for i in range(words):
    w = data[4 * i:4 * i + 4]
    port.write(w)
    csum += sum(w)
    ack = port.read(1)
    if ack != bytes([C_ACK]):
        port.close()
        sys.exit(f'word {i}: got {ack!r}, not ACK' + (' (timeout)' if ack == bytes([C_TOUT]) else ''))
    if i % 256 == 255:
        print(f'{i + 1} of {words} words', end='\r')
rcs = port.read(1)
port.write(bytes([C_EOP]))
port.close()
if rcs != bytes([csum & 0xff]):
    sys.exit(f'checksum: FPGA {rcs!r}, expected {csum & 0xff:#04x}')
print(f'{words} words loaded, checksum {csum & 0xff:#04x}: the CPU runs the new program')

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
