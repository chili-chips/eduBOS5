// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 15: the timer. mtime counts microseconds; the timer
// interrupt comes when it reaches mtimecmp. The handler moves mtimecmp on
// by 1000 each time: a tick every millisecond, the heartbeat an operating
// system schedules by. Every 1000 ticks main() prints the uptime; LED0
// blinks once a second; S2 (lab 14's interrupt) still works, and its line
// says at which tick it came. delay_ms() sleeps on the tick: WFI, not a
// busy loop. Console: Tera Term, 115200 baud, 8N1.

#include <stdint.h>

// the I/O registers (cpu123_lab15.sv)
#define LEDS     (*(volatile uint32_t *)0x80000000u)  // bits 5..0: LED5..LED0, 1 lit
#define UART     (*(volatile uint32_t *)0x8000000Cu)  // write: send a byte; read: bit 0 busy
#define BUTTON   (*(volatile uint32_t *)0x80000010u)  // bit 0 pending (write 1: clear)
#define MTIME_LO (*(volatile uint32_t *)0x80000020u)
#define MTIME_HI (*(volatile uint32_t *)0x80000024u)
#define CMP_LO   (*(volatile uint32_t *)0x80000028u)
#define CMP_HI   (*(volatile uint32_t *)0x8000002Cu)

#define MIE_MEIE    (1u << 11)  // mie: the external interrupt (S2)
#define MIE_MTIE    (1u << 7)   // mie: the timer interrupt
#define MSTATUS_MIE (1u << 3)   // mstatus: interrupts on
#define MCAUSE_MEI  0x8000000Bu
#define MCAUSE_MTI  0x80000007u

#define TICK_US 1000u  // a tick: 1000 us, 1 ms

static volatile uint32_t ticks;          // since the start
static volatile uint32_t seconds;        // every 1000 ticks
static volatile uint32_t presses;        // of S2
static volatile uint32_t press_tick[8];  // the tick of each press (the last 8)
static uint32_t          ms;             // ticks into this second (the handler's)
static uint64_t          next_cmp;       // the next tick's mtime (the handler's)

static void uart_putc(char c) {
  while (UART & 1u) {
  }
  UART = (uint8_t)c;
}

static void uart_puts(const char *s) {
  while (*s) {
    uart_putc(*s++);
  }
}

static void uart_puthex(uint32_t v) {
  uart_puts("0x");
  for (int sh = 28; sh >= 0; sh -= 4) {
    uart_putc("0123456789abcdef"[(v >> sh) & 15u]);
  }
}

// mtime, 64 bits, read as two words: the high word again, to see that the
// low one did not wrap in between
static uint64_t mtime_read(void) {
  uint32_t hi, lo;
  do {
    hi = MTIME_HI;
    lo = MTIME_LO;
  } while (hi != MTIME_HI);
  return ((uint64_t)hi << 32) | lo;
}

// mtimecmp, 64 bits, written as two words. In between, mtimecmp is half
// old, half new: never less than both. Low word all 1s first, so the half
// way value is big, never a false interrupt
static void mtimecmp_write(uint64_t v) {
  CMP_LO = 0xffffffffu;
  CMP_HI = (uint32_t)(v >> 32);
  CMP_LO = (uint32_t)v;
}

// sleep n ticks: WFI between them, no busy loop (S2 wakes it too; it
// sleeps on)
static void delay_ms(uint32_t n) {
  uint32_t t0 = ticks;
  while (ticks - t0 < n) {
    __asm__ volatile("wfi");
  }
}

static inline uint32_t read_mcause(void) {
  uint32_t v;
  __asm__ volatile("csrr %0, mcause" : "=r"(v));
  return v;
}

// every trap and interrupt comes here (start.S saved the registers)
void trap_handler(uint32_t *frame) {
  (void)frame;
  uint32_t cause = read_mcause();
  if (cause == MCAUSE_MTI) {
    next_cmp += TICK_US;  // from the last compare, not from now: no drift
    mtimecmp_write(next_cmp);
    ticks = ticks + 1;
    ms    = ms + 1;
    if (ms == 500u) {
      LEDS = LEDS ^ 1u;  // LED0: on half a second, off half a second
    }
    if (ms == 1000u) {
      ms      = 0;
      seconds = seconds + 1;
      LEDS    = LEDS ^ 1u;
    }
    return;
  }
  if (cause == MCAUSE_MEI) {
    BUTTON                   = 1u;
    presses                  = presses + 1;
    press_tick[presses % 8u] = ticks;
    LEDS                     = (LEDS & 1u) | ((presses & 31u) << 1);  // LED5..LED1: the presses
    return;
  }
  uart_puts("unexpected trap, mcause ");
  uart_puthex(cause);
  uart_puts("\r\n");
  for (;;) {
  }
}

int main(void) {
  uint32_t shown_s = 0, shown_p = 0;

  uart_puts("\r\nCPU123 lab 15: a 1 ms tick; press S2\r\n");
  next_cmp = mtime_read() + TICK_US;  // the first tick
  mtimecmp_write(next_cmp);
  __asm__ volatile("csrs mie, %0" : : "r"(MIE_MTIE | MIE_MEIE));
  __asm__ volatile("csrs mstatus, %0" : : "r"(MSTATUS_MIE));

  for (;;) {
    delay_ms(1);  // sleep to the next tick
    while (shown_p != presses) {
      shown_p = shown_p + 1;
      uart_puts("S2: press ");
      uart_puthex(shown_p);
      uart_puts(" at tick ");
      uart_puthex(press_tick[shown_p % 8u]);
      uart_puts("\r\n");
    }
    if (shown_s != seconds) {
      shown_s = seconds;
      uart_puts("uptime ");
      uart_puthex(shown_s);
      uart_puts(" s\r\n");
    }
  }
}
