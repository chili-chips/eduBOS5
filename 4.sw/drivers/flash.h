// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The SPI flash of the Tang Nano 20K (XT25F64F, 8 MB) through spi_master
// (csr.spi). The FPGA loads its bitstream from the start of this flash, so
// erase and program refuse any address below FLASH_USER_START.
//
// FLASH_USER_START: above the eduSOC bitstream. 6.build/top_build.GowinEDA/hw_build/impl/pnr/eduSOC.bin
// is 907418 bytes (0x0DD89A; Gowin EDA 1.9.12.04, HDMI or LCD: eduSOC does
// not compress, 6.build/README.md), so 1 MB leaves room for a bigger design.
//==========================================================================

#ifndef FLASH_H
#define FLASH_H

#include <stdint.h>

#define FLASH_USER_START 0x100000u  // the first address the firmware may change
#define FLASH_SIZE       0x800000u  // 8 MB
#define FLASH_SECTOR     4096u      // the erase unit
#define FLASH_PAGE       256u       // the program unit

// the JEDEC ID: maker, type, capacity (0b 40 17: XTX, an XT25F64F)
void flash_id(uint8_t id[3]);

// read n bytes from addr
void flash_read(uint32_t addr, uint8_t *buf, uint32_t n);

// erase the 4 KB sector at addr (every bit to 1; about 50 ms). 0: done;
// -1: refused (below FLASH_USER_START, or beyond the flash), or still busy
// after 3 s
int flash_erase_sector(uint32_t addr);

// program n bytes at addr, within one 256-byte page (the bytes must be
// erased first: a program only turns 1s to 0s). 0: done; -1: refused (none,
// below FLASH_USER_START, beyond the flash, across a page) or still busy
int flash_program(uint32_t addr, const uint8_t *buf, uint32_t n);

#endif  // FLASH_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
