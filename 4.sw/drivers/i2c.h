// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// I2C master (csr.i2c, i2c_master.sv). On the Tang Nano 20K it is wired to
// the HDMI connector's DDC lines, where a monitor answers at 0x50 (EDID).
// The bus clock is set in hardware: csr.i2c.info.khz.
//==========================================================================

#ifndef I2C_H
#define I2C_H

#include <stdint.h>

// write n bytes to the device at addr (7 bits). stop: end with a stop;
// 0: keep the bus for a read that follows (a repeated start).
// 0: every byte acknowledged, -1: a NACK
int i2c_write(uint8_t addr, const uint8_t *buf, int n, int stop);

// read n bytes from the device at addr, then a stop. 0: ok, -1: no ACK
int i2c_read(uint8_t addr, uint8_t *buf, int n);

#endif  // I2C_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
