// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: FreeRTOS on eduSOC (PLUS_RTOS), the smallest program that
// shows what an RTOS does. Two tasks of the same priority:
//
//   blink: LED0 on or off every 2 ticks (2 ms); it notes the tick and
//          tells the printer
//   print: waits to be told, then prints what happened
//
// The printer is slow (a line takes the UART over 2 ms), so the tick takes
// the CPU from it in the middle of a line, runs blink on time, and gives
// the CPU back: the LED keeps its 2 ms while the text comes out. A byte
// from the UART goes the same way: its interrupt notes it and tells the
// printer.
//
// "Tells": a task notification used as a counting semaphore. Each event
// gives one (xTaskNotifyGive), the printer takes one per event
// (ulTaskNotifyTake), so none is lost while it prints. A queue would carry
// the data too, but needs the kernel's queue.c: 2 KB more code. Here the
// data waits in variables, each with one writer.
//
// Then the two tasks measure, with cycles(), what the kernel costs: the
// tick when no task changes, a switch by taskYIELD(), a switch by the tick.
//
// The kernel and its settings: ../freertos (FreeRTOSConfig.h).
// make load APP=freertos (in 6.build).
//==========================================================================

#include "FreeRTOS.h"
#include "edusoc.h"
#include "edusoc_rtos.h"
#include "task.h"

#define BLINK_TICKS 2u     // LED0's period: on 2 ticks, off 2 ticks
#define N_BLINK     6u     // blink toggles LED0 this many times
#define STACK_WORDS 72u    // each task's stack: 57 words used, and 15 spare
#define N_SWITCH    8u     // the switches measured, of each kind
#define RESUMED     1000u  // cycles: a gap this long, and the task was not running

// static allocation: every task's stack and TCB are here, in .bss, so the
// linker counts them
static StackType_t  blink_stack[STACK_WORDS], print_stack[STACK_WORDS];
static StaticTask_t blink_tcb, print_tcb;
static TaskHandle_t blink_task, print_task;

// the events, for the printer: each has one writer, which counts it after
// it wrote the data
static TickType_t        led_tick[N_BLINK];  // blink: when LED0 changed
static volatile uint32_t n_led;              // blink: changes noted
static volatile uint32_t rx_byte, n_rx;      // the UART's interrupt: the byte, bytes noted

// the costs, in CPU cycles: the smallest each time, both tasks measuring
static uint32_t          tick_cyc, yield_cyc = ~0u, slice_cyc = ~0u;
static volatile uint32_t t_mark;    // cycles() just before a task lost the CPU
static volatile uint32_t n_yields;  // switches by taskYIELD() measured
static volatile uint32_t n_slices;  // switches by the tick measured

//--------------------------------------------------------
// The UART's interrupt. The kernel's trap handler (portASM.S) takes the
// tick itself and calls this for any other interrupt: here only the UART
// (mcause 0x8000000B). Take every byte, which clears the request, note it
// and tell the printer; if that woke it, switch to it on the way out
//--------------------------------------------------------
void freertos_risc_v_application_interrupt_handler(void) {
  BaseType_t woken = pdFALSE;
  int        c;
  while ((c = uart_getc()) >= 0) {
    rx_byte = (uint32_t)c;
    n_rx++;
    vTaskNotifyGiveFromISR(print_task, &woken);
  }
  portYIELD_FROM_ISR(woken);
}

//--------------------------------------------------------
// The costs
//--------------------------------------------------------

// the tick, no switch: a task alone spins on cycles(); the tick interrupt
// shows as the one long gap. Its cost: the longest gap less the shortest
static uint32_t tick_cost(void) {
  uint32_t   prev = cycles(), shortest = ~0u, longest = 0;
  TickType_t end = xTaskGetTickCount() + 3;
  while (xTaskGetTickCount() < end) {
    uint32_t c = cycles(), gap = c - prev;
    prev     = c;
    shortest = (gap < shortest) ? gap : shortest;
    longest  = (gap > longest) ? gap : longest;
  }
  return longest - shortest;
}

// a switch by taskYIELD(): the two tasks hand the CPU to each other. Each
// marks the time before its yield; the other, back from its own, reads it
static void yield_cost(void) {
  while (n_yields < N_SWITCH) {
    t_mark = cycles();
    taskYIELD();
    uint32_t d = cycles() - t_mark;
    n_yields++;
    yield_cyc = (d < yield_cyc) ? d : yield_cyc;
  }
}

// a switch by the tick: the two tasks spin, marking the time; the tick
// takes the CPU from one and gives it to the other, which sees a long gap
// since its own last mark, and the other's mark only a switch ago
static void slice_cost(void) {
  uint32_t prev = cycles();
  while (n_slices < N_SWITCH) {
    uint32_t c = cycles();
    if (c - prev > RESUMED) {
      uint32_t d = c - t_mark;
      n_slices++;
      slice_cyc = (d < slice_cyc) ? d : slice_cyc;
    }
    prev   = c;
    t_mark = c;
  }
}

//--------------------------------------------------------
// The tasks
//--------------------------------------------------------

// LED0 every BLINK_TICKS ticks, exactly: xTaskDelayUntil() counts from the
// last wake-up, not from now. Then, with the printer waiting, the tick's cost
static void blink(void *arg) {
  (void)arg;
  TickType_t wake = xTaskGetTickCount();
  uint32_t   led  = 0;

  for (uint32_t i = 0; i < N_BLINK; i++) {
    xTaskDelayUntil(&wake, BLINK_TICKS);
    led ^= 1;
    CSR(csr.gpio.led) = led ? CSR__GPIO__LED__LED0_bm : 0;
    led_tick[i]       = xTaskGetTickCount();
    n_led             = i + 1;
    xTaskNotifyGive(print_task);
  }

  // the printer has printed it all and waits: alone on the CPU
  ulTaskNotifyTake(pdTRUE, portMAX_DELAY);
  tick_cyc = tick_cost();
  xTaskNotifyGive(print_task);
  yield_cost();
  slice_cost();
  for (;;) {
    ulTaskNotifyTake(pdTRUE, portMAX_DELAY);  // done: never wakes again
  }
}

// the events, printed: blink's and the UART's, one per notification taken
static void print(void *arg) {
  (void)arg;
  uint32_t leds = 0, bytes = 0, ok = 1;

  uart_puts("freertos: send a byte\n");
  while (leds < N_BLINK || bytes == 0) {
    ulTaskNotifyTake(pdFALSE, portMAX_DELAY);  // one event: the count less 1
    if (bytes < n_rx) {
      bytes++;
      uart_puts("freertos: got ");
      uart_puthex8(rx_byte);
      uart_putc('\n');
    }
    else if (leds < n_led) {
      // each one BLINK_TICKS after the one before
      ok &= (leds == 0) || (led_tick[leds] - led_tick[leds - 1] == BLINK_TICKS);
      uart_puts("freertos: tick ");
      uart_putdec(led_tick[leds]);
      uart_puts((leds % 2 == 0) ? ": LED0 on\n" : ": LED0 off\n");
      leds++;
    }
  }
  ok &= (n_rx == 1);

  // the costs: blink alone for the tick, then both of us
  xTaskNotifyGive(blink_task);
  ulTaskNotifyTake(pdTRUE, portMAX_DELAY);
  yield_cost();
  slice_cost();

  uart_puts("freertos: costs: tick ");
  uart_putdec(tick_cyc);
  uart_puts(" cycles, a yield switch ");
  uart_putdec(yield_cyc);
  uart_puts(", a tick switch ");
  uart_putdec(slice_cyc);
  uart_putc('\n');
  uart_puts("freertos: stacks used, in words: blink ");
  uart_putdec(STACK_WORDS - uxTaskGetStackHighWaterMark(blink_task));
  uart_puts(", print ");
  uart_putdec(STACK_WORDS - uxTaskGetStackHighWaterMark(NULL));
  uart_puts(" of ");
  uart_putdec(STACK_WORDS);
  uart_puts("; idle ");
  uart_putdec(configMINIMAL_STACK_SIZE - uxTaskGetStackHighWaterMark(xTaskGetIdleTaskHandle()));
  uart_puts(" of ");
  uart_putdec(configMINIMAL_STACK_SIZE);
  uart_puts("; interrupts and main ");
  uart_putdec(irq_stack_used());
  uart_puts(" of ");
  uart_putdec(irq_stack_words());
  uart_putc('\n');
  ok &= (tick_cyc > 0) && (yield_cyc < tick_cyc * 4) && (slice_cyc < tick_cyc * 4);

  uart_puts(ok ? "freertos: pass\n" : "freertos: FAIL\n");
  uart_puts("freertos: done\n");
  for (;;) {
    ulTaskNotifyTake(pdTRUE, portMAX_DELAY);
  }
}

int main(void) {
  rtos_start();  // mtvec, and the interrupts' stack filled to measure it
  uart_puts("\nfreertos: FreeRTOS " tskKERNEL_VERSION_NUMBER ", two tasks\n");

  blink_task = xTaskCreateStatic(blink, "blink", STACK_WORDS, NULL, 1, blink_stack, &blink_tcb);
  print_task = xTaskCreateStatic(print, "print", STACK_WORDS, NULL, 1, print_stack, &print_tcb);

  // from here the kernel runs the tasks; main's stack becomes the
  // interrupts' (link.lds: __freertos_irq_stack_top)
  vTaskStartScheduler();
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
