// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 14, the I2S master, on the Tang Nano 20K. No CPU. A note out of the
//   board's speaker: a square wave, 48 214 samples a second, over I2S to
//   the MAX98357A amplifier.
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     S1, S2 -> button_press -> note, vol
//     tone_source -> FIFO -> i2s_master -> BCLK, LRCK, DIN -> MAX98357A
//
//   - S1: the next note, C4 to C5, then C4 again
//   - S2: louder, 4 steps of 6 dB, then the quietest again
//   - LED0..LED2: the note (0 C4 ... 7 C5), LED3..LED4: the loudness, a
//     lit LED is a 1; LED5: the FIFO ran empty once (a click)
//   - PA_EN (the amplifier's SD_MODE): high after the reset; high, the
//     MAX98357A plays the left channel
//==========================================================================

module lab_14
  import i2s_pkg::*;
  import lab_14_pkg::*;
#(
    parameter int BCLK_HALF = I2S_HALF,  // 35: BCLK 1.54 MHz, 48 214 Hz
    parameter int FIFO_AW   = 5,         // a FIFO of 32 samples, 0.66 ms
    parameter int TICK_CLKS = 540_000    // button samples: every 5 ms
) (
    input  logic       clk_27,    // 27 MHz oscillator
    input  logic       btn_s1,    // S1, S2: 1 while pressed
    input  logic       btn_s2,

    output logic       i2s_bclk,  // to the MAX98357A
    output logic       i2s_lrck,
    output logic       i2s_din,
    output logic       pa_en,

    output logic [5:0] led_n      // LED0..LED5: 0 lights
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
      .clk       (clk)
  );

  //--------------------------------------
  // S1 and S2: a tick every 5 ms for the debouncers, one pulse a press
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              tick;
  logic              s1_press;
  logic              s2_press;

  always_ff @(negedge srst_n or posedge clk) begin : _tick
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
  end : _tick

  button_press u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn_s1),
      .press  (s1_press)
  );

  button_press u_s2 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn_s2),
      .press  (s2_press)
  );

  //--------------------------------------
  // What to play: the note and the loudness, each a counter that wraps
  //--------------------------------------
  note_t note;
  vol_t  vol;

  always_ff @(negedge srst_n or posedge clk) begin : _knobs
    if (srst_n == 1'b0) begin
      note <= '0;
      vol  <= VOL_START;
    end
    else begin
      if (s1_press == 1'b1) begin
        note <= note + 1'b1;
      end
      if (s2_press == 1'b1) begin
        vol <= vol + 1'b1;
      end
    end
  end : _knobs

  //--------------------------------------
  // The sound: tone_source fills the FIFO, i2s_master empties it
  //--------------------------------------
  logic                wr;
  sample_t             wr_data;
  logic                full;
  logic    [FIFO_AW:0] level;
  logic                underrun;

  tone_source #(
      .AW       (FIFO_AW),
      .LOW      (2 ** (FIFO_AW - 1)),          // refill at half full
      .RATE_DHZ (rate_dhz(CLK_HZ, BCLK_HALF))
  ) u_tone (
      .clk     (clk),
      .srst_n  (srst_n),
      .note    (note),
      .vol     (vol),
      .level   (level),
      .full    (full),
      .wr      (wr),
      .wr_data (wr_data)
  );

  i2s_master #(
      .BCLK_HALF (BCLK_HALF),
      .AW        (FIFO_AW)
  ) u_i2s (
      .clk      (clk),
      .srst_n   (srst_n),
      .wr       (wr),
      .wr_data  (wr_data),
      .full     (full),
      .level    (level),
      .underrun (underrun),
      .bclk     (i2s_bclk),
      .lrck     (i2s_lrck),
      .sdata    (i2s_din)
  );

  //--------------------------------------
  // The amplifier on, and the LEDs, low lights: the note, the loudness,
  // a click heard
  //--------------------------------------
  logic clicked;

  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      pa_en   <= 1'b0;
      clicked <= 1'b0;
      led_n   <= '1;
    end
    else begin
      pa_en   <= 1'b1;
      clicked <= clicked | underrun;
      led_n   <= ~{clicked, vol, note};
    end
  end : _leds

endmodule : lab_14

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------
