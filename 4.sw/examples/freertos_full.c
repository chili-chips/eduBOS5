// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Example: what FreeRTOS's options cost on eduSOC, measured. The kernel of
// freertos.c with more switched on (FreeRTOSConfig.h, RTOS_FULL): queues,
// mutexes, software timers, a heap (heap_4), the stack overflow check.
// Each measurement is the smallest of a few, in CPU cycles (cycles()):
//
//   tick          the tick interrupt when no task changes
//   yield         taskYIELD() to a task of the same priority
//   queue send    into a queue no task waits on; receive: from it, not empty
//   queue wake    a send that wakes a task of higher priority: from the
//                 send to the woken task running
//   mutex         take and give, nobody else wants it
//   malloc, free  32 bytes from heap_4, and back
//   timer         a software timer due: from the tick to its callback
//                 running (the tick, a switch to the timer task, the call)
//
// make load APP=freertos_full (in 6.build).
//==========================================================================

#include "FreeRTOS.h"
#include "edusoc.h"
#include "edusoc_rtos.h"
#include "queue.h"
#include "semphr.h"
#include "task.h"
#include "timers.h"

#define STACK_WORDS 96u    // each task's stack
#define N_TIMES     8u     // each cost: the smallest of this many
#define RESUMED     1000u  // cycles: a gap this long, and the task was not running

static StackType_t  main_stack[STACK_WORDS], peer_stack[STACK_WORDS];
static StaticTask_t main_tcb, peer_tcb;
static TaskHandle_t main_task, peer_task;

static StaticQueue_t     queue_buf, mutex_buf;
static uint8_t           queue_store[4 * sizeof(uint32_t)];
static QueueHandle_t     queue;
static SemaphoreHandle_t mutex;
static StaticTimer_t     timer_buf;
static TimerHandle_t     timer;

static volatile uint32_t t_mark;    // cycles() just before the measured event
static volatile uint32_t n_yields;  // yields measured
static volatile uint32_t timer_cyc = ~0u, wake_cyc = ~0u, yield_cyc = ~0u;

static inline uint32_t min32(uint32_t a, uint32_t b) {
  return (a < b) ? a : b;
}

// the stack overflow check (configCHECK_FOR_STACK_OVERFLOW 2) calls this,
// at a switch, when a task wrote past its stack's end
void vApplicationStackOverflowHook(TaskHandle_t task, char *name) {
  (void)task;
  (void)name;
  __asm__ volatile("ebreak");
}

// The UART's interrupt: the kernel turns it on with the tick's. Nothing
// here reads the console, so take every byte, which clears the request,
// and drop it. The kernel's own handler would stop the CPU for good.
void freertos_risc_v_application_interrupt_handler(void) {
  while (uart_getc() >= 0) {
  }
}

// the tick, no switch: as in freertos.c, a task alone spins on cycles()
static uint32_t tick_cost(void) {
  uint32_t   prev = cycles(), shortest = ~0u, longest = 0;
  TickType_t end = xTaskGetTickCount() + 3;
  while (xTaskGetTickCount() < end) {
    uint32_t c = cycles(), gap = c - prev;
    prev     = c;
    shortest = min32(gap, shortest);
    longest  = (gap > longest) ? gap : longest;
  }
  return longest - shortest;
}

// a switch by taskYIELD(): as in freertos.c, both tasks at the same priority
static void yield_cost(void) {
  while (n_yields < N_TIMES) {
    t_mark = cycles();
    taskYIELD();
    uint32_t d = cycles() - t_mark;
    n_yields++;
    yield_cyc = min32(d, yield_cyc);
  }
}

// the timer's callback, in the timer task: since main's last mark
static void on_timer(TimerHandle_t t) {
  (void)t;
  timer_cyc = min32(cycles() - t_mark, timer_cyc);
}

// the peer: first a partner for the yields, then (at a higher priority)
// the queue's receiver
static void peer(void *arg) {
  (void)arg;
  uint32_t v;
  yield_cost();
  ulTaskNotifyTake(pdTRUE, portMAX_DELAY);  // main has raised our priority
  for (;;) {
    xQueueReceive(queue, &v, portMAX_DELAY);
    wake_cyc = min32(cycles() - t_mark, wake_cyc);
  }
}

static void measure(void *arg) {
  (void)arg;
  uint32_t v = 0, c0, send = ~0u, recv = ~0u, mtx = ~0u, alloc = ~0u, freed = ~0u;

  yield_cost();                 // the peer yields back until both have done N_TIMES
  vTaskDelay(2);                // the peer ends its yields and waits for its notification
  uint32_t tick = tick_cost();  // alone on the CPU

  // the queue, no task waiting: a send, then a receive
  for (uint32_t i = 0; i < N_TIMES; i++) {
    c0 = cycles();
    xQueueSend(queue, &v, 0);
    send = min32(cycles() - c0, send);
    c0   = cycles();
    xQueueReceive(queue, &v, 0);
    recv = min32(cycles() - c0, recv);
  }

  // the mutex, nobody else wants it: a take and a give
  for (uint32_t i = 0; i < N_TIMES; i++) {
    c0 = cycles();
    xSemaphoreTake(mutex, 0);
    xSemaphoreGive(mutex);
    mtx = min32(cycles() - c0, mtx);
  }

  // heap_4: 32 bytes, and back
  for (uint32_t i = 0; i < N_TIMES; i++) {
    c0      = cycles();
    void *p = pvPortMalloc(32);
    alloc   = min32(cycles() - c0, alloc);
    c0      = cycles();
    vPortFree(p);
    freed = min32(cycles() - c0, freed);
  }

  // the timer: main spins marking the time until the callback ran (4
  // times: 3 ticks each)
  for (uint32_t i = 0; i < 4; i++) {
    xTimerStart(timer, 0);
    TickType_t end = xTaskGetTickCount() + 3;
    while (xTaskGetTickCount() < end) {
      t_mark = cycles();
    }
  }

  // the queue's wake: the peer above us, waiting to receive
  vTaskPrioritySet(peer_task, 2);
  xTaskNotifyGive(peer_task);
  for (uint32_t i = 0; i < N_TIMES; i++) {
    t_mark = cycles();
    xQueueSend(queue, &i, 0);  // the peer runs before this returns
  }

  uart_puts("freertos_full: tick ");
  uart_putdec(tick);
  uart_puts(", yield ");
  uart_putdec(yield_cyc);
  uart_puts(", queue send ");
  uart_putdec(send);
  uart_puts(" receive ");
  uart_putdec(recv);
  uart_puts(" wake ");
  uart_putdec(wake_cyc);
  uart_putc('\n');
  uart_puts("freertos_full: mutex ");
  uart_putdec(mtx);
  uart_puts(", malloc ");
  uart_putdec(alloc);
  uart_puts(" free ");
  uart_putdec(freed);
  uart_puts(", timer ");
  uart_putdec(timer_cyc);
  uart_puts(" cycles\n");
  uart_puts("freertos_full: stacks used, in words: main ");
  uart_putdec(STACK_WORDS - uxTaskGetStackHighWaterMark(NULL));
  uart_puts(", peer ");
  uart_putdec(STACK_WORDS - uxTaskGetStackHighWaterMark(peer_task));
  uart_puts(", timer ");
  TaskHandle_t timer_task = xTimerGetTimerDaemonTaskHandle();
  uart_putdec(configTIMER_TASK_STACK_DEPTH - uxTaskGetStackHighWaterMark(timer_task));
  uart_puts(" of ");
  uart_putdec(STACK_WORDS);
  uart_puts(", ");
  uart_putdec(STACK_WORDS);
  uart_puts(", ");
  uart_putdec(configTIMER_TASK_STACK_DEPTH);
  uart_puts("; heap free ");
  uart_putdec(xPortGetFreeHeapSize());
  uart_puts(" of ");
  uart_putdec(configTOTAL_HEAP_SIZE);
  uart_putc('\n');

  // each measured, each less than a tick (108000 cycles)
  uint32_t big = tick | yield_cyc | send | recv | wake_cyc | mtx | alloc | freed | timer_cyc;
  int      ok  = (big < 65536) && tick && yield_cyc && send && recv && wake_cyc && mtx && alloc &&
           freed && timer_cyc;
  uart_puts(ok ? "freertos_full: pass\n" : "freertos_full: FAIL\n");
  uart_puts("freertos_full: done\n");
  for (;;) {
    ulTaskNotifyTake(pdTRUE, portMAX_DELAY);
  }
}

int main(void) {
  uart_puts("\nfreertos_full: FreeRTOS " tskKERNEL_VERSION_NUMBER ", the options' costs\n");

  rtos_start();

  queue     = xQueueCreateStatic(4, sizeof(uint32_t), queue_store, &queue_buf);
  mutex     = xSemaphoreCreateMutexStatic(&mutex_buf);
  timer     = xTimerCreateStatic("tmr", 1, pdFALSE, NULL, on_timer, &timer_buf);
  main_task = xTaskCreateStatic(measure, "meas", STACK_WORDS, NULL, 1, main_stack, &main_tcb);
  peer_task = xTaskCreateStatic(peer, "peer", STACK_WORDS, NULL, 1, peer_stack, &peer_tcb);

  vTaskStartScheduler();
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
