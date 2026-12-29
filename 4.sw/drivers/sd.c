// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// microSD driver, read only (sd.h). The start-up of the SD Physical Layer
// Simplified Specification, in both modes:
//   CMD0   go idle (in SPI mode with CS low: the card enters SPI mode)
//   CMD8   interface condition, 0x1aa: a version 2 card echoes it
//   ACMD41 (CMD55 first) start, HCS: wait until the card is ready
//   SPI mode: CMD58 reads the OCR (CCS: SDHC)
//   SD bus:   CMD2 (CID), CMD3 (its address, RCA), CMD7 (select it),
//             ACMD6 (4 data lines)
//   SDSC: CMD16, 512-byte blocks
// Then the clock goes from 360 kHz to 18 MHz. CMD17 reads a block: its
// address in blocks (SDHC) or in bytes (SDSC).
//==========================================================================

#include "edusoc.h"
#include "sd.h"

#define DIV_SLOW 149  // card clock = 108 MHz / (2 x (div + 1)): 360 kHz
#define DIV_FAST 2    // 18 MHz

static int      bus;   // 1: the SD bus, 0: SPI mode
static int      sdhc;  // 1: block addresses
static uint32_t rca;   // SD bus: the card's address

int sd_is_bus(void) {
  return bus;
}

int sd_is_sdhc(void) {
  return sdhc;
}

static void sd_div(uint32_t div) {
  CSR(csr.sd.ctrl) = (CSR(csr.sd.ctrl) & ~CSR__SD__CTRL__DIV_bm) | div;
}

//--------------------------------------------------------------------------
// SPI mode
//--------------------------------------------------------------------------
static uint8_t spi_xfer(uint8_t b) {
  CSR(csr.sd.tx) = b;
  uint32_t r;
  do {
    r = CSR(csr.sd.rx);
  } while (r & CSR__SD__RX__BUSY_bm);
  return (uint8_t)(r & CSR__SD__RX__DATA_bm);
}

static void spi_cs(int on) {
  CSR(csr.sd.ctrl) = (CSR(csr.sd.ctrl) & ~CSR__SD__CTRL__CS_bm) | (on ? CSR__SD__CTRL__CS_bm : 0);
}

// the CRC7 of a command (x^7 + x^3 + 1), in bits [7:1], with the end bit
static uint8_t crc7(const uint8_t *b, int n) {
  uint8_t crc = 0;
  for (int i = 0; i < n; i++) {
    for (int k = 7; k >= 0; k--) {
      uint8_t in = (uint8_t)(((b[i] >> k) ^ (crc >> 6)) & 1);
      crc        = (uint8_t)((crc << 1) & 0x7f);
      if (in) {
        crc ^= 0x09;
      }
    }
  }
  return (uint8_t)((crc << 1) | 1);
}

// a command; returns its R1 (0xff: no answer). CS stays low for the rest
static uint8_t spi_cmd(uint8_t idx, uint32_t arg) {
  uint8_t c[6] = {(uint8_t)(0x40 | idx), (uint8_t)(arg >> 24), (uint8_t)(arg >> 16),
                  (uint8_t)(arg >> 8),   (uint8_t)arg,         0};
  c[5]         = crc7(c, 5);
  spi_cs(1);
  spi_xfer(0xff);
  for (int i = 0; i < 6; i++) {
    spi_xfer(c[i]);
  }
  uint8_t r1 = 0xff;
  for (int i = 0; i < 10 && (r1 & 0x80); i++) {
    r1 = spi_xfer(0xff);
  }
  return r1;
}

static void spi_end(void) {
  spi_cs(0);
  spi_xfer(0xff);  // eight clocks with CS high: the card lets go of MISO
}

static int spi_init(void) {
  sd_div(DIV_SLOW);
  spi_cs(0);
  for (int i = 0; i < 10; i++) {  // 80 clocks to wake the card
    spi_xfer(0xff);
  }
  uint8_t r1 = spi_cmd(0, 0);
  spi_end();
  if (r1 != 0x01) {
    return -1;
  }
  r1          = spi_cmd(8, 0x1aa);
  uint32_t r7 = 0;
  for (int i = 0; i < 4; i++) {
    r7 = (r7 << 8) | spi_xfer(0xff);
  }
  spi_end();
  int v2 = (r1 == 0x01) && ((r7 & 0xfff) == 0x1aa);
  for (int t = 0; t < 1000; t++) {  // ACMD41 until the card is ready
    spi_cmd(55, 0);
    spi_end();
    r1 = spi_cmd(41, v2 ? 0x40000000u : 0);
    spi_end();
    if (r1 == 0x00) {
      break;
    }
    delay_us(1000);
  }
  if (r1 != 0x00) {
    return -1;
  }
  sdhc = 0;
  if (v2) {
    r1           = spi_cmd(58, 0);  // the OCR: bit 30, CCS
    uint8_t ocr0 = spi_xfer(0xff);
    for (int i = 0; i < 3; i++) {
      spi_xfer(0xff);
    }
    spi_end();
    sdhc = (r1 == 0x00) && (ocr0 & 0x40);
  }
  if (!sdhc) {
    spi_cmd(16, 512);
    spi_end();
  }
  sd_div(DIV_FAST);
  return 0;
}

static int spi_read(uint32_t lba, uint8_t *buf) {
  int ok = 0;
  if (spi_cmd(17, sdhc ? lba : lba * 512u) == 0x00) {
    uint8_t  tok = 0xff;
    uint32_t t0  = cycles();
    while (tok == 0xff && cycles() - t0 < 100000u * CLK_MHZ) {  // the data token, 100 ms (4.6.2.1)
      tok = spi_xfer(0xff);
    }
    if (tok == 0xfe) {
      for (int i = 0; i < 512; i++) {
        buf[i] = spi_xfer(0xff);
      }
      spi_xfer(0xff);  // its CRC16, not checked in SPI mode
      spi_xfer(0xff);
      ok = 1;
    }
  }
  spi_end();
  return ok ? 0 : -1;
}

//--------------------------------------------------------------------------
// the SD bus: the hardware sends, receives and checks
//--------------------------------------------------------------------------
#define R_NONE 0
#define R_48   1
#define R_136  2

// a command; 0: its response came (resp0-3), -1: none, or a bad CRC
static int bus_cmd(uint32_t idx, uint32_t arg, uint32_t resp, int crc, int data) {
  CSR(csr.sd.arg) = arg;
  CSR(csr.sd.cmd) = idx | (resp << CSR__SD__CMD__RESP_bp) | (crc ? CSR__SD__CMD__CRC_bm : 0) |
                    (data ? CSR__SD__CMD__DATA_bm : 0);
  uint32_t s;
  do {
    s = CSR(csr.sd.status);
  } while (s & CSR__SD__STATUS__BUSY_bm);
  return (s & (CSR__SD__STATUS__CMD_TIMEOUT_bm | CSR__SD__STATUS__CMD_CRC_ERR_bm)) ? -1 : 0;
}

// an application command: CMD55 first
static int bus_acmd(uint32_t idx, uint32_t arg, uint32_t resp, int crc) {
  if (bus_cmd(55, rca << 16, R_48, 1, 0)) {
    return -1;
  }
  return bus_cmd(idx, arg, resp, crc, 0);
}

static int bus_init(void) {
  CSR(csr.sd.ctrl) = DIV_SLOW;  // 1 data line; the clock runs from reset
  delay_us(1000);               // over 74 clocks
  rca = 0;
  bus_cmd(0, 0, R_NONE, 0, 0);
  int      v2  = bus_cmd(8, 0x1aa, R_48, 1, 0) == 0 && (CSR(csr.sd.resp0) & 0xfff) == 0x1aa;
  uint32_t ocr = 0;
  for (int t = 0; t < 1000; t++) {  // ACMD41 until bit 31 (powered up)
    if (bus_acmd(41, (v2 ? 0x40000000u : 0) | 0x00ff8000u, R_48, 0) == 0) {
      ocr = CSR(csr.sd.resp0);
      if (ocr & 0x80000000u) {
        break;
      }
    }
    delay_us(1000);
  }
  if (!(ocr & 0x80000000u)) {
    return -1;
  }
  sdhc = (ocr & 0x40000000u) != 0;
  if (bus_cmd(2, 0, R_136, 0, 0) || bus_cmd(3, 0, R_48, 1, 0)) {  // CID, then the RCA
    return -1;
  }
  rca = CSR(csr.sd.resp0) >> 16;
  if (bus_cmd(7, rca << 16, R_48, 1, 0)) {  // select the card (R1b)
    return -1;
  }
  // R1b: the card holds DAT0 low while busy. 250 ms at most, the write bound (4.6.2.2)
  uint32_t t0 = cycles();
  while (!(CSR(csr.sd.status) & CSR__SD__STATUS__DAT0_bm)) {
    if (cycles() - t0 > 250000u * CLK_MHZ) {
      return -1;
    }
  }
  if (bus_acmd(6, 2, R_48, 1)) {  // 4 data lines
    return -1;
  }
  if (!sdhc) {
    bus_cmd(16, 512, R_48, 1, 0);
  }
  CSR(csr.sd.ctrl) = CSR__SD__CTRL__WIDTH4_bm | DIV_FAST;
  return 0;
}

static int bus_read(uint32_t lba, uint8_t *buf) {
  if (bus_cmd(17, sdhc ? lba : lba * 512u, R_48, 1, 1)) {
    return -1;
  }
  uint32_t s = CSR(csr.sd.status);
  if (!(s & CSR__SD__STATUS__DATA_READY_bm) || (s & CSR__SD__STATUS__DATA_CRC_ERR_bm)) {
    return -1;
  }
  for (int i = 0; i < 512; i += 4) {  // 4 bytes a read, the first in [7:0]
    uint32_t w = CSR(csr.sd.data);
    buf[i]     = (uint8_t)w;
    buf[i + 1] = (uint8_t)(w >> 8);
    buf[i + 2] = (uint8_t)(w >> 16);
    buf[i + 3] = (uint8_t)(w >> 24);
  }
  return 0;
}

//--------------------------------------------------------------------------
int sd_init(void) {
  bus = (CSR(csr.sd.status) & CSR__SD__STATUS__SD_BUS_bm) != 0;
  return bus ? bus_init() : spi_init();
}

int sd_read(uint32_t lba, uint8_t *buf) {
  return bus ? bus_read(lba, buf) : spi_read(lba, buf);
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
