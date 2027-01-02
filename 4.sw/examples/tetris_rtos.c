// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// TetriSaraj on FreeRTOS (1.labs/09.TetriSaraj-RTOS): the game of lab 8
// (tetris_game.h, the same code as tetris.c runs), as three tasks in place
// of the superloop:
//
//   game   (priority 3)  at a new frame: draw what changed, then the
//                        game's step; and each action, at once. Wakes on
//                        an action or a new frame. The highest: the drawing
//                        must end in the vertical blank
//   input  (priority 2)  the console, the rocker, the gamepad, the volume
//                        buttons: each action to the game. Wakes on a byte
//                        from the UART (its interrupt) or on the next tick
//                        (1 ms)
//   sound  (priority 1)  samples into the I2S FIFO while it has room; and
//                        a new frame (csr.video.frame) to the game. Runs
//                        whenever the other two wait
//
// The game and its drawing (the video) are one task, not two: the drawing
// reads the field the game writes, and the superloop's order (draw, then
// step) stays, with no lock. The data between tasks: rings with one writer
// each, and a task notification to wake the reader.
//
// make load APP=tetris_rtos (in 6.build).
//==========================================================================

#include "FreeRTOS.h"
#include "task.h"
#include "edusoc.h"
#include "edusoc_rtos.h"
#include "audio.h"
#include "gamepad.h"
#include "video.h"
#include "tetris_game.h"

// The stacks, in words. Each is the larger of two counts, rounded up to 8.
// Worst case: the deepest call path (gcc -fcallgraph-info=su), plus the 31
// words an interrupt saves on the task's stack:
//   game 84 + 31 = 115, input 40 + 31 = 71, sound 12 + 31 = 43
// Measured: the high-water mark of the bench's whole game, plus 24 words:
//   game 86 + 24 = 110, input 66 + 24 = 90, sound 46 + 24 = 70
// The game's worst path is a game over (lock, spawn, draw_word): the bench
// never runs it.
#define GAME_WORDS  120u
#define INPUT_WORDS 96u
#define SOUND_WORDS 72u

static StackType_t  game_stack[GAME_WORDS], input_stack[INPUT_WORDS], sound_stack[SOUND_WORDS];
static StaticTask_t game_tcb, input_tcb, sound_tcb;
static TaskHandle_t game_task, input_task, sound_task;

// a ring: the writer fills slot wr % N, then counts it; the reader empties
// slot rd % N. One writer and one reader each, so no lock
#define RX_N  32u  // the console's bytes, from the UART's interrupt to input
#define ACT_N 8u   // the actions, from input to game

static volatile uint8_t  rx_ring[RX_N], act_ring[ACT_N];
static volatile uint32_t rx_wr, rx_rd, act_wr, act_rd;
static volatile uint32_t rx_drops;  // bytes that found the ring full

// the UART's interrupt: every byte into the ring, which clears the request;
// then wake input. A full ring drops the new byte and counts it
void freertos_risc_v_application_interrupt_handler(void) {
  BaseType_t woken = pdFALSE;
  int        c;
  while ((c = uart_getc()) >= 0) {
    if (rx_wr - rx_rd >= RX_N) {
      rx_drops++;
      continue;
    }
    rx_ring[rx_wr % RX_N] = (uint8_t)c;
    rx_wr++;
  }
  vTaskNotifyGiveFromISR(input_task, &woken);
  portYIELD_FROM_ISR(woken);
}

// an input's action: to the game task (tetris.c acts on it at once). A full
// ring drops it, as the UART's does a byte
static void input(int a) {
  if (a != A_NONE) {
    if (act_wr - act_rd >= ACT_N) {
      return;
    }
    act_ring[act_wr % ACT_N] = (uint8_t)a;
    act_wr++;
    xTaskNotifyGive(game_task);
  }
}

// each byte the interrupt has put in the ring
static void console_drain(void) {
  while (rx_rd != rx_wr) {
    console_key(rx_ring[rx_rd % RX_N]);
    rx_rd++;
  }
}

static void input_loop(void *arg) {
  (void)arg;
  for (;;) {
    ulTaskNotifyTake(pdTRUE, 1);  // a byte, or the next tick
    console_drain();
    buttons_poll();
    pad_poll();
  }
}

// each action the input task has put in the ring
static void actions_run(void) {
  while (act_rd != act_wr) {
    act(act_ring[act_rd % ACT_N]);
    act_rd++;
  }
}

// the stacks used, each time a column has cleared (most of the game has run)
static void stacks_report(void) {
  static uint32_t lines_seen;
  if (game.lines == lines_seen) {
    return;
  }
  lines_seen = game.lines;
  uart_puts("tetris_rtos: stacks used, in words: game ");
  uart_putdec(GAME_WORDS - uxTaskGetStackHighWaterMark(game_task));
  uart_puts(", input ");
  uart_putdec(INPUT_WORDS - uxTaskGetStackHighWaterMark(input_task));
  uart_puts(", sound ");
  uart_putdec(SOUND_WORDS - uxTaskGetStackHighWaterMark(sound_task));
  uart_puts(", idle ");
  uart_putdec(configMINIMAL_STACK_SIZE - uxTaskGetStackHighWaterMark(xTaskGetIdleTaskHandle()));
  uart_puts("; interrupts and main ");
  uart_putdec(irq_stack_used());
  uart_puts("; console bytes dropped ");
  uart_putdec(rx_drops);
  uart_putc('\n');
}

static void game_loop(void *arg) {
  (void)arg;
  for (;;) {
    ulTaskNotifyTake(pdTRUE, portMAX_DELAY);  // an action, or a new frame
    actions_run();
    frame_poll();  // a new frame: draw, then the game's step
    stacks_report();
  }
}

static void sound_loop(void *arg) {
  (void)arg;
  for (;;) {
    if (CSR(csr.video.frame) != frame) {
      xTaskNotifyGive(game_task);
    }
    sound_feed();
  }
}

// the three tasks, their stacks and control blocks static
static void tasks_create(void) {
  game_task  = xTaskCreateStatic(game_loop, "game", GAME_WORDS, NULL, 3, game_stack, &game_tcb);
  input_task = xTaskCreateStatic(input_loop, "input", INPUT_WORDS, NULL, 2, input_stack,
                                 &input_tcb);
  sound_task = xTaskCreateStatic(sound_loop, "sound", SOUND_WORDS, NULL, 1, sound_stack,
                                 &sound_tcb);
}

int main(void) {
  rtos_start();   // the trap handler; the stack's fill pattern
  tetris_init();  // the screen, the sound, the title
  tasks_create();
  vTaskStartScheduler();
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
