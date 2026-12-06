// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The real-time clock (2.rtl/1.lib/rtc.sv): 64-bit seconds and 30-bit
// nanoseconds, 94 bits on a 32-bit bus.
//
// Read: nsec first. That one read also copies the seconds of the same clock
// into sec_lo and sec_hi, so the three words belong together even when a
// second (or 2**32 seconds) rolls over between the loads.
//
// Write: the three set_ words, then ctrl.load. The clock takes all three in
// one clock edge, so it never runs with a half-written time.
//==========================================================================

#ifndef RTC_H
#define RTC_H

#include "edusoc.h"

typedef struct {
  uint64_t sec;
  uint32_t nsec;  // 0 to 999999999
} rtc_time_t;

static inline void rtc_get(rtc_time_t *t) {
  t->nsec     = CSR(csr.rtc.nsec);  // this read latches the seconds
  uint32_t lo = CSR(csr.rtc.sec_lo);
  uint32_t hi = CSR(csr.rtc.sec_hi);
  t->sec      = ((uint64_t)hi << 32) | lo;
}

static inline void rtc_set(const rtc_time_t *t) {
  CSR(csr.rtc.set_nsec)   = t->nsec;
  CSR(csr.rtc.set_sec_lo) = (uint32_t)t->sec;
  CSR(csr.rtc.set_sec_hi) = (uint32_t)(t->sec >> 32);
  CSR(csr.rtc.ctrl)       = CSR__RTC__CTRL__LOAD_bm;  // all three at once
}

// b - a in ns; a and b at most about 4.29 s apart
static inline uint32_t rtc_diff_ns(const rtc_time_t *a, const rtc_time_t *b) {
  return (uint32_t)(b->sec - a->sec) * 1000000000u + b->nsec - a->nsec;
}

#endif  // RTC_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
