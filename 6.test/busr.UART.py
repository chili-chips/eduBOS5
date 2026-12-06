# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Read bus words of a running eduSOC over the UART: DMEM, CSR, SDRAM.
#
# usage: python3 busr.UART.py [--port /dev/ttyUSB1] ADDR [COUNT]
#   e.g. busr.UART.py 0x20000000 4     the CSR sys registers: id, version, ...

import argparse

from edusoc_uart import EduSocUart

ap = argparse.ArgumentParser(description='Read eduSOC bus words over the UART')
ap.add_argument('--port', default='/dev/ttyUSB1')
ap.add_argument('addr', type=lambda s: int(s, 0))
ap.add_argument('count', type=int, nargs='?', default=1)
a = ap.parse_args()

u = EduSocUart(a.port)
try:
    for i in range(a.count):
        addr = (a.addr & ~3) + 4 * i
        print(f'{addr:08x}: {u.read(addr):08x}')
finally:
    u.close()

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
