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
//   input  (priority 2)  the console, the buttons, the gamepad: each action
//                        to the game. Wakes on a byte from the UART (its
//                        interrupt) or on the next tick (1 ms)
//   sound  (priority 1)  samples into the I2S FIFO while it has room; and
//                        a new frame (csr.video.frame) to the game. Runs
//                        whenever the other two wait
//
// The game and its drawing (the video) are one task, not two: the drawing
// reads the field the game writes, and the superloop's order (draw, then
// step) stays, with no lock. The data between tasks: rings with one writer each, and a task
// notification to wake the reader.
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

// the stacks, in words: what each used in the bench (the whole game, to
// the first column cleared: game 88, input 68, sound 44), and 24 words
// more, rounded up to 8
#define GAME_WORDS  112u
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
static volatile uint32_t frame_t0;  // when the frame began: the gamepad's quiet time
static volatile uint32_t frame;     // the frame the game drew last

// the UART's interrupt: every byte into the ring, which clears the request;
// then wake input
void freertos_risc_v_application_interrupt_handler(void) {
  BaseType_t woken = pdFALSE;
  int        c;
  while ((c = uart_getc()) >= 0) {
    rx_ring[rx_wr % RX_N] = (uint8_t)c;
    rx_wr++;
  }
  vTaskNotifyGiveFromISR(input_task, &woken);
  portYIELD_FROM_ISR(woken);
}

// an input's action: to the game task (tetris.c acts on it at once)
static void input(int a) {
  if (a != A_NONE) {
    act_ring[act_wr % ACT_N] = (uint8_t)a;
    act_wr++;
    xTaskNotifyGive(game_task);
  }
}

static void input_loop(void *arg) {
  (void)arg;
  for (;;) {
    ulTaskNotifyTake(pdTRUE, 1);  // a byte, or the next tick
    while (rx_rd != rx_wr) {
      console_key(rx_ring[rx_rd % RX_N]);
      rx_rd++;
    }
    buttons_poll();
    pad_poll(frame_t0);
  }
}

// the stacks used, once a column has cleared (most of the game has run)
static void stacks_report(void) {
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
  uart_putc('\n');
}

static void game_loop(void *arg) {
  (void)arg;
  uint32_t lines_seen = 0;
  for (;;) {
    ulTaskNotifyTake(pdTRUE, portMAX_DELAY);  // an action, or a new frame
    while (act_rd != act_wr) {
      act(act_ring[act_rd % ACT_N]);
      act_rd++;
    }
    uint32_t f = CSR(csr.video.frame);
    if (f != frame) {
      frame    = f;
      frame_t0 = cycles();
      frame_new();
    }
    if (lines != lines_seen) {
      lines_seen = lines;
      stacks_report();
    }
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

int main(void) {
  rtos_start();
  tetris_init();
  frame      = CSR(csr.video.frame);
  game_task  = xTaskCreateStatic(game_loop, "game", GAME_WORDS, NULL, 3, game_stack, &game_tcb);
  input_task = xTaskCreateStatic(input_loop, "input", INPUT_WORDS, NULL, 2, input_stack,
                                 &input_tcb);
  sound_task = xTaskCreateStatic(sound_loop, "sound", SOUND_WORDS, NULL, 1, sound_stack,
                                 &sound_tcb);
  vTaskStartScheduler();
  idle_forever();
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
