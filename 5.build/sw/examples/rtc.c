// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: the real-time clock (rtc.h; the lab 1.labs/01.poor-student-RTC).
// Set the clock 10 us before sec_lo runs over into sec_hi, read it across
// that carry, and check it against the CPU's cycle counter. Then print the
// time once a second.
//
// make load APP=rtc (in 5.build).
//==========================================================================

#include "edusoc.h"
#include "rtc.h"

static void print_time(const char *what, const rtc_time_t *t) {
  uart_puts(what);
  uart_puthex((uint32_t)(t->sec >> 32));
  uart_putc(':');
  uart_puthex((uint32_t)t->sec);
  uart_puts(" s ");
  uart_putdec(t->nsec);
  uart_puts(" ns\n");
}

int main(void) {
  rtc_time_t t0, t1, prev, now;
  int        ok = 1;

  uart_puts("\nrtc: 64-bit seconds and nanoseconds on a 32-bit bus\n");

  // 10 us before the carry from sec_lo into sec_hi
  t0.sec  = 0xFFFFFFFFull;
  t0.nsec = 1000000000u - 10000u;
  rtc_set(&t0);

  uint32_t c0 = cycles();
  rtc_get(&t0);
  delay_us(20);
  rtc_get(&t1);
  uint32_t c1 = cycles();
  print_time("before: ", &t0);
  print_time("after:  ", &t1);

  // the carry went all the way into sec_hi
  ok &= (t0.sec == 0xFFFFFFFFull) && (t1.sec == 0x100000000ull);

  // the RTC and the cycle counter agree, to the few clocks of the reads
  uint32_t ns_rtc = rtc_diff_ns(&t0, &t1);
  uint32_t ns_cyc = (c1 - c0) * 1000u / CLK_MHZ;
  uart_puts("20 us: rtc ");
  uart_putdec(ns_rtc);
  uart_puts(" ns, cycle counter ");
  uart_putdec(ns_cyc);
  uart_puts(" ns\n");
  ok &= (ns_rtc <= ns_cyc) && (ns_cyc - ns_rtc < 1000u);

  // never backwards
  rtc_get(&prev);
  for (int i = 0; i < 200; i++) {
    rtc_get(&now);
    ok &= (now.sec > prev.sec) || (now.sec == prev.sec && now.nsec > prev.nsec);
    ok &= (now.nsec < 1000000000u);
    prev = now;
  }

  uart_puts(ok ? "rtc: pass\n" : "rtc: FAIL\n");
  uart_puts("rtc: done\n");

  // a tick a second
  for (;;) {
    uint64_t s = now.sec;
    while (now.sec == s) {
      rtc_get(&now);
    }
    print_time("", &now);
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
