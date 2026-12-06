# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Write one word of IMEM, the program memory, of a running eduSOC over the
# UART. The CPU is held in reset meanwhile and restarts at address 0 when
# the session ends. A whole program: 5.build/imem.UART.py.
#
# usage: python3 imwr.UART.py [--port /dev/ttyUSB1] ADDR DATA     (ADDR: a byte address)

import argparse

from edusoc_uart import EduSocUart

ap = argparse.ArgumentParser(description='Write one eduSOC IMEM word over the UART')
ap.add_argument('--port', default='/dev/ttyUSB1')
ap.add_argument('addr', type=lambda s: int(s, 0))
ap.add_argument('data', type=lambda s: int(s, 0))
a = ap.parse_args()

u = EduSocUart(a.port)
try:
    u.imem_write(a.addr & ~3, a.data)
    print(f'IMEM {a.addr & ~3:04x} <= {a.data:08x}; the CPU restarts')
finally:
    u.close()

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
