# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Write a bus word of a running eduSOC over the UART: DMEM, CSR, SDRAM.
#
# usage: python3 busw.UART.py [--port /dev/ttyUSB1] [--we 0xF] ADDR DATA
#   e.g. busw.UART.py 0x2000000c 0x12345678   csr.sys.scratch (busr.UART.py reads it back)

import argparse

from edusoc_uart import EduSocUart

ap = argparse.ArgumentParser(description='Write an eduSOC bus word over the UART')
ap.add_argument('--port', default='/dev/ttyUSB1')
ap.add_argument('--we', type=lambda s: int(s, 0), default=0xF, help='byte enables')
ap.add_argument('addr', type=lambda s: int(s, 0))
ap.add_argument('data', type=lambda s: int(s, 0))
a = ap.parse_args()

u = EduSocUart(a.port)
try:
    u.write(a.addr & ~3, a.data, a.we)
    print(f'{a.addr & ~3:08x} <= {a.data:08x} (we {a.we:x})')
finally:
    u.close()

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
