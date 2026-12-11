// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 3, LED patterns and buttons: the types the blocks share.
//   leds_t has one bit per LED, 1 = lit (the pins are the other way: low
//   lights). The two FSMs step through their enum in order, and wrap.
//==========================================================================

package lab_3_pkg;

  localparam int N_LEDS = 6;  // LED0..LED5 of the Tang Nano 20K

  typedef logic [N_LEDS-1:0] leds_t;  // bit i: LEDi, 1 = lit

  // the pattern FSM: S1 moves it on
  typedef enum logic [1:0] {
    P_ONE    = 2'd0,  // moving one
    P_ZERO   = 2'd1,  // moving zero
    P_THERMO = 2'd2,  // thermometer
    P_BANG   = 2'd3   // Bang
  } pattern_e;

  // the speed FSM: S2 moves it on
  typedef enum logic [1:0] {
    S_SLOW   = 2'd0,  // a step every 64 ticks
    S_MEDIUM = 2'd1,  // 32
    S_FAST   = 2'd2,  // 16
    S_TURBO  = 2'd3   // 8
  } speed_e;

  localparam int STEP_W = 6;  // the step counter counts ticks: up to 64

endpackage : lab_3_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: GPIO lab 3: LED patterns and buttons
// -----------------------------------------------------------------------------
