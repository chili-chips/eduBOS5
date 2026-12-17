// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The synthesizer in eduSOC (csr.synth): lab 15's synth_voices, with
//   lab 16's noise, ring, sync and filter (synth_filter), behind
//   registers. The CPU writes a note's registers (step, shape, rise, fall,
//   length), then play with the voice's number: the voice takes them all
//   at once and plays the note to its end. The CPU's work is once a note,
//   not once a sample; the filter's register (filter) it may change at any
//   time, the filter takes it once a sample.
//
//   i2s_audio asks for a sample at each frame (tick); the voices make it
//   in about 100 clocks and hold it until the next frame, where i2s_audio
//   adds it to the FIFO's samples. ticks counts the frames: the program's
//   clock, in samples.
//==========================================================================

module synth_audio
  import csr_pkg::*;
  import synth_pkg::*;
(
    input  logic                   arst_n,
    input  logic                   clk,

    input  csr__out_t              from_csr,
    output csr__synth__in_t        to_csr,

    input  logic                   tick,      // i2s_audio: a frame starts
    output logic signed     [15:0] sample     // the voices' sum, for the next frame
);

  voice_cfg_t         cfg;
  filter_cfg_t        fcfg;
  logic               f_start;
  logic signed [15:0] f_x;
  logic               f_done;
  logic signed [15:0] f_y;
  logic               play;
  logic               stop;
  logic        [ 3:0] busy;
  logic        [31:0] ticks;

  // the registers, as a voice's note
  always_comb begin : _cfg
    cfg.pan               = '0;  // unused: the pan (ROTATE) is lab 15's
    cfg.step              = from_csr.synth.step.step.value;
    cfg.wave              = wave_t'(from_csr.synth.shape.wave.value);
    cfg.width             = from_csr.synth.shape.width.value;
    cfg.level             = from_csr.synth.shape.loudness.value;
    cfg.ring              = from_csr.synth.shape.ring.value;
    cfg.sync              = from_csr.synth.shape.sync.value;
    cfg.filt              = from_csr.synth.shape.filt.value;
    cfg.env.attack_step   = from_csr.synth.rise.attack.value;
    cfg.env.decay_step    = from_csr.synth.rise.decay.value;
    cfg.env.sustain_level = from_csr.synth.fall.sustain.value;
    cfg.env.release_step  = from_csr.synth.fall.release_step.value;
    cfg.env.length        = from_csr.synth.length.samples.value;
    fcfg.cutoff           = from_csr.synth.filter.cutoff.value;
    fcfg.damping          = from_csr.synth.filter.damping.value;
    fcfg.mode             = filter_mode_t'(from_csr.synth.filter.mode.value);
  end : _cfg

  assign play = from_csr.synth.play_trigger.write.value & ~from_csr.synth.play.stop.value;
  assign stop = from_csr.synth.play_trigger.write.value & from_csr.synth.play.stop.value;

  // eduSOC keeps the table's sine: the pipelined CORDIC (2600 LUTs and ALUs)
  // cost the SoC its 108 MHz, for the same sound (lab 15)
  synth_voices #(
      .CORDIC      (CORDIC_NONE),
      .SUBTRACTIVE (1'b1)
  ) u_voices (
      .clk      (clk),
      .srst_n   (arst_n),
      .play     (play),
      .stop     (stop),
      .voice    (from_csr.synth.play.voice.value),
      .cfg      (cfg),
      .busy     (busy),
      .f_start  (f_start),
      .f_x      (f_x),
      .f_done   (f_done),
      .f_y      (f_y),
      .tick     (tick),
      .idle     (  /*LINT:OK*/),                    // a frame is far longer than a sample's work
      .done     (  /*LINT:OK*/),                    // the sample waits for the next frame
      .sample   (sample),
      .sample_r (  /*LINT:OK*/)                     // mono: the same as sample
  );

  synth_filter u_filter (
      .clk    (clk),
      .srst_n (arst_n),
      .start  (f_start),
      .x      (f_x),
      .cfg    (fcfg),
      .done   (f_done),
      .y      (f_y)
  );

  always_ff @(negedge arst_n or posedge clk) begin : _ticks
    if (arst_n == 1'b0) begin
      ticks <= '0;
    end
    else if (tick == 1'b1) begin
      ticks <= ticks + 32'd1;
    end
  end : _ticks

  always_comb begin : _to_csr
    to_csr.status.busy.next   = busy;
    to_csr.ticks.samples.next = ticks;
  end : _to_csr

endmodule : synth_audio

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
