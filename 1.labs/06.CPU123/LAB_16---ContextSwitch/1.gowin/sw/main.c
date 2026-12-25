// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 16: a context switch. Three tasks share the CPU of lab 15,
// round robin: A, B, C, A, B, C... The timer's tick (every millisecond)
// takes the CPU from the running task and gives it to the next; a task can
// also give it away early, with ecall (yield).
//   A, B  register tests (regtest.S): every register filled, then checked,
//         again and again; a lost register is an error
//   C     the console: on each press of S2, and once a second, a line with
//         A's and B's rounds and errors; it yields at once when there is
//         nothing to print
// LED0..LED2: the task that runs (all three look lit: 1 ms each). Console:
// Tera Term, 115200 baud, 8N1.

#include <stdint.h>

// the I/O registers (cpu123_lab15.sv)
#define LEDS     (*(volatile uint32_t *)0x80000000u)
#define UART     (*(volatile uint32_t *)0x8000000Cu)
#define BUTTON   (*(volatile uint32_t *)0x80000010u)
#define MTIME_LO (*(volatile uint32_t *)0x80000020u)
#define MTIME_HI (*(volatile uint32_t *)0x80000024u)
#define CMP_LO   (*(volatile uint32_t *)0x80000028u)
#define CMP_HI   (*(volatile uint32_t *)0x8000002Cu)

#define MIE_MEIE     (1u << 11)
#define MIE_MTIE     (1u << 7)
#define MSTATUS_MPIE (1u << 7)  // mret copies it to MIE: the tasks run with interrupts on
#define MCAUSE_MEI   0x8000000Bu
#define MCAUSE_MTI   0x80000007u
#define MCAUSE_ECALL 11u

#define TICK_US     1000u  // a tick: 1 ms
#define N_TASKS     3
#define STACK_WORDS 128  // 512 bytes a task: the trap frame (128) and C's needs
#define FRAME_WORDS 32
#define SYS_YIELD   1u

void regtest(uint32_t seed, volatile uint32_t *stats);
void task_start(uint32_t *frame);

static uint32_t          stacks[N_TASKS][STACK_WORDS];
static uint32_t         *task_sp[N_TASKS];  // each task's frame, while it does not run
static uint32_t          cur;               // the task that runs
static uint64_t          next_cmp;
static uint32_t          ms;  // ticks into this second
static volatile uint32_t ticks, seconds, presses;
static volatile uint32_t stats_a[3], stats_b[3];  // rounds, errors, (scratch)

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

static uint64_t mtime_read(void) {
  uint32_t hi, lo;
  do {
    hi = MTIME_HI;
    lo = MTIME_LO;
  } while (hi != MTIME_HI);
  return ((uint64_t)hi << 32) | lo;
}

static void mtimecmp_write(uint64_t v) {  // the safe way (lab 15)
  CMP_LO = 0xffffffffu;
  CMP_HI = (uint32_t)(v >> 32);
  CMP_LO = (uint32_t)v;
}

static inline uint32_t read_mcause(void) {
  uint32_t v;
  __asm__ volatile("csrr %0, mcause" : "=r"(v));
  return v;
}

// give the CPU to the next task now
static void yield(void) {
  register uint32_t a7 __asm__("a7") = SYS_YIELD;
  __asm__ volatile("ecall" : : "r"(a7) : "memory");
}

// the scheduler: frame is the stopped task's (start.S saved it); the
// return value, the frame of the task to run next
uint32_t *trap_handler(uint32_t *frame) {
  uint32_t cause = read_mcause();

  if (cause == MCAUSE_MEI) {  // S2: count it; the same task goes on
    BUTTON  = 1u;
    presses = presses + 1;
    return frame;
  }
  if (cause == MCAUSE_MTI) {  // the tick: the next task
    next_cmp += TICK_US;
    mtimecmp_write(next_cmp);
    ticks = ticks + 1;
    ms    = ms + 1;
    if (ms == 1000u) {  // (no divide: the CPU has no M)
      ms      = 0;
      seconds = seconds + 1;
    }
  }
  else if ((cause == MCAUSE_ECALL) && (frame[17] == SYS_YIELD)) {  // a7: yield
    frame[0] += 4u;  // back after the ecall, not to it
  }
  else {
    uart_puts("unexpected trap, mcause ");
    uart_puthex(cause);
    uart_puts("\r\n");
    for (;;) {
    }
  }
  task_sp[cur] = frame;  // round robin: A, B, C, A...
  cur          = (cur + 1u == N_TASKS) ? 0u : cur + 1u;
  LEDS         = 1u << cur;
  return task_sp[cur];
}

// task C: the console
static void console_task(uint32_t unused0, uint32_t unused1) {
  (void)unused0;
  (void)unused1;
  uint32_t shown_p = 0, shown_s = 0;
  for (;;) {
    if ((shown_p == presses) && (shown_s == seconds)) {
      yield();  // nothing to print
      continue;
    }
    shown_p = presses;
    shown_s = seconds;
    uart_puts("A: ");
    uart_puthex(stats_a[0]);
    uart_puts(" rounds, ");
    uart_puthex(stats_a[1]);
    uart_puts(" errors; B: ");
    uart_puthex(stats_b[0]);
    uart_puts(" rounds, ");
    uart_puthex(stats_b[1]);
    uart_puts(" errors\r\n");
  }
}

// a task's first frame, at the top of its stack: as if it had been
// stopped just before its first instruction
static void task_create(int t, uint32_t entry, uint32_t arg0, uint32_t arg1) {
  uint32_t *frame = &stacks[t][STACK_WORDS - FRAME_WORDS];
  for (int i = 0; i < FRAME_WORDS; i++) {
    frame[i] = 0;
  }
  frame[0]   = entry;  // mepc: where it starts
  frame[10]  = arg0;   // a0, a1: its arguments
  frame[11]  = arg1;
  task_sp[t] = frame;
}

int main(void) {
  uart_puts("\r\nCPU123 lab 16: tasks A, B, C\r\n");
  task_create(0, (uint32_t)regtest, 0x11110000u, (uint32_t)stats_a);
  task_create(1, (uint32_t)regtest, 0x22220000u, (uint32_t)stats_b);
  task_create(2, (uint32_t)console_task, 0, 0);

  next_cmp = mtime_read() + TICK_US;
  mtimecmp_write(next_cmp);
  __asm__ volatile("csrs mie, %0" : : "r"(MIE_MTIE | MIE_MEIE));
  __asm__ volatile("csrs mstatus, %0" : : "r"(MSTATUS_MPIE));  // MIE stays 0 until mret
  cur  = 0;
  LEDS = 1u;
  task_start(task_sp[0]);  // A first; never comes back
  return 0;
}
