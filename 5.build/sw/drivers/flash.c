// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// SPI flash driver: the standard SPI NOR commands, one byte at a time
// through csr.spi (CS low for a whole command):
//   9f  read the JEDEC ID          03  read (3-byte address)
//   06  write enable               05  read status (bit 0: busy)
//   20  erase a 4 KB sector        02  program a page (up to 256 bytes)
//==========================================================================

#include "edusoc.h"
#include "flash.h"

// one byte out on MOSI, one in from MISO
static uint8_t spi_xfer(uint8_t b) {
  CSR(csr.spi.tx) = b;
  uint32_t r;
  do {
    r = CSR(csr.spi.rx);
  } while (r & CSR__SPI__RX__BUSY_bm);
  return (uint8_t)(r & CSR__SPI__RX__DATA_bm);
}

static void spi_cs(int on) {
  CSR(csr.spi.ctrl) = (CSR(csr.spi.ctrl) & ~CSR__SPI__CTRL__CS_bm) | (on ? CSR__SPI__CTRL__CS_bm : 0);
}

// a command and a 3-byte address; CS stays low for the data
static void flash_cmd_addr(uint8_t cmd, uint32_t addr) {
  spi_cs(1);
  spi_xfer(cmd);
  spi_xfer((uint8_t)(addr >> 16));
  spi_xfer((uint8_t)(addr >> 8));
  spi_xfer((uint8_t)addr);
}

// write enable, before an erase or a program
static void flash_wren(void) {
  spi_cs(1);
  spi_xfer(0x06);
  spi_cs(0);
}

// wait while the flash erases or programs
static void flash_wait(void) {
  spi_cs(1);
  spi_xfer(0x05);
  while (spi_xfer(0x00) & 0x01) {
  }
  spi_cs(0);
}

void flash_id(uint8_t id[3]) {
  spi_cs(1);
  spi_xfer(0x9f);
  for (int i = 0; i < 3; i++) {
    id[i] = spi_xfer(0x00);
  }
  spi_cs(0);
}

void flash_read(uint32_t addr, uint8_t *buf, uint32_t n) {
  flash_cmd_addr(0x03, addr);
  for (uint32_t i = 0; i < n; i++) {
    buf[i] = spi_xfer(0x00);
  }
  spi_cs(0);
}

int flash_erase_sector(uint32_t addr) {
  if (addr < FLASH_USER_START || addr >= FLASH_SIZE) {
    return -1;  // the bitstream lives there
  }
  flash_wren();
  flash_cmd_addr(0x20, addr & ~(FLASH_SECTOR - 1));
  spi_cs(0);
  flash_wait();
  return 0;
}

int flash_program(uint32_t addr, const uint8_t *buf, uint32_t n) {
  if (addr < FLASH_USER_START || addr + n > FLASH_SIZE ||
      (addr & ~(FLASH_PAGE - 1)) != ((addr + n - 1) & ~(FLASH_PAGE - 1))) {
    return -1;  // the bitstream, beyond the flash, or across a page
  }
  flash_wren();
  flash_cmd_addr(0x02, addr);
  for (uint32_t i = 0; i < n; i++) {
    spi_xfer(buf[i]);
  }
  spi_cs(0);
  flash_wait();
  return 0;
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
