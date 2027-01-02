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
//   Both parts look at one voice at a time. So a voice's numbers sit in
//   small RAMs, a word a voice, not in flip-flops: a RAM read picks the
//   voice, no wide mux. LUT RAM, its read at once (asynchronous). Each RAM
//   has one writer a clock: the player between samples, else the fetcher
//   or the datapath. Flip-flops keep only a bit a voice: on, key, more.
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
    parameter int VOICES  = 8,  // 2 or more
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

  localparam voice_t LAST_V = voice_t'(VOICES - 1);

  // the fetcher's part of a note: its recording, but the start
  typedef struct packed {
    saddr_t loop_start;  // [66:45]
    saddr_t loop_end;    // [44:23]
    saddr_t stop;        // [22:1]
    logic   loop;        // [0]
  } wt_loop_t;

  // the datapath's: the release and the stairs
  typedef struct packed {
    logic [GAIN_W-1:0] rel_step;  // [16:1]
    logic              nearest;   // [0]
  } wt_fade_t;

  // the datapath's place: the FIFO's read pointer, the fraction
  typedef struct packed {
    ptr_t              rd;
    logic [FRAC_W-1:0] frac;
  } wt_pos_t;

  //--------------------------------------
  // A bit a voice, in flip-flops: all voices at once (sounding)
  //--------------------------------------
  logic [VOICES-1:0] on;  // plays
  logic [VOICES-1:0] key;  // its key is down
  logic [VOICES-1:0] more;  // more to fetch

  //--------------------------------------
  // A word a voice, in LUT RAM, no reset: play writes each before use.
  // Two copies of a pointer both sides read. A struct's RAM holds its
  // bits, the struct comes with the read: Gowin makes no RAM of an array
  // of structs. The comments: who writes, what
  //--------------------------------------
  logic [$bits(wt_loop_t)-1:0] loops[VOICES];  // play
  saddr_t f_addr[VOICES];  // play, fetcher: the next address
  ptr_t wr_f[VOICES];  // play, fetcher: the write pointer
  ptr_t wr_d[VOICES];  //   its copy, the datapath's
  ptr_t rd_f[VOICES];  // play, datapath: the read pointer, the fetcher's
  logic [$bits(wt_pos_t)-1:0] pos[VOICES];  // play, datapath: the read pointer, the fraction
  wstep_t steps[VOICES];  // play, change
  logic [$bits(wt_fade_t)-1:0] fades[VOICES];  // play
  logic [GAIN_W-1:0] gains[VOICES];  // play, change, datapath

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

  //--------------------------------------
  // The fetcher: round robin, a voice with room for a word gets one
  //   F_PICK  voice fp: playing, more to fetch, room for two samples? Ask.
  //           Its address and pointer into registers, wanted or not
  //   F_WAIT  the memory's answer
  //   F_PUSH  a sample of the word into the FIFO, when the datapath is not
  //           reading it and the player not writing; the next address:
  //           the loop's start after its end, or the end
  //   F_NEXT  a clock for the next address's checks; then the word's
  //           other sample, if it plays next, or the next voice
  // Each clock, a step ahead: where fa goes next (nx, lb, ae). F_NEXT
  // gives them time to catch up
  //--------------------------------------
  typedef enum logic [1:0] {
    F_PICK = 2'd0,
    F_WAIT = 2'd1,
    F_PUSH = 2'd2,
    F_NEXT = 2'd3
  } fetch_t;

  fetch_t          fstate;
  voice_t          fp;  // the voice looked at
  voice_t          fv;  // the voice fetched for
  saddr_t          fa;  // its address
  ptr_t            fw;  // its write pointer
  wt_loop_t        fs;  // its recording: the loop, the end (a read of loops)
  logic            want;  // fp: playing, more to fetch, room for a word
  logic            push;  // a sample into fv's FIFO
  logic            stale;  // a new note came: the word is the old note's
  logic     [31:0] word;
  saddr_t          nx;  // the address after fa
  logic            lb;  // fa is the loop's last sample
  logic            ae;  // fa is the recording's last sample
  logic            second;  // the word's other sample plays next

  assign mem_vld  = (fstate == F_WAIT);
  assign mem_addr = fa[SAW-1:1];

  assign want     = on[fp] & more[fp] & ((wr_f[fp] - rd_f[fp]) <= ptr_t'(DEPTH - 2));
  assign push     = (fstate == F_PUSH) & ~dp_rd & ~play & ~stale;

  assign f_we     = push;
  assign f_wa     = {fv, fw[FIFO_AW-1:0]};
  assign f_wd     = fa[0] ? word[31:16] : word[15:0];
  assign fs       = loops[fv];

  always_ff @(negedge srst_n or posedge clk) begin : _ahead
    if (srst_n == 1'b0) begin
      nx <= '0;
      lb <= 1'b0;
      ae <= 1'b0;
    end
    else begin
      lb <= fs.loop & (fa + 1'b1 == fs.loop_end);
      ae <= ~fs.loop & (fa + 1'b1 == fs.stop);
      nx <= (fs.loop & (fa + 1'b1 == fs.loop_end)) ? fs.loop_start : fa + 1'b1;
    end
  end : _ahead

  always_ff @(negedge srst_n or posedge clk) begin : _fetch
    if (srst_n == 1'b0) begin
      fstate <= F_PICK;
      fp     <= '0;
      fv     <= '0;
      fa     <= '0;
      fw     <= '0;
      stale  <= 1'b0;
      second <= 1'b0;
      word   <= '0;
      more   <= '0;
    end
    else begin
      unique case (fstate)
        F_PICK: begin
          fp    <= (fp == LAST_V) ? '0 : fp + 1'b1;
          fv    <= fp;
          fa    <= f_addr[fp];
          fw    <= wr_f[fp];
          stale <= 1'b0;
          if ((want == 1'b1) && !((play == 1'b1) && (voice == fp))) begin
            fstate <= F_WAIT;
          end
        end
        F_WAIT: begin
          if (mem_rdy == 1'b1) begin
            word   <= mem_rdat;
            fstate <= F_PUSH;
          end
        end
        F_PUSH: begin  // the sample at fa, unless the datapath reads or the player writes
          if ((dp_rd == 1'b0) && (play == 1'b0)) begin
            fa <= nx;
            if (stale == 1'b0) begin
              fw       <= fw + 1'b1;
              more[fv] <= ~ae;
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
        more[voice] <= 1'b1;
      end
    end
  end : _fetch

  // the fetcher's RAMs: the player first, else a push
  always_ff @(posedge clk) begin : _fetch_ram
    if (play == 1'b1) begin
      loops[voice] <= {
        note.sound.loop_start, note.sound.loop_end, note.sound.stop, note.sound.loop
      };
      f_addr[voice] <= note.sound.start;
      wr_f[voice] <= '0;
      wr_d[voice] <= '0;
    end
    else if (push == 1'b1) begin
      f_addr[fv] <= nx;
      wr_f[fv]   <= fw + 1'b1;
      wr_d[fv]   <= fw + 1'b1;
    end
  end : _fetch_ram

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
  ptr_t                             c_rd;  // its read pointer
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
  logic                             moved;  // S_SUM: v's place and gain move on
  wt_pos_t                          vp;  // v's place (a read of pos)
  wt_fade_t                         vf;  // its fade (a read of fades)

  assign n     = adv[FRAC_W+3:FRAC_W];
  assign d     = 17'(q) - 17'(s0);
  assign moved = (state == S_SUM);
  assign vp    = pos[v];
  assign vf    = fades[v];

  always_comb begin : _ra
    ra = {v, c_rd[FIFO_AW-1:0]};
    if (state == S_RD1) begin
      ra = {v, c_rd[FIFO_AW-1:0] + 1'b1};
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
        c_gain <= gains[v];
        c_rel  <= vf.rel_step;
        f      <= (vf.nearest == 1'b1) ? 11'sd0 : 11'(vp.frac);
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
      c_rd   <= '0;
      c_more <= 1'b0;
      c_on   <= 1'b0;
      c_key  <= 1'b0;
      adv    <= '0;
      last   <= 1'b0;
      sum    <= '0;
      done   <= 1'b0;
      sample <= '0;
      key    <= '0;
      on     <= '0;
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
          cnt    <= wr_d[v] - vp.rd;
          c_rd   <= vp.rd;
          c_more <= more[v];
          c_on   <= on[v];
          c_key  <= key[v];
          adv    <= (FRAC_W + STEP_W - 9)'(vp.frac) + (FRAC_W + STEP_W - 9)'(steps[v]);
          state  <= S_LOOK;
        end
        S_LOOK: begin
          last <= 1'b0;
          if (c_on == 1'b0) begin
            state <= (v == LAST_V) ? S_OUT : S_PREP;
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
            state <= (v == LAST_V) ? S_OUT : S_PREP;
            v     <= v + 1'b1;
          end
        end
        S_RD0:  state <= S_RD1;
        S_RD1:  state <= S_MUL;
        S_MUL:  state <= S_ADD;
        S_ADD:  state <= S_GAIN;
        S_GAIN: state <= S_SUM;
        S_SUM: begin
          // floor: under 1 LSB low a voice, nothing fed back
          sum <= sum + (VW + 17)'(pg >>> 16);
          if ((last == 1'b1) || ((c_key == 1'b0) && (g_next == '0))) begin
            on[v] <= 1'b0;
          end
          state <= (v == LAST_V) ? S_OUT : S_PREP;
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
        key[voice] <= 1'b1;
        on[voice]  <= 1'b1;
      end
      if (stop == 1'b1) begin
        key[voice] <= 1'b0;
      end
    end
  end : _datapath

  // the datapath's RAMs: the player, between samples; else S_SUM
  always_ff @(posedge clk) begin : _dp_ram
    if (play == 1'b1) begin
      pos[voice]   <= '0;
      rd_f[voice]  <= '0;
      steps[voice] <= note.step;
      fades[voice] <= {note.rel_step, note.nearest};
      gains[voice] <= {note.level, note.level};
    end
    else if (change == 1'b1) begin
      steps[voice] <= note.step;
      gains[voice] <= {note.level, note.level};
    end
    else if (moved == 1'b1) begin
      pos[v]   <= {c_rd + ptr_t'(n), adv[FRAC_W-1:0]};
      rd_f[v]  <= c_rd + ptr_t'(n);
      gains[v] <= g_next;
    end
  end : _dp_ram

  assign sounding = on;

endmodule : synth_wavetable

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
