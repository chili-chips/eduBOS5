///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Description:
//  GPIO lab 2, blinker buster: lab 1's blinker, paced by the counter's top
//  bit instead of the all-ones strobe, on the Tang Nano 20K.
//
//   - S1: reset (also at power-up: Gowin loads every flop with its reset
//     value when the FPGA is configured)
//   - S2 let go: all six LEDs toggle at once; S2 held: a thermometer
//   - a step each time the top bit of the counter rises, every
//     2**CNT_WIDTH clocks: 0.31 s at 27 MHz
///////////////////////////////////////////////////////////////////////////////

module lab_2 #(
    parameter int CNT_WIDTH    = 23,   // a step every 2**CNT_WIDTH clocks (bench: 4)
    // How the top bit paces the LEDs.
    // 0: a clock enable. An edge detector turns the bit's rise into a
    //    one-clock step, and the LEDs stay on the 27 MHz clock.
    // 1: the crude way: the top bit is the LEDs' clock.
    // Pros of 1: no edge detector. Cons: a clock made by logic: it comes
    // late and skewed, it runs on general routing, not the clock network,
    // and it makes a second clock domain the timing tools don't check.
    // Keep 0; build 1 once and read Gowin's warnings.
    parameter bit CLK_FROM_CNT = 1'b0
) (
    input  logic       clk_27,    // 27 MHz oscillator
    input  logic       rst_btn,   // S1: 1 while pressed. Reset
    input  logic       mode_btn,  // S2: 1 while pressed. THERMOMETER
    output logic [5:0] led_n      // LED0..LED5: 0 lights
);

  //--------------------------------------
  // Reset: S1 sets it at once; it ends 2 clocks after S1 is let go
  //--------------------------------------
  logic [1:0] rst_q;
  logic       srst;

  always_ff @(posedge clk_27 or posedge rst_btn) begin : _rst_sync
    if (rst_btn == 1'b1) begin
      rst_q <= '1;
    end
    else begin
      rst_q <= {rst_q[0], 1'b0};
    end
  end : _rst_sync

  assign srst = rst_q[1];

  //--------------------------------------
  // S2 through two flops: it changes whenever it likes, not on our clock
  //--------------------------------------
  logic [1:0] mode_sync;

  always_ff @(posedge clk_27) begin : _mode_sync
    if (srst == 1'b1) begin
      mode_sync <= '0;
    end
    else begin
      mode_sync <= {mode_sync[0], mode_btn};
    end
  end : _mode_sync

  //--------------------------------------
  // The counter, of our own type: a cast to it needs no bit count
  //--------------------------------------
  typedef logic [CNT_WIDTH-1:0] cnt_t;
  cnt_t cnt;

  always_ff @(posedge clk_27) begin : _cnt
    if (srst == 1'b1) begin
      cnt <= '0;
    end
    else begin
      cnt <= cnt + cnt_t'(1);  // the sum has cnt_t's width: the carry out is lost
    end
  end : _cnt

  //--------------------------------------
  // The LEDs' step, on each rise of the counter's top bit
  //--------------------------------------
  logic [5:0] leds;  // 1 lights

  if (CLK_FROM_CNT == 1'b0) begin : g_enable
    logic top_q;  // the top bit, a clock ago
    logic step;  // the top bit rose: one clock high

    assign step = cnt[CNT_WIDTH-1] & ~top_q;

    always_ff @(posedge clk_27) begin : _leds
      if (srst == 1'b1) begin
        top_q <= 1'b0;
        leds  <= '0;
      end
      else begin
        top_q <= cnt[CNT_WIDTH-1];
        if (step == 1'b1) begin
          if (mode_sync[1] == 1'b0) begin
            leds <= ~leds;  // TOGGLE: all at once
          end
          else begin
            leds <= {leds[4:0], ~leds[5]};  // THERMOMETER: a shift register
          end
        end
      end
    end : _leds
  end : g_enable

  else begin : g_clk_from_cnt
    always_ff @(posedge cnt[CNT_WIDTH-1] or posedge srst) begin : _leds
      if (srst == 1'b1) begin
        leds <= '0;
      end
      else if (mode_sync[1] == 1'b0) begin
        leds <= ~leds;  // TOGGLE: all at once
      end
      else begin
        leds <= {leds[4:0], ~leds[5]};  // THERMOMETER: a shift register
      end
    end : _leds
  end : g_clk_from_cnt

  //--------------------------------------
  // LEDs: a flop at each pin, 0 lights
  //--------------------------------------
  always_ff @(posedge clk_27) begin : _led_n
    if (srst == 1'b1) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~leds;
    end
  end : _led_n

endmodule : lab_2

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/08/23 TI: initial creation
 2026/12/11   : Tang Nano 20K; S1 and S2 high while pressed, synchronized;
                CNT_WIDTH parameter for the SIM_ONLY macro; the top bit as a
                clock enable (CLK_FROM_CNT = 0), the clock of old as an
                option; LEDs at the pins
*/
