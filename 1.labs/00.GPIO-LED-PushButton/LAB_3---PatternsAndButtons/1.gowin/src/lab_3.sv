// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 3, LED patterns and buttons, on the Tang Nano 20K. No CPU.
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     clock divider: tick, one clock every TICK_CLKS clocks (5 ms)
//     S1 -> button_press -> next pattern \
//                                         led_patterns -> LED0..LED5
//     S2 -> button_press -> next speed   /
//
//   - S1: the next pattern (moving one, moving zero, thermometer, Bang)
//   - S2: the next speed (a step every 320, 160, 80, 40 ms)
//==========================================================================

module lab_3
  import lab_3_pkg::*;
#(
    parameter int TICK_CLKS = 540_000,  // clocks per tick: 5 ms at 108 MHz (bench: fewer)
    parameter bit DEBOUNCE  = 1'b1      // 0: no debouncer (button_press says why not)
) (
    input  logic       clk_27,  // 27 MHz oscillator
    input  logic [1:0] btn,     // S1 (btn[0]), S2 (btn[1]): 1 while pressed
    output logic [5:0] led_n    // LED0..LED5: 0 lights
);

  localparam int TICK_W = $clog2(TICK_CLKS);

  //--------------------------------------
  // Clock and reset: 27 MHz x 4. The reset holds until the PLL locks
  //--------------------------------------
  logic clk;
  logic srst_n;

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk_108   (clk)
  );

  //--------------------------------------
  // Clock divider: a one-clock tick every TICK_CLKS clocks
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              tick;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      tick_cnt <= '0;
      tick     <= 1'b0;
    end
    else begin
      tick <= (tick_cnt == TICK_W'(TICK_CLKS - 1));
      if (tick_cnt == TICK_W'(TICK_CLKS - 1)) begin
        tick_cnt <= '0;
      end
      else begin
        tick_cnt <= tick_cnt + 1'b1;
      end
    end
  end

  //--------------------------------------
  // The buttons: one pulse per press
  //--------------------------------------
  logic next_pattern;
  logic next_speed;

  button_press #(
      .DEBOUNCE (DEBOUNCE)
  ) u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn[0]),
      .press  (next_pattern)
  );

  button_press #(
      .DEBOUNCE (DEBOUNCE)
  ) u_s2 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn[1]),
      .press  (next_speed)
  );

  //--------------------------------------
  // The patterns, and the LED pins (low lights)
  //--------------------------------------
  leds_t leds;

  led_patterns u_patterns (
      .clk          (clk),
      .srst_n       (srst_n),
      .tick         (tick),
      .next_pattern (next_pattern),
      .next_speed   (next_speed),
      .leds         (leds)
  );

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~leds;
    end
  end

endmodule : lab_3

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: GPIO lab 3: LED patterns and buttons
// -----------------------------------------------------------------------------
