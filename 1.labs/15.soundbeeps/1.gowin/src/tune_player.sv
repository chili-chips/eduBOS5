// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 15: the tune player, in the CPU's place. It does what eduSOC's
//   program does through csr.synth (4.sw/examples/beeps.c): once a note,
//   it tells a voice its pitch, sound and length, then waits; the voices
//   play the note out by themselves.
//
//     S_READ  the step from the tune's ROM, into a register (as a block
//             RAM would give it: a clock later)
//     S_PLAY  a step of the tune: a voice gets its note (play), or a rest
//     S_WAIT  `after` units of UNIT samples: counts the synth's samples;
//             after 0, the next step at once (a chord)
//
//   ready: in S_WAIT, between notes. The synth makes a sample only then, so
//   a note always starts at a sample's edge.
//==========================================================================

module tune_player
  import synth_pkg::*;
  import lab_15_pkg::*;
#(
    parameter int UNIT_SAMPLES = UNIT  // samples a unit (the bench: fewer)
) (
    input  logic                clk,
    input  logic                srst_n,

    input  wave_t               wave,         // S1's
    input  logic                organ,        // S2's
    input  logic                sample_done,  // the synth made a sample

    output logic                ready,
    output logic                play,
    output logic       [VW-1:0] voice,
    output voice_cfg_t          cfg
);

  typedef enum logic [1:0] {
    S_READ = 2'd0,
    S_PLAY = 2'd1,
    S_WAIT = 2'd2
  } state_t;

  localparam int CNT_W = 24;

  state_t                 state;
  logic       [      4:0] i;  // the step
  tune_step_t             t;  // the step, read
  logic       [CNT_W-1:0] left;  // samples until the next step

  assign ready = (state == S_WAIT);

  always_ff @(negedge srst_n or posedge clk) begin : _player
    if (srst_n == 1'b0) begin
      state <= S_READ;
      i     <= '0;
      t     <= '0;
      left  <= '0;
      play  <= 1'b0;
      voice <= '0;
      cfg   <= '0;
    end
    else begin
      play <= 1'b0;
      unique case (state)
        S_READ: begin
          t     <= tune(i);
          state <= S_PLAY;
        end
        S_PLAY: begin
          if (t.rest == 1'b0) begin
            play           <= 1'b1;
            voice          <= t.voice;
            cfg.env        <= patch(organ);
            cfg.step       <= note_step(t.pitch);
            cfg.wave       <= wave;
            cfg.width      <= PULSE_WIDTH;
            cfg.level      <= (t.voice == 2'd0) ? MELODY_LEVEL : CHORD_LEVEL;
            cfg.pan        <= voice_pan(t.voice);
            // the key up a quarter unit early: a breath between notes
            cfg.env.length <= 24'(t.hold) * 24'(UNIT_SAMPLES) - 24'(UNIT_SAMPLES / 4);
          end
          left <= 24'(t.after) * 24'(UNIT_SAMPLES);
          if (t.after == '0) begin
            i     <= i + 5'd1;  // a chord: the next voice at once
            state <= S_READ;
          end
          else begin
            state <= S_WAIT;
          end
        end
        default: begin  // S_WAIT
          if (sample_done == 1'b1) begin
            left <= left - 1'b1;
            if (left == 24'd1) begin
              state <= S_READ;
              i     <= (i == 5'(TUNE_LEN - 1)) ? '0 : i + 5'd1;
            end
          end
        end
      endcase
    end
  end : _player

endmodule : tune_player

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 15: soundbeeps
// -----------------------------------------------------------------------------
