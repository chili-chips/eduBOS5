// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 16, soundmath-minus, on the Tang Nano 20K: subtractive synthesis.
//   Lab 15's four voices, plus noise, one voice steering the next (ring
//   modulation, hard sync) and a filter; mixed and sent over lab 14's I2S
//   master to the MAX98357A amplifier. A player stands in for the CPU: it
//   plays the tune with a swept filter, then four bars SID style.
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     S1, S2 -> button_press -> the filter's mode and resonance
//     sid_player -> synth_voices <-> synth_filter -> FIFO -> i2s_master
//
//   - S1: the filter's next mode: low-pass at power-up, band-pass,
//     high-pass, notch, the one-pole low-pass, then low-pass again
//   - S2: the resonance: soft (Q 1.4) or a peak (Q 8)
//   - LED0..LED3: the mode's bits (high, band, low, one-pole), LED4: the
//     peak, LED5: the FIFO ran empty once (a click); a lit LED is a 1
//==========================================================================

module lab_16
  import synth_pkg::*;
  import lab_16_pkg::*;
#(
    parameter int UNIT_SAMPLES = UNIT,     // a unit of the tune: 163 ms
    parameter int FIFO_AW      = 5,        // a FIFO of 32 samples, 1.3 ms
    parameter int TICK_CLKS    = 540_000,  // button samples: every 5 ms
    parameter bit ENV_PIPE     = 1'b0      // the bonus: lab_16_bonus sets it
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
  logic              btn_tick;
  logic              s1_press;
  logic              s2_press;

  always_ff @(negedge srst_n or posedge clk) begin : _tick
    if (srst_n == 1'b0) begin
      tick_cnt <= '0;
      btn_tick <= 1'b0;
    end
    else begin
      btn_tick <= (tick_cnt == TICK_W'(TICK_CLKS - 1));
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
      .tick   (btn_tick),
      .btn    (btn_s1),
      .press  (s1_press)
  );

  button_press u_s2 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (btn_tick),
      .btn    (btn_s2),
      .press  (s2_press)
  );

  //--------------------------------------
  // The filter's knobs: the mode (S1) and the resonance (S2)
  //--------------------------------------
  logic [2:0] mode;
  logic       peak;

  always_ff @(negedge srst_n or posedge clk) begin : _knobs
    if (srst_n == 1'b0) begin
      mode <= '0;
      peak <= 1'b0;
    end
    else begin
      if (s1_press == 1'b1) begin
        mode <= (mode == 3'(MODES - 1)) ? '0 : mode + 3'd1;
      end
      if (s2_press == 1'b1) begin
        peak <= ~peak;
      end
    end
  end : _knobs

  //--------------------------------------
  // The player, the voices, the filter
  //--------------------------------------
  logic                 ready;
  logic                 play;
  logic        [VW-1:0] voice;
  voice_cfg_t           cfg;
  logic        [  15:0] cutoff;
  filter_cfg_t          fcfg;
  logic                 tick;
  logic                 idle;
  logic                 done;
  logic signed [  15:0] sample;
  logic                 f_start;
  logic signed [  15:0] f_x;
  logic                 f_done;
  logic signed [  15:0] f_y;

  sid_player #(
      .UNIT_SAMPLES (UNIT_SAMPLES)
  ) u_player (
      .clk         (clk),
      .srst_n      (srst_n),
      .sample_done (done),
      .ready       (ready),
      .play        (play),
      .voice       (voice),
      .cfg         (cfg),
      .cutoff      (cutoff)
  );

  always_comb begin : _fcfg
    fcfg.cutoff  = cutoff;
    fcfg.damping = peak ? DAMP_PEAK : DAMP_SOFT;
    fcfg.mode    = mode_of(mode);
  end : _fcfg

  // lab 16 plays no sine: the table, without CORDIC
  synth_voices #(
      .CORDIC      (CORDIC_NONE),
      .SUBTRACTIVE (1'b1),
      .ENV_PIPE    (ENV_PIPE)
  ) u_synth (
      .clk      (clk),
      .srst_n   (srst_n),
      .play     (play),
      .stop     (1'b0),
      .voice    (voice),
      .cfg      (cfg),
      .busy     (  /*LINT:OK*/),  // the LEDs show the filter
      .f_start  (f_start),
      .f_x      (f_x),
      .f_done   (f_done),
      .f_y      (f_y),
      .tick     (tick),
      .idle     (idle),
      .done     (done),
      .sample   (sample),
      .sample_r (  /*LINT:OK*/)   // mono: the same as sample
  );

  synth_filter u_filter (
      .clk    (clk),
      .srst_n (srst_n),
      .start  (f_start),
      .x      (f_x),
      .cfg    (fcfg),
      .done   (f_done),
      .y      (f_y)
  );

  //--------------------------------------
  // Keep the FIFO full: a sample at a time, while there is room for it
  // and the player is between notes
  //--------------------------------------
  logic             inflight;  // a sample is being made
  logic [FIFO_AW:0] level;
  logic             underrun;

  always_ff @(negedge srst_n or posedge clk) begin : _feed
    if (srst_n == 1'b0) begin
      tick     <= 1'b0;
      inflight <= 1'b0;
    end
    else begin
      tick <= 1'b0;
      if ((inflight == 1'b0) && (idle == 1'b1) && (ready == 1'b1) &&
          (level < (FIFO_AW + 1)'(2 ** FIFO_AW - 1))) begin
        tick     <= 1'b1;
        inflight <= 1'b1;
      end
      if (done == 1'b1) begin
        inflight <= 1'b0;
      end
    end
  end : _feed

  i2s_master #(
      .BCLK_HALF (BCLK_HALF),
      .AW        (FIFO_AW)
  ) u_i2s (
      .clk      (clk),
      .srst_n   (srst_n),
      .wr       (done),
      .wr_data  ({sample, sample}),
      .full     (  /*LINT:OK*/),     // the feed watches the level
      .level    (level),
      .underrun (underrun),
      .bclk     (i2s_bclk),
      .lrck     (i2s_lrck),
      .sdata    (i2s_din)
  );

  //--------------------------------------
  // The amplifier on, and the LEDs, low lights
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
      led_n   <= ~{clicked, peak, fcfg.mode};
    end
  end : _leds

endmodule : lab_16

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 16: soundmath-minus
// -----------------------------------------------------------------------------
