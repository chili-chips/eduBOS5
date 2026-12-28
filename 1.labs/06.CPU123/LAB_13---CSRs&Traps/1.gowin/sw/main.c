// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 13: traps. The program does, on purpose, five things the CPU
// cannot just run: an illegal instruction, a read of a counter this CPU
// does not have, a system call with ecall (print a character), ebreak, and
// a jump to an address that is not a multiple of 4. Each one traps; the
// handler (trap_handler, called from start.S) prints what happened on the
// console, mcause, mepc and mtval, and carries on after the instruction.
// The LEDs count the traps. Console: Tera Term, 115200 baud, 8N1.

#include <stdint.h>

// the I/O registers (cpu123_lab13.sv)
#define LEDS  (*(volatile uint32_t *)0x80000000u)  // bits 5..0: LED5..LED0, 1 lit
#define TICKS (*(volatile uint32_t *)0x80000004u)  // +1 every millisecond
#define UART  (*(volatile uint32_t *)0x8000000Cu)  // write: send a byte; read: bit 0 busy

#define SYS_PUTC 1u  // our one system call: a7 = 1, a0 = the character

static volatile uint32_t traps;  // how many so far

//--------------------------------------------------------------------------
// the console
//--------------------------------------------------------------------------
static void uart_putc(char c) {
  while (UART & 1u) {  // busy: the last byte is still on its way
  }
  UART = (uint8_t)c;
}

static void uart_puts(const char *s) {
  while (*s) {
    uart_putc(*s++);
  }
}

static void uart_puthex(uint32_t v) {  // 0x and 8 hex digits: no divide needed
  uart_puts("0x");
  for (int sh = 28; sh >= 0; sh -= 4) {
    uart_putc("0123456789abcdef"[(v >> sh) & 15u]);
  }
}

//--------------------------------------------------------------------------
// the trap CSRs
//--------------------------------------------------------------------------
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

static inline uint32_t read_mtval(void) {
  uint32_t v;
  __asm__ volatile("csrr %0, mtval" : "=r"(v));
  return v;
}

static inline void write_mepc(uint32_t v) {
  __asm__ volatile("csrw mepc, %0" : : "r"(v));
}

static const char *cause_name(uint32_t cause) {
  switch (cause) {
    case 0:  return "misaligned jump";
    case 2:  return "illegal instruction";
    case 3:  return "ebreak";
    case 11: return "ecall";
    default: return "other";
  }
}

// the trap handler: frame[n] is register xn of the code that trapped
void trap_handler(uint32_t *frame) {
  uint32_t cause = read_mcause();
  uint32_t epc   = read_mepc();

  traps = traps + 1;
  if ((cause == 11u) && (frame[17] == SYS_PUTC)) {  // a system call: a7 says which
    uart_putc((char)frame[10]);                     // a0, the character
  }
  else {
    uart_puts("trap: ");
    uart_puts(cause_name(cause));
    uart_puts(", mepc ");
    uart_puthex(epc);
    uart_puts(", mtval ");
    uart_puthex(read_mtval());
    uart_puts("\r\n");
  }
  write_mepc(epc + 4u);  // carry on after the instruction that trapped
}

// a system call: the trap handler prints the character
static void sys_putc(char c) {
  register uint32_t a0 __asm__("a0") = (uint8_t)c;
  register uint32_t a7 __asm__("a7") = SYS_PUTC;
  __asm__ volatile("ecall" : : "r"(a0), "r"(a7) : "memory");
}

int main(void) {
  uart_puts("\r\nCPU123 lab 13: traps\r\n");

  LEDS = 1;
  __asm__ volatile(".word 0x00000000");  // all zeros: never an instruction

  LEDS = 2;
  __asm__ volatile(".word 0xc0002073");  // csrr x0, cycle: no counters here

  LEDS = 3;
  sys_putc('h');  // four system calls: h, i, the line end
  sys_putc('i');
  sys_putc('\r');
  sys_putc('\n');

  LEDS = 4;
  __asm__ volatile("ebreak");  // a breakpoint: a debugger would stop here

  LEDS = 5;
  __asm__ volatile(  // a jump to 1f + 2: not a multiple of 4
      "la   t0, 1f\n"
      "jalr x0, 2(t0)\n"
      "1:\n"
      :
      :
      : "t0");

  uart_puts("traps: ");
  uart_puthex(traps);
  uart_puts("\r\nend\r\n");
  LEDS = traps;

  for (;;) {  // then LED5 blinks, once a second
    uint32_t t0 = TICKS;
    while (TICKS - t0 < 500u) {
    }
    LEDS = LEDS ^ 0x20u;
  }
}
