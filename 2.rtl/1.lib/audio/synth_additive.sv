// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Additive synthesis (lab 17, soundmath-plus): PARTIALS sines, each at
//   its own pitch, loudness and envelope, added into one sample. One
//   datapath computes them all, a partial after the other.
//
//     set, part, pcfg      --> cfg_ram[part]: a partial's settings
//     play, voice, step    --> a note: the partials of that voice follow it
//     tick --> for each partial p:
//                step x ratio --> phase --> sine --> x envelope --> x gain --> + sum
//              --> clip to 16 bits --> sample, done
//
//   Lab 15's parts, reused: the 32-bit phase and its step (a turn is 2**32),
//   the sine table (sine_rom), the ADSR (env_prep, env_pick), the simple
//   waves (wave_simple) and clip16. What is new is the sharing: a partial
//   takes 7 clocks, so a sample of 4480 clocks has room for 640. We keep
//   PARTIALS (32): see synth_pkg.
//
//   The memories, LUT RAM (32 words):
//     cfg_ram    the controller's: a partial's settings. A partial never
//                set is skipped (on[p] = 0): its word is still unknown
//     state_ram  the datapath's: phase, envelope level and stage. Cleared
//                once after the reset (S_CLEAR), a word a clock
//
//   The notes: a voice keeps its step, its key and the samples left, as a
//   voice of lab 15 does. At the start of a sample (S_KEYS) each voice says
//   whether its key goes down (go) or up (up). Every partial of that voice
//   hears it in the same sample: its envelope starts or releases.
//
//   The steps of a partial, a clock each:
//     S_LOAD   its settings and state from the RAMs; phase 0 for a new note
//     S_RATIO  the note's step x ratio (a multiplier); the envelope's first
//              step (env_prep); the simple wave from the phase
//     S_STEP   the partial's step: the product / 1024, plus detune. A step
//              of half a turn or more (half the rate) would fold back
//              (aliasing): such a partial is muted
//     S_PICK   the envelope's second step (env_pick); the phase one step
//              on; the state back to its RAM
//     S_VCA    the sine x the envelope (a multiplier)
//     S_GAIN   x the gain (a multiplier)
//     S_MIX    added to the sum; the next partial, or S_OUT
//==========================================================================

module synth_additive
  import synth_pkg::*;
(
    input  logic                      clk,
    input  logic                      srst_n,

    // the controller: a partial's settings, a clock
    input  logic                      set,     // partial `part` takes pcfg
    input  part_t                     part,
    input  partial_cfg_t              pcfg,

    // the controller: a note on a voice, a clock
    input  logic                      play,    // voice `voice` starts a note
    input  logic                      stop,    // voice `voice`: the key goes up
    input  logic         [    VW-1:0] voice,
    input  logic         [      31:0] step,    // the note's step (play)
    input  logic         [      23:0] length,  // samples the key is down; 0: until a stop
    output logic         [VOICES-1:0] busy,    // a voice's key is down (or will be)

    // the samples
    input  logic                      tick,    // make the next sample (while idle)
    output logic                      idle,
    output logic                      done,    // one clock: sample is new
    output logic signed  [15:0]       sample
);

  typedef enum logic [3:0] {
    S_CLEAR = 4'd0,
    S_IDLE  = 4'd1,
    S_KEYS  = 4'd2,
    S_LOAD  = 4'd3,
    S_RATIO = 4'd4,
    S_STEP  = 4'd5,
    S_PICK  = 4'd6,
    S_VCA   = 4'd7,
    S_GAIN  = 4'd8,
    S_MIX   = 4'd9,
    S_OUT   = 4'd10
  } step_t;

  localparam int CFG_W   = $bits(partial_cfg_t);
  localparam int STATE_W = $bits(partial_state_t);
  localparam int RATIO_F = 10;                      // the ratio's fraction bits: 1024 is 1.0

  //--------------------------------------
  // The memories: plain vectors (Gowin makes no RAM of a struct type).
  // Written a clock, read at once: LUT RAM in every tool
  //--------------------------------------
  (* ram_style = "distributed" *)
  logic [CFG_W-1:0] cfg_ram[PARTIALS]  /* synthesis syn_ramstyle = "distributed_ram" */;
  (* ram_style = "distributed" *)
  logic [STATE_W-1:0] state_ram[PARTIALS]  /* synthesis syn_ramstyle = "distributed_ram" */;

  step_t st;
  part_t p;  // the partial now
  logic [PARTIALS-1:0] on;  // set at least once
  partial_cfg_t cfg_rd;  // partial p's words, as read
  partial_state_t state_rd;
  partial_state_t state_wr;  // its state, a sample on
  logic state_we;

  assign cfg_rd   = partial_cfg_t'(cfg_ram[p]);
  assign state_rd = partial_state_t'(state_ram[p]);

  always_ff @(posedge clk) begin : _cfg_ram
    if (set == 1'b1) begin
      cfg_ram[part] <= CFG_W'(pcfg);
    end
  end : _cfg_ram

  always_ff @(posedge clk) begin : _state_ram
    if (state_we == 1'b1) begin
      state_ram[p] <= STATE_W'(state_wr);
    end
  end : _state_ram

  //--------------------------------------
  // The notes: a voice's step, length and key
  //--------------------------------------
  logic [31:0] vstep[VOICES];  // the note's step
  logic [23:0] vlen[VOICES];  // its length
  logic [23:0] left[VOICES];  // samples left with the key down (length > 0)
  logic [VOICES-1:0] key;
  logic [VOICES-1:0] start_r;  // orders not yet carried out
  logic [VOICES-1:0] stop_r;
  logic [VOICES-1:0] go;  // this sample: the key goes down
  logic [VOICES-1:0] up;  // this sample: the key goes up
  logic [VOICES-1:0] last;  // left is 1: the key goes up this sample (left's compare, a clock on)

  //--------------------------------------
  // The partial now: its working registers. No reset: each is written
  // before it is read, in the steps of the same partial
  //--------------------------------------
  partial_cfg_t c;  // its settings
  partial_state_t cur;  // its state
  env_next_t e;  // the envelope, half way
  // verilator lint_off UNUSEDSIGNAL
  voice_state_t picked;  // the envelope, a sample on: its level and stage
  logic [47:0] prod;  // the note's step x ratio: its fraction is dropped
  // verilator lint_on UNUSEDSIGNAL
  logic [31:0] pstep;  // the partial's step
  logic mute;  // above half the rate
  logic [15:0] env;  // the envelope's top 16 bits
  logic signed [15:0] simple;  // lab 15's square, saw, ...
  logic signed [15:0] sine;  // the table's
  logic signed [15:0] w;  // the partial's wave
  logic signed [31:0] vca;  // wave x envelope
  logic signed [24:0] amp;  // ... x gain
  logic signed [21:0] sum;  // 32 x 32767 fits

  assign picked = env_pick(e);
  assign w = (c.wave == WAVE_SINE) ? sine : simple;
  assign state_we = (st == S_CLEAR) | (st == S_PICK);
  assign state_wr = (st == S_CLEAR)
                  ? '0
                  : '{phase: cur.phase + pstep, level: picked.level, stage: picked.stage};

  // the sine of the phase, two clocks later: ready by S_VCA
  sine_rom u_rom (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (cur.phase[31-:10]),
      .sine   (sine)
  );

  always_ff @(posedge clk) begin : _data
    unique case (st)
      S_LOAD: begin
        c   <= cfg_rd;
        cur <= state_rd;
        if (go[cfg_rd.voice] == 1'b1) begin
          cur.phase <= '0;  // a new note starts at phase 0
        end
      end
      S_RATIO: begin
        prod   <= vstep[c.voice] * c.ratio;
        e      <= env_prep(part_state(cur), part_env(c.env), go[c.voice], up[c.voice]);
        simple <= wave_simple(c.wave, cur.phase[31:16], 8'd128, 8'd0);
      end
      S_STEP: begin
        // floor: at most 1 off a 32-bit phase step, far below a cent
        pstep <= prod[RATIO_F+:32] + {{8{c.detune[15]}}, c.detune, 8'd0};
        mute  <= (prod[47:RATIO_F+31] != '0);
      end
      S_PICK: begin
        env <= picked.level[ENV_W-1-:16];
      end
      S_VCA: begin
        vca <= w * $signed({1'b0, env});
      end
      S_GAIN: begin
        // floor: under 1 LSB low, once a sample, nothing fed back
        amp <= 25'(vca >>> 16) * $signed({1'b0, (mute ? 8'd0 : c.gain)});
      end
      default: begin
      end
    endcase
  end : _data

  //--------------------------------------
  // The steps; the voices' keys; which partials are on
  //--------------------------------------
  assign idle = (st == S_IDLE);

  always_ff @(negedge srst_n or posedge clk) begin : _fsm
    if (srst_n == 1'b0) begin
      st      <= S_CLEAR;
      p       <= '0;
      on      <= '0;
      sum     <= '0;
      sample  <= '0;
      done    <= 1'b0;
      key     <= '0;
      start_r <= '0;
      stop_r  <= '0;
      go      <= '0;
      up      <= '0;
      last    <= '0;
      for (int i = 0; i < VOICES; i++) begin
        vstep[i] <= '0;  // a voice never played still steps its partials
        vlen[i]  <= '0;
        left[i]  <= '0;
      end
    end
    else begin
      done <= 1'b0;
      for (
          int i = 0; i < VOICES; i++
      ) begin  // left moves at S_KEYS only: ready long before the next
        last[i] <= (left[i] == 24'd1);
      end
      unique case (st)
        S_CLEAR: begin  // state_ram[p] <= 0
          p <= p + 1'b1;
          if (p == part_t'(PARTIALS - 1)) begin
            st <= S_IDLE;
          end
        end
        S_IDLE: begin
          if (tick == 1'b1) begin
            st <= S_KEYS;
          end
        end
        S_KEYS: begin  // as env_prep does for a voice of lab 15
          for (int i = 0; i < VOICES; i++) begin
            go[i] <= start_r[i];
            up[i] <= ~start_r[i] & (stop_r[i] | (key[i] & last[i]));
            if (start_r[i] == 1'b1) begin
              key[i]  <= 1'b1;
              left[i] <= vlen[i];
            end
            else if ((stop_r[i] == 1'b1) || ((key[i] == 1'b1) && (last[i] == 1'b1))) begin
              key[i]  <= 1'b0;
              left[i] <= '0;
            end
            else if ((key[i] == 1'b1) && (left[i] != '0)) begin
              left[i] <= left[i] - 24'd1;
            end
          end
          start_r <= '0;  // taken: a new order below wins
          stop_r  <= '0;
          p       <= '0;
          sum     <= '0;
          st      <= S_LOAD;
        end
        S_LOAD: begin  // a partial never set: skipped
          if (on[p] == 1'b1) begin
            st <= S_RATIO;
          end
          else if (p == part_t'(PARTIALS - 1)) begin
            st <= S_OUT;
          end
          else begin
            p <= p + 1'b1;
          end
        end
        S_RATIO: st <= S_STEP;
        S_STEP:  st <= S_PICK;
        S_PICK:  st <= S_VCA;
        S_VCA:   st <= S_GAIN;
        S_GAIN:  st <= S_MIX;
        S_MIX: begin
          // amp / 256, floor: under 1 LSB low a partial, nothing fed back
          sum <= sum + 22'(amp >>> 8);
          if (p == part_t'(PARTIALS - 1)) begin
            st <= S_OUT;
          end
          else begin
            p  <= p + 1'b1;
            st <= S_LOAD;
          end
        end
        S_OUT: begin  // the sum clipped: saturated, not wrapped
          sample <= clip16(26'(sum));
          done   <= 1'b1;
          st     <= S_IDLE;
        end
        default: begin
          st <= S_IDLE;
        end
      endcase

      // the controller's orders: after the clear above, so a new one wins
      if (set == 1'b1) begin
        on[part] <= 1'b1;
      end
      if (play == 1'b1) begin
        vstep[voice]   <= step;
        vlen[voice]    <= length;
        start_r[voice] <= 1'b1;
        stop_r[voice]  <= 1'b0;
      end
      if (stop == 1'b1) begin
        stop_r[voice] <= 1'b1;
      end
    end
  end : _fsm

  assign busy = start_r | key;

endmodule : synth_additive

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
