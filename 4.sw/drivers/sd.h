// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// microSD card (csr.sd, sd_card.sv), read only: start the card, read
// 512-byte blocks. The same two calls in both hardware modes; which one the
// bitstream has is in csr.sd.status.sd_bus:
//   SPI mode    the commands and the data as bytes over SPI
//   SD bus      the hardware sends a command and checks its CRC; the block
//               comes on 4 data lines into a buffer
//==========================================================================

#ifndef SD_H
#define SD_H

#include <stdint.h>

// start the card; 0: ready, -1: no card or it did not answer
int sd_init(void);

// read block lba (512 bytes) into buf; 0: ok, -1: an error
int sd_read(uint32_t lba, uint8_t *buf);

// after sd_init: 1 the SD bus (4 bits), 0 SPI mode; 1 SDHC/SDXC, 0 SDSC
int sd_is_bus(void);
int sd_is_sdhc(void);

#endif  // SD_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
