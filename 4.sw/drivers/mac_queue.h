// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//==========================================================================
// Lab 22, bonus 3: step 6's MAC array with its results in a queue
// (macq_soc); only the bonus 3 bitstream has it. Step 6's driver
// (mac_ring.h) and four registers more.
//
// With the queue on, each output also goes into the queue. The hardware
// counts: entries (results that wait) and free (room left). The CPU reads
// them instead of keeping pointers. A result that finds no room is lost,
// and the sticky overflow flag goes up until the CPU writes 1 to it.
//
// Two helpers, if the chip has them (mac_has_pushpop, mac_has_pop_valid):
//   mac_pushpop()   one read: a sample in, the oldest result out
//   mac_pop_valid() a pop with a valid bit: pop until mac_valid() is 0
//==========================================================================

#ifndef MAC_QUEUE_H
#define MAC_QUEUE_H

#include "../../1.labs/22.soundmind/BONUS_3---RingCounters/1.gowin/src/generated/macq_csr.h"
#include "mac_ring.h"

#define MACQ_CSR(member) \
  (*(volatile uint32_t *)(uintptr_t)(MAC_PAGE + offsetof(macq_csr_t, member)))
#define MACQ_PUSHPOP ((volatile uint32_t *)(uintptr_t)(MAC_PAGE + offsetof(macq_page_t, pushpop)))

// the queue on or off; on also empties it, with the ring's head
static inline uint32_t mac_queue(uint32_t on) {
  MACQ_CSR(outq) = on;
  MAC_CSR(ctrl)  = MAC_CSR__CTRL__CLEAR_bm;
  return (MACQ_CSR(outq) & MACQ_CSR__OUTQ__SIZE_bm) >> MACQ_CSR__OUTQ__SIZE_bp;
}

// results that wait
static inline uint32_t mac_entries(void) {
  return MACQ_CSR(counts) & MACQ_CSR__COUNTS__ENTRIES_bm;
}

// room left; a layer still running adds its rows after this read
static inline uint32_t mac_free(void) {
  return (MACQ_CSR(counts) & MACQ_CSR__COUNTS__FREE_bm) >> MACQ_CSR__COUNTS__FREE_bp;
}

// the oldest result; it leaves the queue
static inline int32_t mac_pop(void) {
  return (int32_t)MACQ_CSR(pop);
}

// 1: a result was lost since the last mac_overflow_clear()
static inline uint32_t mac_overflow(void) {
  return MACQ_CSR(flags) & MACQ_CSR__FLAGS__OVERFLOW_bm;
}

static inline void mac_overflow_clear(void) {
  MACQ_CSR(flags) = MACQ_CSR__FLAGS__OVERFLOW_bm;  // write 1 to clear
}

// the helpers this chip has: 1 or 0
static inline uint32_t mac_has_pushpop(void) {
  return (MACQ_CSR(outq) & MACQ_CSR__OUTQ__PUSHPOP_bm) >> MACQ_CSR__OUTQ__PUSHPOP_bp;
}

static inline uint32_t mac_has_pop_valid(void) {
  return (MACQ_CSR(outq) & MACQ_CSR__OUTQ__POP_VALID_bm) >> MACQ_CSR__OUTQ__POP_VALID_bp;
}

// the oldest result with its valid bit; 0 when empty
static inline uint32_t mac_pop_valid(void) {
  return MACQ_CSR(popv);
}

// 1: the word holds a result
static inline uint32_t mac_valid(uint32_t word) {
  return (word & MACQ_CSR__POPV__VALID_bm) != 0;
}

// a sample in and the oldest result out, in one read: the address carries
// the sample. The read waits for the last layer, as a push does. It
// returns the word mac_pop_valid() would, or mac_pop()'s without popv
static inline uint32_t mac_pushpop(int8_t sample) {
  return MACQ_PUSHPOP[(uint8_t)sample];
}

#endif  // MAC_QUEUE_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
