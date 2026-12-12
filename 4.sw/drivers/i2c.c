// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// I2C master driver. The hardware takes a command (an address and what to
// do: read, write, write_multiple, stop), then the bytes one by one; it
// makes the start, the repeated start and the stop by itself.
//==========================================================================

#include "edusoc.h"
#include "i2c.h"

// send a command, as soon as the master takes one
static void i2c_cmd(uint32_t cmd) {
  while (!(CSR(csr.i2c.status) & CSR__I2C__STATUS__CMD_READY_bm)) {
  }
  CSR(csr.i2c.cmd) = cmd;
}

// wait until the master is done; -1 if a device did not acknowledge
static int i2c_done(void) {
  uint32_t s;
  do {
    s = CSR(csr.i2c.status);
  } while (s & CSR__I2C__STATUS__BUSY_bm);
  return (s & CSR__I2C__STATUS__MISSED_ACK_bm) ? -1 : 0;
}

int i2c_write(uint8_t addr, const uint8_t *buf, int n, int stop) {
  if (n <= 0) {  // no byte: no command (a write_multiple needs a last byte)
    return 0;
  }
  i2c_cmd((addr & 0x7fu) | CSR__I2C__CMD__WRITE_MULTIPLE_bm | (stop ? CSR__I2C__CMD__STOP_bm : 0));
  for (int i = 0; i < n; i++) {
    while (!(CSR(csr.i2c.status) & CSR__I2C__STATUS__TX_READY_bm)) {
    }
    CSR(csr.i2c.tx) = buf[i] | (i == n - 1 ? CSR__I2C__TX__LAST_bm : 0);
  }
  return i2c_done();
}

int i2c_read(uint8_t addr, uint8_t *buf, int n) {
  int err = 0;  // n <= 0: no command, 0
  for (int i = 0; i < n; i++) {
    // a read command for each byte; the last one with a stop (and a NACK)
    i2c_cmd((addr & 0x7fu) | CSR__I2C__CMD__READ_bm | (i == n - 1 ? CSR__I2C__CMD__STOP_bm : 0));
    uint32_t r;
    do {
      r = CSR(csr.i2c.rx);  // a read with valid set takes the byte
    } while (!(r & CSR__I2C__RX__VALID_bm));
    buf[i] = (uint8_t)(r & CSR__I2C__RX__DATA_bm);
    // missed_ack holds until the next command: look before sending it
    err |= i2c_done();
  }
  return err;
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
