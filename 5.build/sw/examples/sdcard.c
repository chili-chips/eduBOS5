// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: the microSD card. Start it, find its FAT16 or FAT32 volume,
// list the root directory, print HELLO.TXT, and add up the bytes of
// DATA.BIN (a file over several clusters).
//
// The same code for both hardware modes (SPI, the 4-bit SD bus):
// sd_card.sv's SD_BUS. make load APP=sdcard (in 5.build), a card in.
//==========================================================================

#include "edusoc.h"
#include "fat.h"
#include "sd.h"

static uint32_t sum;

static void print_entry(const fat_entry_t *e) {
  uart_puts("  ");
  uart_puts(e->name);
  uart_puts((e->attr & 0x10) ? "/" : "");
  uart_puts("  ");
  uart_putdec(e->size);
  uart_puts("\n");
}

static void print_data(const uint8_t *d, uint32_t n) {
  for (uint32_t i = 0; i < n; i++) {
    if (d[i] == '\n') {
      uart_putc('\r');
    }
    uart_putc((char)d[i]);
  }
}

static void add_data(const uint8_t *d, uint32_t n) {
  for (uint32_t i = 0; i < n; i++) {
    sum += d[i];
  }
}

int main(void) {
  fat_entry_t e;

  uart_puts("\nsdcard: starting the card\n");
  if (sd_init()) {
    uart_puts("sdcard: no card\n");
    for (;;) {
    }
  }
  uart_puts(sd_is_bus() ? "sdcard: SD bus, 4 bits" : "sdcard: SPI mode");
  uart_puts(sd_is_sdhc() ? ", SDHC\n" : ", SDSC\n");

  int type = fat_mount();
  if (type < 0) {
    uart_puts("sdcard: no FAT16 or FAT32 volume\n");
    for (;;) {
    }
  }
  uart_puts("FAT");
  uart_putdec((uint32_t)type);
  uart_puts(", the root directory:\n");
  fat_list(print_entry);

  if (fat_find("HELLO.TXT", &e) == 0) {
    uart_puts("HELLO.TXT:\n");
    fat_read(&e, print_data);
  }
  if (fat_find("DATA.BIN", &e) == 0) {
    sum = 0;
    fat_read(&e, add_data);
    uart_puts("DATA.BIN: ");
    uart_putdec(e.size);
    uart_puts(" bytes, sum ");
    uart_putdec(sum);
    uart_puts("\n");
  }
  uart_puts("sdcard: done\n");
  for (;;) {
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
