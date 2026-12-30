// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 15, soundbeeps, on the Tang Nano 20K: a first synthesizer. Four
//   voices, each an oscillator, a waveform, an ADSR envelope and a pan,
//   mixed in stereo and sent over lab 14's I2S master to the MAX98357A
//   amplifier (it plays the left channel). A tune player
//   stands in for the CPU: it says which note, how loud, and for how long.
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     S1, S2 -> button_press -> wave, organ
//     tune_player -> synth_voices -> FIFO -> i2s_master -> MAX98357A
//
//   - S1: the next waveform: sine (table) at power-up, sine (CORDIC:
//     cordic_rotate, the envelope in its start vector, AM with no
//     multiplier), square, saw, triangle, pulse, then the table's sine again
//   - S2: the envelope: a pluck or an organ
//   - LED0..LED2: the waveform, LED3: organ, LED4: a voice sounds, LED5:
//     the FIFO ran empty once (a click); a lit LED is a 1
//==========================================================================

module lab_15
  import synth_pkg::*;
  import lab_15_pkg::*;
#(
    parameter int      UNIT_SAMPLES = UNIT,           // a unit of the tune: 163 ms
    parameter int      FIFO_AW      = 5,              // a FIFO of 32 samples, 1.3 ms
    parameter int      TICK_CLKS    = 540_000,        // button samples: every 5 ms

    // the CORDIC, and whether it is cordic_rotate (AM, each voice panned):
    // lab 15's steps fix these in their own tops (LAB_1, LAB_2, LAB_4)
    parameter cordic_t CORDIC       = CORDIC_ROLLED,  // a sine every 17 clocks
    parameter bit      ROTATE       = 1'b1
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
  // The sound's knobs: the waveform (S1) and the envelope (S2)
  //--------------------------------------
  wave_t wave;
  logic  organ;

  always_ff @(negedge srst_n or posedge clk) begin : _knobs
    if (srst_n == 1'b0) begin
      wave  <= WAVE_SINE;
      organ <= 1'b0;
    end
    else begin
      if (s1_press == 1'b1) begin
        wave <= (wave == WAVE_CORDIC) ? WAVE_SQUARE : wave_t'(wave + 3'd1);  // 5 -> 0
      end
      if (s2_press == 1'b1) begin
        organ <= ~organ;
      end
    end
  end : _knobs

  //--------------------------------------
  // The tune player, the voices
  //--------------------------------------
  logic                     ready;
  logic                     play;
  logic        [    VW-1:0] voice;
  voice_cfg_t               cfg;
  logic        [VOICES-1:0] busy;
  logic                     tick;
  logic                     idle;
  logic                     done;
  logic signed [      15:0] sample;  // left
  logic signed [      15:0] sample_r;  // right

  tune_player #(
      .UNIT_SAMPLES (UNIT_SAMPLES)
  ) u_player (
      .clk         (clk),
      .srst_n      (srst_n),
      .wave        (wave),
      .organ       (organ),
      .sample_done (done),
      .ready       (ready),
      .play        (play),
      .voice       (voice),
      .cfg         (cfg)
  );

  synth_voices #(
      .CORDIC (CORDIC),
      .ROTATE (ROTATE)
  ) u_synth (
      .clk      (clk),
      .srst_n   (srst_n),
      .play     (play),
      .stop     (1'b0),
      .voice    (voice),
      .cfg      (cfg),
      .busy     (busy),
      .f_start  (  /*LINT:OK*/),  // no filter: lab 16's
      .f_x      (  /*LINT:OK*/),
      .f_done   (1'b1),
      .f_y      ('0),
      .tick     (tick),
      .idle     (idle),
      .done     (done),
      .sample   (sample),
      .sample_r (sample_r)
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
      .wr_data  ({sample, sample_r}),  // left, right
      .full     (  /*LINT:OK*/),       // the feed watches the level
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
      led_n   <= ~{clicked, |busy, organ, wave};
    end
  end : _leds

endmodule : lab_15

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 15: soundbeeps
// -----------------------------------------------------------------------------
