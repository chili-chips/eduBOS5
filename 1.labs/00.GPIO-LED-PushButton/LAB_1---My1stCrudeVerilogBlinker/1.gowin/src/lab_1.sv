///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Description:
//  GPIO lab 1: an LED blinker with two modes, TOGGLE and THERMOMETER, on the
//  Tang Nano 20K. Lab 0 took it through the tools; this lab reads it.
//
//   - S1: reset. Gowin also loads every flop with its reset value when the
//     FPGA is configured, so the reset runs at power-up too
//   - S2 let go: all six LEDs toggle at once, every 0.31 s
//   - S2 held: a thermometer, the LEDs fill up, then empty
///////////////////////////////////////////////////////////////////////////////

module lab_1 #(
    parameter int CNT_BITS = 23  // a step every 2**CNT_BITS clocks: 0.31 s at 27 MHz (bench: 4)
) (
    input  logic       clk_27,    // 27 MHz oscillator
    input  logic       rst_btn,   // S1: 1 while pressed. Reset
    input  logic       mode_btn,  // S2: 1 while pressed. THERMOMETER
    output logic [5:0] led_n      // LED0..LED5: 0 lights
);

  //--------------------------------------
  // Reset: S1 sets it at once, without a clock; it ends 2 clocks after S1
  // is let go, on the clock. Every flop below takes it asynchronously
  //--------------------------------------
  logic srst_n_pipe;  // the first of the 2 flops
  logic srst_n;  // 0: reset

  always_ff @(posedge rst_btn or posedge clk_27) begin : _rst_sync
    if (rst_btn == 1'b1) begin
      srst_n_pipe <= 1'b0;
      srst_n      <= 1'b0;
    end
    else begin
      srst_n_pipe <= 1'b1;
      srst_n      <= srst_n_pipe;
    end
  end : _rst_sync

  //--------------------------------------
  // S2 through two flops: it changes whenever it likes, not on our clock
  //--------------------------------------
  logic [1:0] mode_sync;

  always_ff @(negedge srst_n or posedge clk_27) begin : _mode_sync
    if (srst_n == 1'b0) begin
      mode_sync <= '0;
    end
    else begin
      mode_sync <= {mode_sync[0], mode_btn};
    end
  end : _mode_sync

  //--------------------------------------
  // The counter, and a step while it is all 1s
  //--------------------------------------
  logic [CNT_BITS-1:0] cnt;
  logic                strobe;  // a flop: 1 while cnt is all 1s
  logic [         5:0] leds;  // 1 lights

  always_ff @(negedge srst_n or posedge clk_27) begin : _blink
    if (srst_n == 1'b0) begin
      cnt    <= '0;
      strobe <= 1'b0;
      leds   <= '0;
    end
    else begin
      cnt    <= cnt + 1'b1;
      strobe <= &cnt[CNT_BITS-1:1] & ~cnt[0];  // 1...10: all 1s next clock

      if (strobe == 1'b1) begin
        if (mode_sync[1] == 1'b0) begin
          leds <= ~leds;  // TOGGLE: all at once
        end
        else begin
          leds <= {leds[4:0], ~leds[5]};  // THERMOMETER: fill up, then empty
        end
      end
    end
  end : _blink

  //--------------------------------------
  // LEDs: a flop at each pin, 0 lights
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk_27) begin : _led_n
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~leds;
    end
  end : _led_n

endmodule : lab_1

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/07/22 JI: initial creation
 2022/09/02 TI: edit
 2026/12/11   : Tang Nano 20K; S1 and S2 high while pressed, synchronized;
                CNT_BITS parameter (the bench: 4); LEDs at the pins
 2026/12/21   : one reset style: srst_n, active low, asynchronous in every
                flop; released on the clock by the synchronizer
*/
