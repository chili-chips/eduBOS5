// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 14: an interrupt. Each press of S2 interrupts the CPU. The
// handler (trap_handler, called from start.S) does as little as it can:
// it clears the button's pending flag, counts the press, notes where the
// CPU was (mepc), and lights the count on the LEDs. main() sleeps in WFI
// and, when it wakes, prints the press on the console. Console: Tera Term,
// 115200 baud, 8N1.

#include <stdint.h>

// the I/O registers (cpu123_lab14.sv)
#define LEDS   (*(volatile uint32_t *)0x80000000u)  // bits 5..0: LED5..LED0, 1 lit
#define UART   (*(volatile uint32_t *)0x8000000Cu)  // write: send a byte; read: bit 0 busy
#define BUTTON (*(volatile uint32_t *)0x80000010u)  // bit 0 pending (write 1: clear)

#define MIE_MEIE    (1u << 11)  // mie: the external interrupt
#define MSTATUS_MIE (1u << 3)   // mstatus: interrupts on
#define MCAUSE_MEI  0x8000000Bu

static volatile uint32_t presses;   // the handler counts, main() prints
static volatile uint32_t mepcs[8];  // where each press found the CPU (the last 8)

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

static inline uint32_t read_mcause(void) {
  uint32_t v;
  __asm__ volatile("csrr %0, mcause" : "=r"(v));
  return v;
}

static inline uint32_t read_mepc(void) {
  uint32_t v;
  __asm__ volatile("csrr %0, mepc" : "=r"(v));
  return v;
}

// every trap and interrupt comes here (start.S saved the registers)
void trap_handler(uint32_t *frame) {
  (void)frame;
  uint32_t cause = read_mcause();
  if (cause == MCAUSE_MEI) {
    BUTTON    = 1u;  // first: clear the pending flag, or it interrupts again at once
    presses   = presses + 1;
    mepcs[presses %
          8u] = read_mepc();  // the instruction that has not run yet: mret goes back to it
    LEDS      = presses;
    return;
  }
  // nothing else is expected here: say so, and stop
  uart_puts("unexpected trap, mcause ");
  uart_puthex(cause);
  uart_puts("\r\n");
  for (;;) {
  }
}

int main(void) {
  uint32_t shown = 0;

  uart_puts("\r\nCPU123 lab 14: press S2\r\n");
  __asm__ volatile("csrs mie, %0" : : "r"(MIE_MEIE));
  __asm__ volatile("csrs mstatus, %0" : : "r"(MSTATUS_MIE));

  for (;;) {
    __asm__ volatile("wfi");  // sleep until an interrupt is pending
    while (shown != presses) {
      shown = shown + 1;
      uart_puts("S2: press ");
      uart_puthex(shown);
      uart_puts(", the interrupt came at mepc ");
      uart_puthex(mepcs[shown % 8u]);
      uart_puts("\r\n");
    }
  }
}
