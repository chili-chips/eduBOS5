// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The synthesizer in eduSOC (csr.synth): lab 15's synth_voices behind
//   registers. The CPU writes a note's registers (step, shape, rise, fall,
//   length), then play with the voice's number: the voice takes them all
//   at once and plays the note to its end. The CPU's work is once a note,
//   not once a sample.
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

  voice_cfg_t        cfg;
  logic              play;
  logic              stop;
  logic       [ 3:0] busy;
  logic       [31:0] ticks;

  // the registers, as a voice's note
  always_comb begin : _cfg
    cfg.step              = from_csr.synth.step.step.value;
    cfg.wave              = wave_t'(from_csr.synth.shape.wave.value);
    cfg.width             = from_csr.synth.shape.width.value;
    cfg.level             = from_csr.synth.shape.loudness.value;
    cfg.env.attack_step   = from_csr.synth.rise.attack.value;
    cfg.env.decay_step    = from_csr.synth.rise.decay.value;
    cfg.env.sustain_level = from_csr.synth.fall.sustain.value;
    cfg.env.release_step  = from_csr.synth.fall.release_step.value;
    cfg.env.length        = from_csr.synth.length.samples.value;
  end : _cfg

  assign play = from_csr.synth.play_trigger.write.value & ~from_csr.synth.play.stop.value;
  assign stop = from_csr.synth.play_trigger.write.value & from_csr.synth.play.stop.value;

  // eduSOC keeps the table's sine: CORDIC's 2600 LUTs and ALUs cost the
  // SoC its 108 MHz, for the same sound (lab 15)
  synth_voices #(
      .CORDIC (1'b0)
  ) u_voices (
      .clk    (clk),
      .srst_n (arst_n),
      .play   (play),
      .stop   (stop),
      .voice  (from_csr.synth.play.voice.value),
      .cfg    (cfg),
      .busy   (busy),
      .tick   (tick),
      .idle   (  /*LINT:OK*/),                    // a frame is far longer than a sample's work
      .done   (  /*LINT:OK*/),                    // the sample waits for the next frame
      .sample (sample)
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
