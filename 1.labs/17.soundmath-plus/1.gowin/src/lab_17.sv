// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 17, soundmath-plus, on the Tang Nano 20K: additive synthesis.
//   Up to 32 sines, each its own pitch, loudness and envelope, added into
//   one sample and sent over lab 14's I2S master to the MAX98357A. A
//   player stands in for the CPU: it sets the partials of a preset and
//   plays the tune.
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     S1, S2 -> button_press -> the preset, the percussion
//     drawbar_player -> synth_additive -> FIFO -> i2s_master
//
//   - S1: the next preset: three drawbar settings, a square and a saw
//     from their harmonics, each next to lab 15's, a plucked string, a bell
//   - S2: Hammond's percussion: a struck 2 2/3' partial with each note
//   - LED0..LED3: the preset's number, LED4: the percussion, LED5: the
//     FIFO ran empty once (a click); a lit LED is a 1
//==========================================================================

module lab_17
  import synth_pkg::*;
  import lab_17_pkg::*;
#(
    parameter int UNIT_SAMPLES = UNIT,    // a unit of the tune: 163 ms
    parameter int FIFO_AW      = 5,       // a FIFO of 32 samples, 1.3 ms
    parameter int TICK_CLKS    = 540_000  // button samples: every 5 ms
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
  // The knobs: the preset (S1) and the percussion (S2)
  //--------------------------------------
  preset_t preset;
  logic    perc;

  always_ff @(negedge srst_n or posedge clk) begin : _knobs
    if (srst_n == 1'b0) begin
      preset <= PRE_JAZZ;
      perc   <= 1'b0;
    end
    else begin
      if (s1_press == 1'b1) begin
        preset <= (preset == preset_t'(PRESETS - 1)) ? PRE_JAZZ : preset_t'(preset + 4'd1);
      end
      if (s2_press == 1'b1) begin
        perc <= ~perc;
      end
    end
  end : _knobs

  //--------------------------------------
  // The player and the partials
  //--------------------------------------
  logic                ready;
  logic                set;
  part_t               part;
  partial_cfg_t        pcfg;
  logic                play;
  logic         [31:0] step;
  logic         [23:0] length;
  logic                tick;
  logic                idle;
  logic                done;
  logic signed  [15:0] sample;

  drawbar_player #(
      .UNIT_SAMPLES (UNIT_SAMPLES)
  ) u_player (
      .clk         (clk),
      .srst_n      (srst_n),
      .preset      (preset),
      .perc        (perc),
      .sample_done (done),
      .ready       (ready),
      .set         (set),
      .part        (part),
      .pcfg        (pcfg),
      .play        (play),
      .step        (step),
      .length      (length)
  );

  // one note at a time: voice 0
  synth_additive u_synth (
      .clk    (clk),
      .srst_n (srst_n),
      .set    (set),
      .part   (part),
      .pcfg   (pcfg),
      .play   (play),
      .stop   (1'b0),
      .voice  ('0),
      .step   (step),
      .length (length),
      .busy   (  /*LINT:OK*/),  // the player counts the notes
      .tick   (tick),
      .idle   (idle),
      .done   (done),
      .sample (sample)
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
      led_n   <= ~{clicked, perc, preset};
    end
  end : _leds

endmodule : lab_17

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 17: soundmath-plus
// -----------------------------------------------------------------------------
