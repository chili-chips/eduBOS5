// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 16: the tune player, in the CPU's place, as lab 15's tune_player,
//   plus the filter's sweep. Once a note, it tells a voice its pitch,
//   sound and length; once a sample, it moves the filter's cutoff a step
//   up or down between SWEEP_LO and SWEEP_HI: the "wah". eduSOC's program
//   does the same through csr.synth (4.sw/examples/sid.c).
//
//     S_READ  the step from the tune's ROM, into a register (as a block
//             RAM would give it: a clock later)
//     S_PLAY  a step of the tune: a voice gets its note (play), or a rest
//     S_WAIT  `after` units of UNIT_SAMPLES samples: counts the synth's
//             samples; after 0, the next step at once (a chord)
//
//   ready: in S_WAIT, between notes. The synth makes a sample only then, so
//   a note always starts at a sample's edge.
//==========================================================================

module sid_player
  import synth_pkg::*;
  import lab_16_pkg::*;
#(
    parameter int UNIT_SAMPLES = UNIT  // samples a unit (the bench: fewer)
) (
    input  logic                clk,
    input  logic                srst_n,

    input  logic                sample_done,  // the synth made a sample

    output logic                ready,
    output logic                play,
    output logic       [VW-1:0] voice,
    output voice_cfg_t          cfg,
    output logic       [  15:0] cutoff        // the filter's, swept
);

  typedef enum logic [1:0] {
    S_READ = 2'd0,
    S_PLAY = 2'd1,
    S_WAIT = 2'd2
  } state_t;

  localparam int          CNT_W         = 24;
  // the sweep: SWEEP_LO to SWEEP_HI in half of SWEEP_UNITS of the board's
  // units, a step a sample; a bench's shorter units leave it as slow.
  // The step is floored: the sweep runs a little long, never past the ends
  localparam int          SWEEP_SAMPLES = SWEEP_UNITS * UNIT / 2;
  localparam int          SWEEP_D       = (int'(SWEEP_HI) - int'(SWEEP_LO)) / SWEEP_SAMPLES;
  localparam logic [15:0] SWEEP_STEP    = 16'((SWEEP_D > 0) ? SWEEP_D : 1);

  state_t                  state;
  logic       [TUNE_W-1:0] i;  // the step
  tune_step_t              t;  // the step, read
  logic       [ CNT_W-1:0] left;  // samples until the next step
  logic                    down;  // the sweep goes down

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
            cfg            <= patch(t.sound);
            cfg.step       <= note_step(t.pitch);
            // the key up a quarter unit early: a breath between notes
            cfg.env.length <= 24'(t.hold) * 24'(UNIT_SAMPLES) - 24'(UNIT_SAMPLES / 4);
          end
          left <= 24'(t.after) * 24'(UNIT_SAMPLES);
          if (t.after == '0) begin
            i     <= i + 1'b1;  // a chord: the next voice at once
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
              i     <= (i == TUNE_W'(TUNE_LEN - 1)) ? '0 : i + 1'b1;
            end
          end
        end
      endcase
    end
  end : _player

  // the sweep: a triangle, a step each sample
  always_ff @(negedge srst_n or posedge clk) begin : _sweep
    if (srst_n == 1'b0) begin
      cutoff <= SWEEP_LO;
      down   <= 1'b0;
    end
    else if (sample_done == 1'b1) begin
      if (down == 1'b0) begin
        if (cutoff >= SWEEP_HI - SWEEP_STEP) begin
          down <= 1'b1;
        end
        cutoff <= cutoff + SWEEP_STEP;
      end
      else begin
        if (cutoff <= SWEEP_LO + SWEEP_STEP) begin
          down <= 1'b0;
        end
        cutoff <= cutoff - SWEEP_STEP;
      end
    end
  end : _sweep

endmodule : sid_player

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 16: soundmath-minus
// -----------------------------------------------------------------------------
