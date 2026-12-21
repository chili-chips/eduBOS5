// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 18's player, in the CPU's place: plays the tune on the wave table
//   once the SDRAM holds the recordings, in the scene S1 picks.
//
//     P_LOAD   wait for the recordings
//     P_STEP   the tune's next step: how long to hold it, when the next
//     P_PITCH  the note of the chord's next voice, moved by the scene
//     P_FREQ   its frequency: synth_pkg's note step, f x 2**32 / rate
//     P_RATIO  over the root's: the wave table's step
//     P_PLAY   play it; the next voice of the chord, or the drum, or wait
//     P_DRUM   the drum, on its own voice
//     P_WAIT   samples go by; the key's time up, or the step's
//     P_STOP   the key up, voice by voice
//
//   A note takes the next voice, round robin: the last note's release
//   rings on while the next plays. The melody rotates over voices 0 to 3,
//   a chord over 0 to 2 and 3 to 5; the drum has voice 7.
//
//   The step: the note's frequency over the string's root, 24 107.14 / 55
//   Hz. In the units of each: step = note step x 55 / 2**22, rounded. The
//   scene changes at the next step. Orders go to the wave table only
//   between samples.
//==========================================================================

module wave_player
  import synth_pkg::*;
  import wavetable_pkg::*;
  import sounds_pkg::*;
  import lab_18_pkg::*;
#(
    parameter int UNIT_SAMPLES = UNIT  // a unit of the tune, in samples
) (
    input  logic           clk,
    input  logic           srst_n,
    input  logic           loaded,       // the recordings are in place
    input  scene_t         scene,
    input  logic           sample_done,  // the wave table made a sample
    input  logic           idle,         // the wave table is between samples

    output logic           ready,        // waiting: a sample may be made
    output logic           play,
    output logic           stop,
    output logic     [2:0] voice,
    output wt_note_t       note
);

  typedef enum logic [3:0] {
    P_LOAD  = 4'd0,
    P_STEP  = 4'd1,
    P_PITCH = 4'd2,
    P_FREQ  = 4'd3,
    P_RATIO = 4'd4,
    P_PLAY  = 4'd5,
    P_DRUM  = 4'd6,
    P_WAIT  = 4'd7,
    P_STOP  = 4'd8
  } state_t;

  localparam int CNT_W = 20;

  state_t                  state;
  scene_t                  sc;  // the scene of the step playing
  logic       [TUNE_W-1:0] i;  // the step
  tune_step_t              t;
  logic       [ CNT_W-1:0] hold_left;  // samples until the key goes up
  logic       [ CNT_W-1:0] after_left;  // samples until the next step
  logic                    keyed;  // keys down, to lift
  logic       [       1:0] j;  // the chord's note
  logic       [       1:0] nk;  // notes so far, for the voices
  logic       [       2:0] base;  // the note's first voice
  logic       [       4:0] semi;  // the note, moved: a semitone, maybe past B
  logic       [       3:0] oct;
  pitch_t                  p;  // the note to play
  logic       [      31:0] f;  // its frequency, as a note step
  wstep_t                  wstep;  // the wave table's step

  assign t = tune(i);
  assign ready = (state == P_WAIT) & ~(keyed & (hold_left == '0)) & (after_left != '0);

  // the chord's notes: the root, a major third, a fifth
  assign semi = 5'(t.pitch.semi)
              + ((sc != SC_CHORD) ? 5'd0 : (j == 2'd1) ? 5'd4 : (j == 2'd2) ? 5'd7 : 5'd0);
  // the scene's octave: two up, two down, or as written
  assign oct  = (sc == SC_HIGH) ? t.pitch.octave + 4'd2 :
                (sc == SC_STAIRS) ? t.pitch.octave - 4'd2 : t.pitch.octave;

  always_ff @(negedge srst_n or posedge clk) begin : _player
    if (srst_n == 1'b0) begin
      state      <= P_LOAD;
      sc         <= SC_TUNE;
      i          <= '0;
      hold_left  <= '0;
      after_left <= '0;
      keyed      <= 1'b0;
      j          <= '0;
      nk         <= '0;
      base       <= '0;
      p          <= '0;
      f          <= '0;
      wstep      <= '0;
      play       <= 1'b0;
      stop       <= 1'b0;
      voice      <= '0;
      note       <= '0;
    end
    else begin
      play <= 1'b0;
      stop <= 1'b0;
      unique case (state)
        P_LOAD: begin
          if (loaded == 1'b1) begin
            state <= P_STEP;
          end
        end
        P_STEP: begin
          sc         <= scene;
          j          <= '0;
          base       <= (scene == SC_CHORD) ? (nk[0] ? 3'd3 : 3'd0) : {1'b0, nk};
          nk         <= t.rest ? nk : nk + 1'b1;
          hold_left  <= CNT_W'(int'(t.hold) * UNIT_SAMPLES);
          after_left <= CNT_W'(int'(t.after) * UNIT_SAMPLES);
          keyed      <= ~t.rest;
          state      <= t.rest ? P_WAIT : P_PITCH;
        end
        P_PITCH: begin  // past B: C of the next octave
          p <= (semi >= 5'd12) ?
          '{octave: oct + 4'd1, semi: 4'(semi - 5'd12)}
          :
          '{octave: oct, semi: 4'(semi)};
          state <= P_FREQ;
        end
        P_FREQ: begin
          f     <= note_step(p);
          state <= P_RATIO;
        end
        P_RATIO: begin
          wstep <= wstep_t'((38'(f) * 38'(ROOT_PERIOD) + 38'(1 << 21)) >> 22);
          state <= P_PLAY;
        end
        P_PLAY: begin
          if (idle == 1'b1) begin
            play          <= 1'b1;
            voice         <= base + 3'(j);
            note.sound    <= STRING;
            note.step     <= wstep;
            note.level    <= (sc == SC_CHORD) ? LEVEL_CHORD : LEVEL_MELODY;
            note.rel_step <= RELEASE;
            note.nearest  <= (sc == SC_STAIRS);
            j             <= j + 1'b1;
            if ((sc == SC_CHORD) && (j != 2'd2)) begin
              state <= P_PITCH;
            end
            else begin
              state <= ((sc == SC_TUNE) | (sc == SC_CHORD)) ? P_DRUM : P_WAIT;
            end
          end
        end
        P_DRUM: begin
          if (idle == 1'b1) begin
            play  <= 1'b1;
            voice <= 3'(DRUM_V);
            note  <= DRUM_NOTE;
            state <= P_WAIT;
          end
        end
        P_WAIT: begin
          if ((keyed == 1'b1) && (hold_left == '0)) begin
            j     <= '0;
            state <= P_STOP;
          end
          else if (after_left == '0) begin
            i     <= (i == TUNE_W'(TUNE_LEN - 1)) ? '0 : i + 1'b1;
            state <= P_STEP;
          end
          else if (sample_done == 1'b1) begin
            after_left <= after_left - 1'b1;
            if (hold_left != '0) begin
              hold_left <= hold_left - 1'b1;
            end
          end
        end
        default: begin  // P_STOP
          if (idle == 1'b1) begin
            stop  <= 1'b1;
            voice <= base + 3'(j);
            j     <= j + 1'b1;
            if ((sc != SC_CHORD) || (j == 2'd2)) begin
              keyed <= 1'b0;
              state <= P_WAIT;
            end
          end
        end
      endcase
    end
  end : _player

endmodule : wave_player

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
