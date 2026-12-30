// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Wave tables (lab 18, soundsprites): VOICES voices, each a recording
//   played at its own pitch and loudness, mixed into one sample.
//
//   A voice: a position in its recording, an address and a fraction.
//   Each sample it moves by its step: 1.0 plays the recording as made,
//   2.0 an octave up. Between two samples it draws a straight line:
//
//     s = s[i] + (s[i+1] - s[i]) x frac / 1024
//
//   Two parts, which meet at a FIFO per voice:
//     the fetcher   reads the recording ahead, a word (two samples) at a
//                   time, into the voice's FIFO; it follows the loop, so
//                   the FIFO holds the samples in the order they play
//     the datapath  on each tick, voice after voice: reads the FIFO's
//                   first two samples, draws the line, times the gain,
//                   adds; then drops the samples the step went past
//
//   The memory is anything with a request and an answer: vld and the
//   word's address, held until rdy, with the word. Block RAM answers the
//   next clock; the SDRAM (lab 12) in 74 ns or more. The FIFO hides the
//   wait: the fetcher keeps it full, the datapath only reads it. A voice
//   whose FIFO is short of samples makes the datapath wait (stall); the
//   sound stays exact, the sample only comes later.
//
//   A note: play sets the voice's recording, step, level, and starts it
//   at the recording's first sample. stop lifts the key: the gain falls
//   by release a sample, to 0, and the voice goes quiet. A recording
//   with no loop ends at its last sample. change gives a playing voice a
//   new step and level and keeps its place: a slide, a vibrato, a fade. A
//   voice at level 0 plays on, silent, while its key is down. play, stop
//   and change only between samples, while idle.
//
//   A voice takes 8 clocks: 8 voices, 64 of a sample's 4480.
//==========================================================================

module synth_wavetable
  import wavetable_pkg::*;
#(
    parameter int VOICES  = 8,  // a power of 2
    parameter int FIFO_AW = 4   // each voice's FIFO: 16 samples
) (
    input  logic                             clk,
    input  logic                             srst_n,

    // the player: a note on a voice, between samples
    input  logic                             play,      // start the note
    input  logic                             stop,      // the key up: the release
    input  logic                             change,    // the note's step and level, its place kept
    input  logic        [$clog2(VOICES)-1:0] voice,
    input  wt_note_t                         note,

    // a sample: all voices, mixed
    input  logic                             tick,      // make one
    output logic                             idle,      // between samples
    output logic                             done,      // one clock: sample is new
    output logic signed [      15:0]         sample,
    output logic        [VOICES-1:0]         sounding,  // the voices playing
    output logic                             stall,     // one clock waiting for a FIFO

    // the memory: a word of two samples, the even one low; vld holds
    // until rdy, which comes with the word
    output logic                             mem_vld,
    output waddr_t                           mem_addr,
    input  logic                             mem_rdy,
    input  logic        [31:0]               mem_rdat
);

  localparam int VW    = $clog2(VOICES);
  localparam int DEPTH = 2 ** FIFO_AW;

  typedef logic [FIFO_AW:0] ptr_t;  // a FIFO pointer, one bit more: full or empty

  typedef logic [VW-1:0] voice_t;

  //--------------------------------------
  // Each voice's note, and the FIFOs
  //--------------------------------------
  wt_note_t cfg[VOICES];  // the note: set by play

  // the fetcher's side: the next address, more to fetch, the write pointer
  saddr_t f_addr[VOICES];
  logic more[VOICES];
  ptr_t wr[VOICES];

  // the datapath's side: the read pointer, the fraction, the gain, the key
  ptr_t rd[VOICES];
  logic [FRAC_W-1:0] frac[VOICES];
  logic [GAIN_W-1:0] gain[VOICES];
  logic key[VOICES];
  logic on[VOICES];

  // the FIFOs, one RAM: voice v's are entries v x DEPTH and up
  logic [15:0] fifo[VOICES*DEPTH];
  logic f_we;
  logic [VW+FIFO_AW-1:0] f_wa;
  logic [15:0] f_wd;
  logic [VW+FIFO_AW-1:0] ra;
  logic signed [15:0] q;
  logic dp_rd;  // the datapath reads: the fetcher waits

  // write, else read: a block RAM with no read-first logic in fabric
  always_ff @(posedge clk) begin : _fifo
    if (f_we == 1'b1) begin
      fifo[f_wa] <= f_wd;
    end
    else begin
      q <= fifo[ra];
    end
  end : _fifo

  always_ff @(posedge clk) begin : _cfg
    if (play == 1'b1) begin
      cfg[voice] <= note;
    end
    else if (change == 1'b1) begin
      cfg[voice].step <= note.step;
    end
  end : _cfg

  //--------------------------------------
  // The fetcher: round robin, a voice with room for a word gets one
  //   F_PICK  voice fp: playing, more to fetch, room for two samples? Ask
  //   F_WAIT  the memory's answer
  //   F_PUSH  a sample of the word into the FIFO, when the datapath is not
  //           reading it; the next address: the loop's start after its
  //           end, or the end
  //   F_NEXT  a clock for the next address's checks; then the word's
  //           other sample, if it plays next, or the next voice
  // Each clock, a step ahead: which voices want a word (want), and where
  // fa goes next (nx, lb, ae). F_NEXT gives both time to catch up
  //--------------------------------------
  typedef enum logic [1:0] {
    F_PICK = 2'd0,
    F_WAIT = 2'd1,
    F_PUSH = 2'd2,
    F_NEXT = 2'd3
  } fetch_t;

  fetch_t              fstate;
  voice_t              fp;  // the voice looked at
  voice_t              fv;  // the voice fetched for
  saddr_t              fa;  // its address
  saddr_t              fs_loop_start;  // its recording: the loop, the end
  saddr_t              fs_loop_end;
  saddr_t              fs_stop;
  logic                fs_loop;
  logic                stale;  // a new note came: the word is the old note's
  logic   [      31:0] word;
  logic   [VOICES-1:0] want;  // playing, more to fetch, room for a word
  saddr_t              nx;  // the address after fa
  logic                lb;  // fa is the loop's last sample
  logic                ae;  // fa is the recording's last sample
  logic                second;  // the word's other sample plays next

  assign mem_vld  = (fstate == F_WAIT);
  assign mem_addr = fa[SAW-1:1];

  assign f_we     = (fstate == F_PUSH) & ~stale & ~dp_rd;
  assign f_wa     = {fv, wr[fv][FIFO_AW-1:0]};
  assign f_wd     = fa[0] ? word[31:16] : word[15:0];

  always_ff @(negedge srst_n or posedge clk) begin : _ahead
    if (srst_n == 1'b0) begin
      want <= '0;
      nx   <= '0;
      lb   <= 1'b0;
      ae   <= 1'b0;
    end
    else begin
      for (int i = 0; i < VOICES; i++) begin
        want[i] <= on[i] & more[i] & ((wr[i] - rd[i]) <= ptr_t'(DEPTH - 2));
      end
      lb <= fs_loop & (fa + 1'b1 == fs_loop_end);
      ae <= ~fs_loop & (fa + 1'b1 == fs_stop);
      nx <= (fs_loop & (fa + 1'b1 == fs_loop_end)) ? fs_loop_start : fa + 1'b1;
    end
  end : _ahead

  always_ff @(negedge srst_n or posedge clk) begin : _fetch
    if (srst_n == 1'b0) begin
      fstate        <= F_PICK;
      fp            <= '0;
      fv            <= '0;
      fa            <= '0;
      fs_loop_start <= '0;
      fs_loop_end   <= '0;
      fs_stop       <= '0;
      fs_loop       <= 1'b0;
      stale         <= 1'b0;
      second        <= 1'b0;
      word          <= '0;
      for (int i = 0; i < VOICES; i++) begin
        f_addr[i] <= '0;
        more[i]   <= 1'b0;
        wr[i]     <= '0;
      end
    end
    else begin
      unique case (fstate)
        F_PICK: begin
          fp <= fp + 1'b1;
          if ((want[fp] == 1'b1) && !((play == 1'b1) && (voice == fp))) begin
            fv            <= fp;
            fa            <= f_addr[fp];
            fs_loop_start <= cfg[fp].sound.loop_start;
            fs_loop_end   <= cfg[fp].sound.loop_end;
            fs_stop       <= cfg[fp].sound.stop;
            fs_loop       <= cfg[fp].sound.loop;
            stale         <= 1'b0;
            fstate        <= F_WAIT;
          end
        end
        F_WAIT: begin
          if (mem_rdy == 1'b1) begin
            word   <= mem_rdat;
            fstate <= F_PUSH;
          end
        end
        F_PUSH: begin  // the sample at fa, unless the datapath reads
          if (dp_rd == 1'b0) begin
            fa <= nx;
            if ((stale == 1'b0) && !((play == 1'b1) && (voice == fv))) begin
              wr[fv]     <= wr[fv] + 1'b1;
              f_addr[fv] <= nx;
              more[fv]   <= ~ae;
            end
            second <= ~fa[0] & ~lb & ~ae & ~stale;
            fstate <= F_NEXT;
          end
        end
        default: begin  // F_NEXT
          fstate <= second ? F_PUSH : F_PICK;
          second <= 1'b0;
        end
      endcase

      // a new note: from its first sample, the FIFO empty
      if ((play == 1'b1) && (fstate != F_PICK) && (voice == fv)) begin
        stale <= 1'b1;
      end
      if (play == 1'b1) begin
        f_addr[voice] <= note.sound.start;
        more[voice]   <= 1'b1;
        wr[voice]     <= '0;
      end
    end
  end : _fetch

  //--------------------------------------
  // The datapath: voice after voice, each tick
  //   S_PREP  voice v's numbers, into registers: samples in its FIFO,
  //           where the step goes, its gain and key
  //   S_LOOK  enough samples? Play. More coming? Wait. The end? Quiet
  //   S_RD0   the FIFO's first sample, s[i]
  //   S_RD1   the second, s[i+1]
  //   S_MUL   (s[i+1] - s[i]) x frac
  //   S_ADD   + s[i]: the line
  //   S_GAIN  x gain; the gain after this sample's release
  //   S_SUM   into the sum; the voice moves on: drop n samples
  //   S_OUT   the sum clipped: the sample
  //--------------------------------------
  typedef enum logic [3:0] {
    S_IDLE = 4'd0,
    S_PREP = 4'd1,
    S_LOOK = 4'd2,
    S_RD0  = 4'd3,
    S_RD1  = 4'd4,
    S_MUL  = 4'd5,
    S_ADD  = 4'd6,
    S_GAIN = 4'd7,
    S_SUM  = 4'd8,
    S_OUT  = 4'd9
  } state_t;

  localparam logic signed [VW+16:0] SUM_MAX = 32767;

  state_t                           state;
  voice_t                           v;
  ptr_t                             cnt;  // samples in v's FIFO
  logic                             c_more;  // and more coming
  logic                             c_on;  // v plays
  logic                             c_key;  // its key is down
  logic        [        GAIN_W-1:0] c_gain;
  logic        [        GAIN_W-1:0] c_rel;
  logic signed [              10:0] f;  // the line's fraction: 0 for nearest
  logic        [FRAC_W+STEP_W-10:0] adv;  // frac + step: n = adv / 1024 samples on
  logic        [               3:0] n;
  logic                             last;  // the recording ends after this sample
  logic        [        GAIN_W-1:0] g_next;  // the gain after this sample's release
  logic signed [              15:0] s0;
  logic signed [              16:0] d;  // s[i+1] - s[i]
  logic signed [              27:0] prod;
  logic signed [              15:0] interp;
  logic signed [              32:0] pg;  // the line x the gain
  logic signed [           VW+16:0] sum;

  assign n = adv[FRAC_W+3:FRAC_W];
  assign d = 17'(q) - 17'(s0);

  always_comb begin : _ra
    ra = {v, rd[v][FIFO_AW-1:0]};
    if (state == S_RD1) begin
      ra = {v, rd[v][FIFO_AW-1:0] + 1'b1};
    end
  end : _ra

  assign idle  = (state == S_IDLE);
  assign dp_rd = (state == S_RD0) | (state == S_RD1);
  assign stall = (state == S_LOOK) & c_on & (cnt < ptr_t'(n) + ptr_t'(2)) & c_more;

  // the voice's numbers, the line and the gain, a step a state
  always_ff @(negedge srst_n or posedge clk) begin : _math
    if (srst_n == 1'b0) begin
      c_gain <= '0;
      c_rel  <= '0;
      f      <= '0;
      s0     <= '0;
      prod   <= '0;
      interp <= '0;
      pg     <= '0;
      g_next <= '0;
    end
    else begin
      if (state == S_PREP) begin
        c_gain <= gain[v];
        c_rel  <= cfg[v].rel_step;
        f      <= (cfg[v].nearest == 1'b1) ? 11'sd0 : 11'(frac[v]);
      end
      if (state == S_RD1) begin
        s0 <= q;  // s[i]
      end
      if (state == S_MUL) begin
        prod <= d * f;  // q is s[i+1]
      end
      if (state == S_ADD) begin
        interp <= s0 + 16'((prod + 28'sd512) >>> 10);
      end
      if (state == S_GAIN) begin
        pg     <= interp * $signed({1'b0, c_gain});
        g_next <= (c_key == 1'b1) ? c_gain : (c_gain > c_rel) ? c_gain - c_rel : '0;
      end
    end
  end : _math

  always_ff @(negedge srst_n or posedge clk) begin : _datapath
    if (srst_n == 1'b0) begin
      state  <= S_IDLE;
      v      <= '0;
      cnt    <= '0;
      c_more <= 1'b0;
      c_on   <= 1'b0;
      c_key  <= 1'b0;
      adv    <= '0;
      last   <= 1'b0;
      sum    <= '0;
      done   <= 1'b0;
      sample <= '0;
      for (int i = 0; i < VOICES; i++) begin
        rd[i]   <= '0;
        frac[i] <= '0;
        gain[i] <= '0;
        key[i]  <= 1'b0;
        on[i]   <= 1'b0;
      end
    end
    else begin
      done <= 1'b0;
      unique case (state)
        S_IDLE: begin
          v   <= '0;
          sum <= '0;
          if (tick == 1'b1) begin
            state <= S_PREP;
          end
        end
        S_PREP: begin
          cnt    <= wr[v] - rd[v];
          c_more <= more[v];
          c_on   <= on[v];
          c_key  <= key[v];
          adv    <= (FRAC_W + STEP_W - 9)'(frac[v]) + (FRAC_W + STEP_W - 9)'(cfg[v].step);
          state  <= S_LOOK;
        end
        S_LOOK: begin
          last <= 1'b0;
          if (c_on == 1'b0) begin
            state <= (v == voice_t'(VOICES - 1)) ? S_OUT : S_PREP;
            v     <= v + 1'b1;
          end
          else if (cnt >= ptr_t'(n) + ptr_t'(2)) begin
            state <= S_RD0;
          end
          else if (c_more == 1'b1) begin
            state <= S_PREP;  // wait for the fetcher
          end
          else if (cnt >= ptr_t'(2)) begin
            last  <= 1'b1;  // the recording's last samples
            state <= S_RD0;
          end
          else begin
            on[v] <= 1'b0;
            state <= (v == voice_t'(VOICES - 1)) ? S_OUT : S_PREP;
            v     <= v + 1'b1;
          end
        end
        S_RD0:  state <= S_RD1;
        S_RD1:  state <= S_MUL;
        S_MUL:  state <= S_ADD;
        S_ADD:  state <= S_GAIN;
        S_GAIN: state <= S_SUM;
        S_SUM: begin
          sum     <= sum + (VW + 17)'(pg >>> 16);
          rd[v]   <= rd[v] + ptr_t'(n);
          frac[v] <= adv[FRAC_W-1:0];
          gain[v] <= g_next;
          if ((last == 1'b1) || ((c_key == 1'b0) && (g_next == '0))) begin
            on[v] <= 1'b0;
          end
          state <= (v == voice_t'(VOICES - 1)) ? S_OUT : S_PREP;
          v     <= v + 1'b1;
        end
        default: begin  // S_OUT: saturated, not wrapped
          if (sum > SUM_MAX) begin
            sample <= 16'sd32767;
          end
          else if (sum < -SUM_MAX) begin
            sample <= -16'sd32767;
          end
          else begin
            sample <= 16'(sum);
          end
          done  <= 1'b1;
          state <= S_IDLE;
        end
      endcase

      // the player, between samples
      if (play == 1'b1) begin
        rd[voice]   <= '0;
        frac[voice] <= '0;
        gain[voice] <= {note.level, note.level};
        key[voice]  <= 1'b1;
        on[voice]   <= 1'b1;
      end
      if (change == 1'b1) begin
        gain[voice] <= {note.level, note.level};
      end
      if (stop == 1'b1) begin
        key[voice] <= 1'b0;
      end
    end
  end : _datapath

  always_comb begin : _sounding
    for (int i = 0; i < VOICES; i++) begin
      sounding[i] = on[i];
    end
  end : _sounding

endmodule : synth_wavetable

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
