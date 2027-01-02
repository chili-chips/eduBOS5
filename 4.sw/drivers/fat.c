// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The simplest FAT (fat.h), after Microsoft's FAT specification:
//
//   block 0      a partition table (MBR): the volume starts at the first
//                partition's block; or the volume's own boot sector
//   boot sector  the BPB: bytes a sector (512), sectors a cluster,
//                reserved sectors, the FATs and their size, the root
//   the FATs     a cluster's entry names the next cluster of its file
//                (FAT16: 2 bytes, FAT32: 4); the end at 0xfff8 / 0x0ffffff8
//   the root     FAT16: a fixed area after the FATs; FAT32: a cluster chain
//   the data     cluster 2 is the first, after the root area
//
// The type is the cluster count's (fewer than 4085: FAT12, not read here;
// fewer than 65525: FAT16; else FAT32). Little endian, as on RISC-V, but
// read byte by byte: the fields are not aligned.
//==========================================================================

#include "fat.h"
#include "sd.h"

static uint8_t  sec[512];          // one sector
static uint32_t sec_lba = ~0u;     // which one is in sec
static int      fat32;             // 1: FAT32, 0: FAT16
static uint32_t spc;               // sectors a cluster
static uint32_t fat_lba;           // the first FAT
static uint32_t root_lba, root_n;  // FAT16: the root area, its sectors
static uint32_t root_clus;         // FAT32: the root's first cluster
static uint32_t data_lba;          // cluster 2

static uint32_t le16(const uint8_t *p) {
  return p[0] | ((uint32_t)p[1] << 8);
}

static uint32_t le32(const uint8_t *p) {
  return le16(p) | (le16(p + 2) << 16);
}

static int read_sec(uint32_t lba) {
  if (lba == sec_lba) {
    return 0;
  }
  sec_lba = ~0u;
  if (sd_read(lba, sec)) {
    return -1;
  }
  sec_lba = lba;
  return 0;
}

// the cluster after c, or 0 at the end of the chain (or on an error)
static uint32_t next_cluster(uint32_t c) {
  uint32_t off = fat32 ? c * 4 : c * 2;
  if (read_sec(fat_lba + off / 512)) {
    return 0;
  }
  uint32_t n   = fat32 ? (le32(&sec[off % 512]) & 0x0fffffffu) : le16(&sec[off % 512]);
  uint32_t eoc = fat32 ? 0x0ffffff8u : 0xfff8u;
  return (n < 2 || n >= eoc) ? 0 : n;
}

static uint32_t cluster_lba(uint32_t c) {
  return data_lba + (c - 2) * spc;
}

int fat_mount(void) {
  sec_lba = ~0u;
  if (read_sec(0)) {
    return -1;
  }
  uint32_t vol = 0;
  // no boot sector here (no jump, not 512-byte sectors): a partition table
  if (!((sec[0] == 0xeb || sec[0] == 0xe9) && le16(&sec[11]) == 512)) {
    // the first partition: in use, and FAT. FAT16: 04, 06, 0e; FAT32: 0b, 0c.
    // Not 07: exFAT (a card over 32 GB) or NTFS
    uint8_t type = sec[446 + 4];
    if (!(type == 0x04 || type == 0x06 || type == 0x0e || type == 0x0b || type == 0x0c)) {
      return -1;
    }
    vol = le32(&sec[446 + 8]);  // the first partition's first block
    if (read_sec(vol)) {
      return -1;
    }
  }
  if (sec[510] != 0x55 || sec[511] != 0xaa || le16(&sec[11]) != 512) {
    return -1;
  }
  spc              = sec[13];
  uint32_t rsvd    = le16(&sec[14]);
  uint32_t nfats   = sec[16];
  uint32_t entries = le16(&sec[17]);
  uint32_t total   = le16(&sec[19]) ? le16(&sec[19]) : le32(&sec[32]);
  uint32_t fatsz   = le16(&sec[22]) ? le16(&sec[22]) : le32(&sec[36]);
  root_clus        = le32(&sec[44]);  // FAT32 only

  fat_lba  = vol + rsvd;
  root_lba = fat_lba + nfats * fatsz;
  root_n   = (entries * 32 + 511) / 512;
  data_lba = root_lba + root_n;
  if (spc == 0) {
    return -1;
  }
  uint32_t clusters = (total - (data_lba - vol)) / spc;
  if (clusters < 4085) {
    return -1;  // FAT12: not here
  }
  fat32 = clusters >= 65525;
  return fat32 ? 32 : 16;
}

// walk the root directory: f(entry) for each one; stop when f returns 1
static void walk_root(int (*f)(const fat_entry_t *e, void *arg), void *arg) {
  uint32_t clus = root_clus, lba = root_lba, n = root_n;
  if (fat32) {
    lba = cluster_lba(clus);
    n   = spc;
  }
  for (;;) {
    for (uint32_t s = 0; s < n; s++) {
      if (read_sec(lba + s)) {
        return;
      }
      for (int i = 0; i < 512; i += 32) {
        const uint8_t *d = &sec[i];
        if (d[0] == 0x00) {
          return;  // the end of the directory
        }
        if (d[0] == 0xe5 || d[11] == 0x0f || (d[11] & 0x08)) {
          continue;  // deleted, a long name, the volume label
        }
        fat_entry_t e;
        int         k = 0;
        for (int j = 0; j < 8 && d[j] != ' '; j++) {
          e.name[k++] = (char)d[j];
        }
        if (d[0] == 0x05) {
          e.name[0] = (char)0xe5;  // 0x05 stands for a real first byte 0xe5
        }
        if (d[8] != ' ') {
          e.name[k++] = '.';
          for (int j = 8; j < 11 && d[j] != ' '; j++) {
            e.name[k++] = (char)d[j];
          }
        }
        e.name[k] = 0;
        e.attr    = d[11];
        e.cluster = le16(&d[26]) | (fat32 ? le16(&d[20]) << 16 : 0);
        e.size    = le32(&d[28]);
        if (f(&e, arg)) {
          return;
        }
        if (read_sec(lba + s)) {  // f may have read other sectors
          return;
        }
      }
    }
    if (!fat32 || (clus = next_cluster(clus)) == 0) {
      return;  // FAT16: the fixed root area ends; FAT32: the chain ends
    }
    lba = cluster_lba(clus);
  }
}

static void (*list_f)(const fat_entry_t *e);  // fat_list's f

static int list_one(const fat_entry_t *e, void *arg) {
  (void)arg;
  list_f(e);
  return 0;
}

void fat_list(void (*f)(const fat_entry_t *e)) {
  list_f = f;
  walk_root(list_one, 0);
}

typedef struct {
  const char  *name;
  fat_entry_t *e;
  int          found;
} find_t;

static int find_one(const fat_entry_t *e, void *arg) {
  find_t     *q = (find_t *)arg;
  const char *a = e->name, *b = q->name;
  while (*a && *a == *b) {
    a++;
    b++;
  }
  if (*a == *b) {
    *q->e    = *e;
    q->found = 1;
  }
  return q->found;
}

int fat_find(const char *name, fat_entry_t *e) {
  find_t q = {name, e, 0};
  walk_root(find_one, &q);
  return q.found ? 0 : -1;
}

int fat_read(const fat_entry_t *e, void (*f)(const uint8_t *data, uint32_t n)) {
  uint32_t left = e->size, clus = e->cluster;
  while (left && clus) {
    for (uint32_t s = 0; s < spc && left; s++) {
      if (read_sec(cluster_lba(clus) + s)) {
        return -1;
      }
      uint32_t n = left < 512 ? left : 512;
      f(sec, n);
      left -= n;
    }
    if (left) {
      clus = next_cluster(clus);
    }
  }
  return left ? -1 : 0;
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
