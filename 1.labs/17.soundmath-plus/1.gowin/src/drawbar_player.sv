// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 17: the player, in the CPU's place, as lab 16's sid_player. It
//   sets the partials for a preset, then plays the tune, a note at a time.
//   When S1 or S2 changes the preset, it sets the partials again before
//   the next note. eduSOC's program does the same through csr.synth
//   (4.sw/examples/organ.c).
//
//     S_TAKE   the preset and S2's percussion, as they are now
//     S_VOICE  the preset's partials: partial p's word from the ROM
//     S_SET    ... to the synth (set, part, pcfg); the next p
//     S_READ   the step from the tune's ROM, into a register
//     S_PLAY   a step of the tune: a note (play), or a rest; first S_TAKE
//              again if the preset has changed
//     S_WAIT   `after` units of UNIT_SAMPLES samples: counts the samples
//
//   The presets are a ROM, as the CPU's program would hold them: 16 x 32
//   words, one a preset and partial (lab_17_pkg's voicing, computed when
//   the chip is built; presets 9 to 15 silent). One block RAM's worth, and
//   no logic between S1 and the synth. S2's percussion takes the last
//   partial over.
//
//   ready: in S_WAIT, between notes. The synth makes a sample only then, so
//   a note and its partials always change at a sample's edge.
//==========================================================================

module drawbar_player
  import synth_pkg::*;
  import lab_17_pkg::*;
#(
    parameter int UNIT_SAMPLES = UNIT  // samples a unit (the bench: fewer)
) (
    input  logic                clk,
    input  logic                srst_n,

    input  preset_t             preset,       // S1's
    input  logic                perc,         // S2's: the percussion
    input  logic                sample_done,  // the synth made a sample

    output logic                ready,
    output logic                set,          // partial `part` takes pcfg
    output part_t               part,
    output partial_cfg_t        pcfg,
    output logic                play,         // voice 0: a note
    output logic         [31:0] step,
    output logic         [23:0] length
);

  typedef enum logic [2:0] {
    S_TAKE  = 3'd0,
    S_VOICE = 3'd1,
    S_SET   = 3'd2,
    S_READ  = 3'd3,
    S_PLAY  = 3'd4,
    S_WAIT  = 3'd5
  } state_t;

  localparam int CNT_W = 24;
  localparam int ROM_N = 16 * PARTIALS;         // a preset_t and a partial: 9 bits
  localparam int CFG_W = $bits(partial_cfg_t);

  state_t                    state;
  logic         [TUNE_W-1:0] i;  // the step
  tune_step_t                t;  // the step, read
  logic         [ CNT_W-1:0] left;  // samples until the next step
  part_t                     p;  // the partial being set
  preset_t                   have;  // the preset the partials hold
  logic                      have_perc;

  // the presets
  logic         [ CFG_W-1:0] rom                                    [ROM_N];
  partial_cfg_t              word;  // partial p of the preset, read

  initial begin
    for (int a = 0; a < ROM_N; a++) begin
      rom[a] = (a / PARTIALS < PRESETS) ?
          voicing(preset_t'(a / PARTIALS), 1'b0, part_t'(a % PARTIALS)) : '0;
    end
  end

  always_ff @(posedge clk) begin : _rom
    word <= rom[{have, p}];
  end : _rom

  assign ready = (state == S_WAIT);

  always_ff @(negedge srst_n or posedge clk) begin : _player
    if (srst_n == 1'b0) begin
      state     <= S_TAKE;
      i         <= '0;
      t         <= '0;
      left      <= '0;
      p         <= '0;
      have      <= PRE_JAZZ;
      have_perc <= 1'b0;
      set       <= 1'b0;
      part      <= '0;
      pcfg      <= '0;
      play      <= 1'b0;
      step      <= '0;
      length    <= '0;
    end
    else begin
      set  <= 1'b0;
      play <= 1'b0;
      unique case (state)
        S_TAKE: begin
          have      <= preset;
          have_perc <= perc;
          p         <= '0;
          state     <= S_VOICE;
        end
        S_VOICE: begin  // the ROM reads partial p
          state <= S_SET;
        end
        S_SET: begin
          set  <= 1'b1;
          part <= p;
          pcfg <= word;
          if ((have_perc == 1'b1) && (p == PERC_PART)) begin  // S2 takes the last partial
            pcfg <= PERC_CFG;
          end
          p     <= p + 1'b1;
          state <= (p == part_t'(PARTIALS - 1)) ? S_READ : S_VOICE;
        end
        S_READ: begin
          t     <= tune(i);
          state <= S_PLAY;
        end
        S_PLAY: begin
          if ((preset != have) || (perc != have_perc)) begin
            state <= S_TAKE;  // then this step again
          end
          else begin
            if (t.rest == 1'b0) begin
              play   <= 1'b1;
              step   <= note_step(t.pitch);
              // the key up a quarter unit early: a breath between notes
              length <= 24'(t.hold) * 24'(UNIT_SAMPLES) - 24'(UNIT_SAMPLES / 4);
            end
            left  <= 24'(t.after) * 24'(UNIT_SAMPLES);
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

endmodule : drawbar_player

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 17: soundmath-plus
// -----------------------------------------------------------------------------
