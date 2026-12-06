// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The simplest FAT: FAT16 and FAT32, read only, the root directory, 8.3
// names (long names are skipped). On top of sd.h: the same code for the
// card in SPI mode and on the SD bus.
//==========================================================================

#ifndef FAT_H
#define FAT_H

#include <stdint.h>

typedef struct {
  char     name[13];  // "NAME.EXT"
  uint8_t  attr;      // 0x10: a directory
  uint32_t cluster;   // its first cluster
  uint32_t size;      // in bytes
} fat_entry_t;

// find the volume (the first partition, or a card with no partition
// table) and read its boot sector. 16 or 32: the FAT type; -1: none
int fat_mount(void);

// the root directory: f(entry) for each file and directory in it
void fat_list(void (*f)(const fat_entry_t *e));

// find name ("HELLO.TXT", upper case) in the root; 0: found, -1: not
int fat_find(const char *name, fat_entry_t *e);

// the file, a block at a time: f(data, n) for each piece, n up to 512.
// 0: all of it, -1: a read error
int fat_read(const fat_entry_t *e, void (*f)(const uint8_t *data, uint32_t n));

#endif  // FAT_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
