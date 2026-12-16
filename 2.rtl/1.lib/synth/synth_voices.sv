// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The synthesizer (lab 15): VOICES voices, mixed into one sample. The
//   controller (the CPU through csr.synth, or a tune player) says which
//   note, how loud, and how long; the hardware plays it to its end.
//
//     play, voice, cfg --> cfg[v], start[v]
//     tick --> for each voice v, one after the other:
//                phase --> waveform --> x envelope --> x level --> + mix
//              --> clip to 16 bits --> sample, done
//
//   One voice at a time: a sample has thousands of clocks (4480 at
//   24 107 Hz), a voice takes 24, so one oscillator, one CORDIC, two
//   multipliers and one envelope serve them all; each voice keeps only its
//   numbers (cfg_r[v], vs[v]). The steps of a voice, a clock each but the
//   wait:
//
//     S_LOAD  its note and state into the working registers (c, cur)
//     S_PREP  the phase to the waveforms, the phase one step on; the
//             envelope's first step (env_prep)
//     S_PICK  the envelope's second step (env_pick); the voice's state back
//     S_WAIT  CORDIC_LAT clocks: the sines come out of their pipelines
//     S_VCA   the waveform x the envelope (a multiplier)
//     S_LEVEL x the voice's level (a multiplier)
//     S_MIX   added to the sum; the next voice, or S_OUT: the sum clipped
//             to +-32767 (saturated, not wrapped)
//==========================================================================

module synth_voices
  import synth_pkg::*;
#(
    // the CORDIC sine (lab 15 compares it with the table); without it,
    // WAVE_CORDIC plays the table's sine, and 2600 LUTs and ALUs are saved
    parameter bit CORDIC = 1'b1
) (
    input  logic                     clk,
    input  logic                     srst_n,

    // the controller: a note for a voice, a clock at most
    input  logic                     play,    // start voice `voice`: cfg is its note
    input  logic                     stop,    // voice `voice`: the key goes up
    input  logic        [    VW-1:0] voice,
    input  voice_cfg_t               cfg,
    output logic        [VOICES-1:0] busy,    // a voice sounds (or will)

    // the samples
    input  logic                     tick,    // make the next sample (while idle)
    output logic                     idle,
    output logic                     done,    // one clock: sample is new
    output logic signed [15:0]       sample
);

  typedef enum logic [3:0] {
    S_IDLE  = 4'd0,
    S_LOAD  = 4'd1,
    S_PREP  = 4'd2,
    S_PICK  = 4'd3,
    S_WAIT  = 4'd4,
    S_VCA   = 4'd5,
    S_LEVEL = 4'd6,
    S_MIX   = 4'd7,
    S_OUT   = 4'd8
  } step_t;

  //--------------------------------------
  // What each voice keeps: its note (cfg_r), its state (vs), and the
  // controller's orders not yet carried out (start_r, stop_r)
  //--------------------------------------
  voice_cfg_t                cfg_r   [VOICES];
  voice_state_t              vs      [VOICES];
  logic         [VOICES-1:0] start_r;
  logic         [VOICES-1:0] stop_r;

  // reset too: a voice never played is still added to the mix (times 0),
  // so its numbers must be known
  always_ff @(negedge srst_n or posedge clk) begin : _cfg
    if (srst_n == 1'b0) begin
      for (int i = 0; i < VOICES; i++) begin
        cfg_r[i] <= '0;
      end
    end
    else if (play == 1'b1) begin
      cfg_r[voice] <= cfg;
    end
  end : _cfg

  //--------------------------------------
  // The voice now: its working registers
  //--------------------------------------
  step_t                 step;
  logic         [VW-1:0] v;  // the voice now
  logic         [   4:0] wait_cnt;
  voice_cfg_t            c;  // its note
  voice_state_t          cur;  // its state
  logic                  start;  // its orders
  logic                  stop_k;
  logic         [  31:0] phase;  // the phase this sample plays
  logic         [  31:0] phase_next;
  env_next_t             e;  // the envelope, half way
  voice_state_t          picked;  // the state a sample on

  assign phase  = start ? '0 : cur.phase;  // a new note starts at phase 0
  assign picked = env_pick(e);
  assign idle   = (step == S_IDLE);

  //--------------------------------------
  // The waveforms: the simple ones from the phase at once; the sines a few
  // clocks later, from their pipelines
  //--------------------------------------
  localparam int WP_W = CORDIC ? 20 : 10;  // CORDIC takes 20 bits, the table 10

  logic        [WP_W-1:0] wave_phase;  // the phase's top bits, into the sines
  logic signed [    15:0] simple;  // square, saw, triangle, pulse
  logic signed [    15:0] sine_tab;
  logic signed [    15:0] sine_cordic;
  logic signed [    15:0] w;  // the waveform of this voice
  wave_t                  w_kind;
  logic        [    15:0] env;  // the envelope's top 16 bits
  logic        [     7:0] lvl;  // the voice's level
  logic signed [    31:0] vca;  // waveform x envelope
  logic signed [    24:0] amp;  // ... x level
  logic signed [    19:0] sum;  // the voices so far: 4 x 32767 fits

  sine_rom u_rom (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (wave_phase[WP_W-1-:10]),
      .sine   (sine_tab)
  );

  if (CORDIC == 1'b1) begin : g_cordic
    cordic_sine u_cordic (
        .clk   (clk),
        .phase (wave_phase),
        .sine  (sine_cordic)
    );
  end : g_cordic
  else begin : g_table
    assign sine_cordic = sine_tab;
  end : g_table

  // the data path: no reset, every value is written before it is used.
  // c, cur and e pick waveforms and stages, but only of the voice they were
  // just loaded for: the steps (reset) never read them before S_LOAD
  always_ff @(posedge clk) begin : _data
    unique case (step)
      S_LOAD: begin
        c   <= cfg_r[v];
        cur <= vs[v];
      end
      S_PREP: begin
        e          <= env_prep(cur, c.env, start, stop_k);
        simple     <= wave_simple(c.wave, phase[31:16], c.width);
        phase_next <= phase + c.step;
        lvl        <= c.level;
      end
      S_PICK: begin
        env <= picked.level[ENV_W-1-:16];
      end
      S_WAIT: begin
        unique case (w_kind)
          WAVE_SINE:   w <= sine_tab;
          WAVE_CORDIC: w <= sine_cordic;
          default:     w <= simple;
        endcase
      end
      S_VCA: begin
        vca <= w * $signed({1'b0, env});
      end
      S_LEVEL: begin
        amp <= 25'(vca >>> 16) * $signed({1'b0, lvl});
      end
      default: begin
      end
    endcase
  end : _data

  //--------------------------------------
  // The steps, a voice after the other; the voices' state
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _fsm
    if (srst_n == 1'b0) begin
      step       <= S_IDLE;
      v          <= '0;
      wait_cnt   <= '0;
      sum        <= '0;
      sample     <= '0;
      done       <= 1'b0;
      start      <= 1'b0;
      stop_k     <= 1'b0;
      start_r    <= '0;
      stop_r     <= '0;
      wave_phase <= '0;
      w_kind     <= WAVE_SQUARE;
      for (int i = 0; i < VOICES; i++) begin
        vs[i] <= '0;
      end
    end
    else begin
      done <= 1'b0;
      unique case (step)
        S_IDLE: begin
          v   <= '0;
          sum <= '0;
          if (tick == 1'b1) begin
            step <= S_LOAD;
          end
        end
        S_LOAD: begin  // the orders taken: cleared, unless a new one comes now (below)
          start      <= start_r[v];
          stop_k     <= stop_r[v];
          start_r[v] <= 1'b0;
          stop_r[v]  <= 1'b0;
          step       <= S_PREP;
        end
        S_PREP: begin
          wave_phase <= phase[31-:WP_W];
          w_kind     <= c.wave;
          step       <= S_PICK;
        end
        S_PICK: begin
          vs[v]       <= picked;
          vs[v].phase <= phase_next;
          wait_cnt    <= 5'(CORDIC_LAT - 1);
          step        <= S_WAIT;
        end
        S_WAIT: begin
          wait_cnt <= wait_cnt - 5'd1;
          if (wait_cnt == '0) begin
            step <= S_VCA;
          end
        end
        S_VCA: begin
          step <= S_LEVEL;
        end
        S_LEVEL: begin
          step <= S_MIX;
        end
        S_MIX: begin
          sum <= sum + 20'(amp >>> 8);
          if (v == VW'(VOICES - 1)) begin
            step <= S_OUT;
          end
          else begin
            v    <= v + 1'b1;
            step <= S_LOAD;
          end
        end
        S_OUT: begin
          if (sum > 20'sd32767) begin
            sample <= 16'sd32767;
          end
          else if (sum < -20'sd32767) begin
            sample <= -16'sd32767;
          end
          else begin
            sample <= 16'(sum);
          end
          done <= 1'b1;
          step <= S_IDLE;
        end
        default: begin
          step <= S_IDLE;
        end
      endcase

      // the controller's orders: after the clear above, so a new one wins
      if (play == 1'b1) begin
        start_r[voice] <= 1'b1;
        stop_r[voice]  <= 1'b0;
      end
      if (stop == 1'b1) begin
        stop_r[voice] <= 1'b1;
      end
    end
  end : _fsm

  always_comb begin : _busy
    for (int i = 0; i < VOICES; i++) begin
      busy[i] = start_r[i] | (vs[i].stage != ENV_IDLE);
    end
  end : _busy

endmodule : synth_voices

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
