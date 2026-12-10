# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduSOC's UART bus master, from a PC (2.rtl/1.lib/uart.sv). In a session,
# SOP ... EOP, the bytes are commands, not console input:
#   BUSR addr(4)              -> data(4), checksum
#   BUSW addr(4) data(4) we   -> checksum        we: byte enables, 0x0F a word
#   IMWR addr(2) data(4)      -> checksum        one IMEM word; the CPU is held
#                                                in reset until EOP, then restarts
# Little endian; the checksum is the 8-bit sum of the bytes after the
# command. TOUT (0x07) alone: no byte for 2.1 s, the session is over.
# Needs pyserial. The Tang Nano 20K's BL616 shows two serial ports: the
# UART is usually the second (/dev/ttyUSB1 on Linux).

import time

import serial

C_SOP, C_EOP, C_TOUT = 0x12, 0x14, 0x07
C_BUSW, C_BUSR, C_IMWR = 0x0E, 0x0F, 0x1A


class EduSocUart:
    def __init__(self, port='/dev/ttyUSB1'):
        self.ser = serial.Serial(port, 115200, timeout=3)  # above the 2.1 s bus timeout
        self.ser.write(bytes([C_SOP]))
        # the console output queued before SOP (the Tx FIFO, 16 bytes) goes out
        # first: wait for it, then drop it
        time.sleep(0.05)
        self.ser.reset_input_buffer()

    def close(self):
        self.ser.write(bytes([C_EOP]))
        self.ser.close()

    def _answer(self, n, sent):
        a = self.ser.read(n)
        if len(a) == 1 and a[0] == C_TOUT:
            raise IOError('TOUT: the session timed out')
        if len(a) < n:
            raise IOError(f'{len(a)} of {n} answer bytes')
        if a[-1] != (sum(sent) + sum(a[:-1])) & 0xFF:
            raise IOError(f'checksum {a[-1]:#04x} is wrong')
        return a[:-1]

    def read(self, addr):
        b = addr.to_bytes(4, 'little')
        self.ser.write(bytes([C_BUSR]) + b)
        return int.from_bytes(self._answer(5, b), 'little')

    def write(self, addr, data, we=0x0F):
        b = addr.to_bytes(4, 'little') + data.to_bytes(4, 'little') + bytes([we])
        self.ser.write(bytes([C_BUSW]) + b)
        self._answer(1, b)

    def imem_write(self, addr, data):
        b = (addr & 0xFFFF).to_bytes(2, 'little') + data.to_bytes(4, 'little')
        self.ser.write(bytes([C_IMWR]) + b)
        self._answer(1, b)

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
