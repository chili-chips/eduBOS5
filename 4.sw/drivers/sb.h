// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The Sound Blaster Pro 2 of lab 19, part 8 (lab_19_8's sb_card), through
// the PC's I/O ports. eduSOC has no I/O space: the card has page 5, port p
// at 0x5000_0000 + 4 p, a byte in bits 7..0. The card at 220:
//   OPL3    220-223: bank 0, bank 1, each a register number, then its data
//   mixer   224, 225: the CT1345, index then data
//   DSP     226 reset, 22A read, 22C write and busy, 22E read ready and
//           the IRQ's answer
//   DMA     the 8237's channel 1: 02, 03, 0A, 0B, 0C, 83
//   IRQ 5   bit 5 of port 20, the 8259's IRR
//   clock   84, 85, 86: the OPL3's own clock (lab 19, part 10 only)
// Used by sb_player.c (part 8) and tetris_sb.h (part 9).
//==========================================================================

#ifndef SB_H
#define SB_H

#include "edusoc.h"

#define IO(p) (*(volatile uint32_t *)(uintptr_t)(0x50000000u + ((uint32_t)(p) << 2)))
#define SB    0x220u

static inline void outb(uint32_t p, uint32_t v) {
  IO(p) = v & 0xffu;
}

static inline uint32_t inb(uint32_t p) {
  return IO(p) & 0xffu;
}

// an OPL3 register: 0x000-0x0ff bank 0, 0x100-0x1ff bank 1. The card holds
// the CPU until the chip has it (part 10: until its FIFO has room): no
// delay loops
static inline void opl(uint32_t reg, uint32_t v) {
  uint32_t p = SB + ((reg & 0x100u) ? 2u : 0u);
  outb(p, reg);
  outb(p + 1u, v);
}

// Part 10: the OPL3's clock. 1: right, 0: missing or wrong (no sound). On
// part 8's card, which needs none, the port reads ff: also not 0
static inline uint32_t opl_clock_ok(void) {
  return inb(0x86);
}

static inline uint32_t opl_clock_khz(void) {
  return inb(0x84) | (inb(0x85) << 8);
}

static inline void mix_w(uint32_t i, uint32_t v) {
  outb(SB + 4u, i);
  outb(SB + 5u, v);
}

static inline uint32_t mix_r(uint32_t i) {
  outb(SB + 4u, i);
  return inb(SB + 5u);
}

static inline void dsp_w(uint32_t v) {
  while (inb(SB + 0xcu) & 0x80u) {
  }
  outb(SB + 0xcu, v);
}

static inline uint32_t dsp_r(void) {
  while (!(inb(SB + 0xeu) & 0x80u)) {
  }
  return inb(SB + 0xau);
}

// 1, 3 us, 0, then aa within 100 us
static inline int dsp_reset(void) {
  outb(SB + 6u, 1);
  delay_us(3);
  outb(SB + 6u, 0);
  for (int i = 0; i < 100; i++) {
    if (inb(SB + 0xeu) & 0x80u) {
      return inb(SB + 0xau) == 0xaau ? 0 : -1;
    }
    delay_us(1);
  }
  return -1;
}

// DMA channel 1: memory to the card, single mode, from addr (24 bits),
// len bytes; auto: auto-init
static inline void dma1(uint32_t addr, uint32_t len, int autoinit) {
  outb(0x0a, 0x05);                         // mask channel 1
  outb(0x0c, 0x00);                         // the flip-flop: low byte next
  outb(0x0b, 0x49u | (autoinit ? 0x10u : 0u));  // single, read, channel 1
  outb(0x02, addr);
  outb(0x02, addr >> 8);
  outb(0x83, addr >> 16);                   // the page
  outb(0x03, len - 1u);
  outb(0x03, (len - 1u) >> 8);
  outb(0x0a, 0x01);                         // unmask
}

// IRQ 5: the 8259's IRR bit 5 (port 20); answered by a read of 22E
static inline int sb_irq(void) {
  if (inb(0x20) & 0x20u) {
    (void)inb(SB + 0xeu);
    return 1;
  }
  return 0;
}

#endif  // SB_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
