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
//   SUBTRACTIVE = 1 adds lab 16's blocks (soundmath-minus):
//    - noise: WAVE_NOISE, each voice its own LFSR (synth_pkg)
//    - one voice steering the next: voice v follows voice v - 1 (voice 0
//      follows the last), as they stood when the sample began: sync, the
//      phase back to 0 when that voice's phase wrapped; ring, the wave's
//      sign flipped (~w, never an overflow) while that voice's phase is in
//      its upper half (its square wave is low)
//    - the filter: the voices with filt add into a second sum, wet; at
//      S_FILT it goes out clipped (f_x) to the filter, synth_filter, next to
//      this block; the sample is the clipped sum of the other voices and the
//      filter's output (f_y)
//
//   One voice at a time: a sample has thousands of clocks (4480 at
//   24 107 Hz), a voice takes 24 (386 with the serial CORDIC, 54 with
//   ROTATE), so one
//   oscillator, one CORDIC, two multipliers and one envelope serve them
//   all; each voice keeps only its numbers (cfg_r[v], vs[v]). The steps
//   of a voice, a clock each but the wait:
//
//     S_LOAD  its note and state into the working registers (c, cur),
//             its phase 0 for a new note or a hard sync; its orders
//     S_PREP  the phase to the waveforms, the phase one step on; the
//             envelope's first step (env_prep)
//     S_PICK  the envelope's second step (env_pick); the voice's state back
//     S_KEEP  (ENV_PIPE) the voice's state back, a clock after S_PICK
//     S_SINE  (ROTATE) the CORDIC starts: the vector (envelope, 0) turned
//             to the phase
//     S_WAIT  the sines are made (CORDIC, the table): until the rolled,
//             serial or rotating CORDIC is done, or CORDIC_LAT clocks
//     S_VCA   the waveform x the envelope (a multiplier; ROTATE: the CORDIC
//             sine has it already)
//     S_LEVEL x the voice's level (a multiplier)
//     S_PAN   (ROTATE) the CORDIC again: the vector (the voice, 0) turned
//             to its pan
//     S_PANW  until it is done: left = x, right = y
//     S_MIX   added to the sum; the next voice, or S_OUT: the sum clipped
//             to +-32767 (saturated, not wrapped)
//     S_FILT  (SUBTRACTIVE) the filter's sample, about 17 clocks
//
//   ROTATE = 1 (lab 15): one CORDIC, cordic_rotate, used twice a voice.
//   First AM with no multiplier: a CORDIC voice's sine starts at the
//   envelope's length, so it comes out at its loudness. Then the pan: every
//   voice is turned by its pan angle into left and right. Stereo: sample is
//   left, sample_r right; without ROTATE they are the same
//==========================================================================

module synth_voices
  import synth_pkg::*;
#(
    // the CORDIC sine (lab 15 compares it with the table): rolled, one
    // step used 16 times, or pipelined, 16 steps side by side; NONE:
    // WAVE_CORDIC plays the table's sine
    parameter cordic_t CORDIC = CORDIC_ROLLED,

    // lab 16's noise, ring modulation, hard sync and filter; without them,
    // lab 15's synth
    parameter bit SUBTRACTIVE = 1'b0,

    // lab 15: cordic_rotate in place of the CORDIC above, for AM and the pan
    parameter bit ROTATE = 1'b0,

    // lab 16's bonus, timing closure: a pipeline register after env_pick.
    // One more clock a voice, a shorter path
    parameter bit ENV_PIPE = 1'b0
) (
    input  logic                     clk,
    input  logic                     srst_n,

    // the controller: a note for a voice, a clock at most
    input  logic                     play,     // start voice `voice`: cfg is its note
    input  logic                     stop,     // voice `voice`: the key goes up
    input  logic        [    VW-1:0] voice,
    input  voice_cfg_t               cfg,
    output logic        [VOICES-1:0] busy,     // a voice sounds (or will)

    // lab 16's filter (synth_filter), next to the voices: the wet sum out,
    // the filtered sample back. Without SUBTRACTIVE: f_done 1, f_y 0
    output logic                     f_start,  // f_x is here: filter it
    output logic signed [15:0]       f_x,      // the voices routed to the filter
    input  logic                     f_done,
    input  logic signed [15:0]       f_y,

    // the samples
    input  logic                     tick,     // make the next sample (while idle)
    output logic                     idle,
    output logic                     done,     // one clock: sample is new
    output logic signed [15:0]       sample,   // left (ROTATE), or both
    output logic signed [15:0]       sample_r  // right (ROTATE), or sample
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
    S_FILT  = 4'd8,
    S_OUT   = 4'd9,
    S_SINE  = 4'd10,
    S_PAN   = 4'd11,
    S_PANW  = 4'd12,
    S_KEEP  = 4'd13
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
  step_t                     step;
  logic         [    VW-1:0] v;  // the voice now
  logic         [       4:0] wait_cnt;
  // verilator lint_off UNUSEDSIGNAL
  voice_cfg_t                c;  // its note (its sync bit: read from cfg_r at S_LOAD)
  // verilator lint_on UNUSEDSIGNAL
  voice_state_t              cur;  // its state
  logic                      start;  // its orders
  logic                      stop_k;
  logic         [      31:0] phase_next;
  logic                      wrapped;  // phase + step passed a turn
  env_next_t                 e;  // the envelope, half way
  voice_state_t              picked;  // the state a sample on
  voice_state_t              picked_r;  // ENV_PIPE: picked, a clock later

  // lab 16: the voice before (voice 0: the last), as the sample began
  logic         [    VW-1:0] src;
  logic         [VOICES-1:0] src_top;  // its phase in the upper half
  logic         [VOICES-1:0] src_wrap;  // its phase wrapped at its last step
  logic                      synced;  // hard sync: this voice's phase back to 0
  logic                      noise_step;  // the phase passed a 16th of a turn

  assign src        = v - 1'b1;  // wraps: 0 - 1 is the last voice
  assign synced     = SUBTRACTIVE & cfg_r[v].sync & src_wrap[src];
  assign noise_step = (phase_next[31:28] != cur.phase[31:28]);
  assign picked     = env_pick(e);
  assign idle       = (step == S_IDLE);

  //--------------------------------------
  // The waveforms: the simple ones from the phase at once; the sines a few
  // clocks later: the table's 2, CORDIC's CORDIC_LAT
  //--------------------------------------
  // CORDIC takes 20 bits of the phase, the table 10
  localparam int WP_W = (ROTATE | (CORDIC != CORDIC_NONE)) ? 20 : 10;

  logic        [WP_W-1:0] wave_phase;  // the phase's top bits, into the sines
  logic signed [    15:0] simple;  // square, saw, triangle, pulse
  logic signed [    15:0] sine_tab;
  logic signed [    15:0] sine_cordic;
  logic signed [    15:0] w;  // the waveform of this voice
  wave_t                  w_kind;
  logic                   w_ring;  // ring: its sign flipped
  logic        [    15:0] env;  // the envelope's top 16 bits
  logic        [     7:0] lvl;  // the voice's level
  logic signed [    31:0] vca;  // waveform x envelope
  logic signed [    24:0] amp;  // ... x level
  logic signed [    19:0] sum;  // the voices so far: 4 x 32767 fits (ROTATE: the left)
  logic signed [    19:0] sum_r;  // ROTATE: the right
  logic signed [    19:0] wet;  // lab 16: those to the filter
  logic        [     7:0] noise_bits;  // lab 16: 8 of the LFSR's 23 bits

  // the SID's bits: spread out, as bits next to each other would follow
  // one another a step later
  assign noise_bits = SUBTRACTIVE ? {cur.noise[20], cur.noise[18], cur.noise[14], cur.noise[11],
                                     cur.noise[9], cur.noise[5], cur.noise[2], cur.noise[0]} : '0;
  assign f_x = clip16(26'(wet));

  sine_rom u_rom (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (wave_phase[WP_W-1-:10]),
      .sine   (sine_tab)
  );

  // the rolled and the serial CORDIC start once a voice, the clock after
  // S_PREP set wave_phase, and S_WAIT waits for their done: 18 clocks, or
  // 380. The voice waits for its sine, not for a fixed count; a sample has
  // room for 4 x 380. The pipelined one and the table: S_WAIT counts
  // CORDIC_LAT clocks
  logic               sine_ok;  // the sines are out: S_WAIT ends

  // ROTATE: cordic_rotate, twice a voice. At S_SINE the vector is the
  // envelope (Q15: its top 15 bits), turned to the phase: y is the sine at
  // the envelope's loudness. At S_PAN it is the voice's sample, turned to
  // its pan: x left, y right. 23 clocks each
  logic               rot_done;
  logic signed [15:0] rot_x;  // the pan's left (y, the right, is sine_cordic)

  if (ROTATE == 1'b1) begin : g_rotate
    logic               rot_start;
    logic signed [15:0] rot_a;  // the vector's length
    logic        [19:0] rot_angle;

    assign rot_start = (step == S_SINE) | (step == S_PAN);
    assign rot_a     = (step == S_PAN) ? 16'(amp >>> 8)        : $signed({1'b0, env[15:1]});
    assign rot_angle = (step == S_PAN) ? {2'b00, c.pan, 10'd0} : wave_phase;

    cordic_rotate u_cordic (
        .clk    (clk),
        .srst_n (srst_n),
        .start  (rot_start),
        .a      (rot_a),
        .angle  (rot_angle),
        .busy   (  /*LINT:OK*/),  // free again before the next start
        .done   (rot_done),
        .x      (rot_x),
        .y      (sine_cordic)
    );
    assign sine_ok = rot_done;
  end : g_rotate
  else if ((CORDIC == CORDIC_ROLLED) || (CORDIC == CORDIC_SERIAL)) begin : g_folded
    logic cordic_start;
    logic cordic_done;

    assign cordic_start = (step == S_PICK);
    assign sine_ok      = cordic_done;

    if (CORDIC == CORDIC_ROLLED) begin : g_rolled
      cordic_sine_rolled u_cordic (
          .clk    (clk),
          .srst_n (srst_n),
          .start  (cordic_start),
          .phase  (wave_phase),
          .busy   (  /*LINT:OK*/),  // free again before the next voice
          .done   (cordic_done),
          .sine   (sine_cordic)
      );
    end : g_rolled
    else begin : g_serial
      cordic_sine_serial u_cordic (
          .clk    (clk),
          .srst_n (srst_n),
          .start  (cordic_start),
          .phase  (wave_phase),     // held: S_PREP sets it once a voice
          .busy   (  /*LINT:OK*/),
          .done   (cordic_done),
          .sine   (sine_cordic)
      );
    end : g_serial
  end : g_folded
  else begin : g_counted
    assign sine_ok = (wait_cnt == '0);

    if (CORDIC == CORDIC_PIPELINED) begin : g_pipelined
      cordic_sine u_cordic (
          .clk   (clk),
          .phase (wave_phase),
          .sine  (sine_cordic)
      );
    end : g_pipelined
    else begin : g_table
      assign sine_cordic = sine_tab;
    end : g_table
  end : g_counted

  if (ROTATE == 1'b0) begin : g_mono
    assign rot_done = 1'b0;
    assign rot_x    = '0;
  end : g_mono


  // the data path: no reset, every value is written before it is used.
  // c, cur and e pick waveforms and stages, but only of the voice they were
  // just loaded for: the steps (reset) never read them before S_LOAD
  always_ff @(posedge clk) begin : _data
    unique case (step)
      S_LOAD: begin
        c   <= cfg_r[v];
        cur <= vs[v];
        if ((start_r[v] | synced) == 1'b1) begin  // a new note starts at phase 0; hard sync, too
          cur.phase <= '0;
        end
      end
      S_PREP: begin
        e                     <= env_prep(cur, c.env, start, stop_k);
        simple                <= wave_simple(c.wave, cur.phase[31:16], c.width, noise_bits);
        {wrapped, phase_next} <= {1'b0, cur.phase} + {1'b0, c.step};
        lvl                   <= c.level;
      end
      S_PICK: begin
        if (ENV_PIPE == 1'b1) begin
          picked_r <= picked;  // the pipeline register
        end
        else begin
          env <= picked.level[ENV_W-1-:16];
        end
      end
      S_WAIT: begin
        unique case (w_kind)
          WAVE_SINE:   w <= w_ring ? ~sine_tab : sine_tab;
          WAVE_CORDIC: w <= w_ring ? ~sine_cordic : sine_cordic;
          default:     w <= w_ring ? ~simple : simple;
        endcase
      end
      S_VCA: begin
        if (ROTATE && (w_kind == WAVE_CORDIC)) begin
          vca <= {w, 16'd0};  // AM done: the CORDIC started at the envelope's length
        end
        else begin
          vca <= w * $signed({1'b0, env});
        end
      end
      S_LEVEL: begin
        // floor: under 1 LSB low, once a sample, nothing fed back
        amp <= 25'(vca >>> 16) * $signed({1'b0, lvl});
      end
      default: begin
      end
    endcase

    // ENV_PIPE, S_KEEP: env from the pipeline register. Outside the case:
    // without ENV_PIPE, the case is the same as ever
    if ((ENV_PIPE == 1'b1) && (step == S_KEEP)) begin
      env <= picked_r.level[ENV_W-1-:16];
    end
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
      sum_r      <= '0;
      wet        <= '0;
      f_start    <= 1'b0;
      sample     <= '0;
      sample_r   <= '0;
      done       <= 1'b0;
      start      <= 1'b0;
      stop_k     <= 1'b0;
      start_r    <= '0;
      stop_r     <= '0;
      wave_phase <= '0;
      w_kind     <= WAVE_SQUARE;
      w_ring     <= 1'b0;
      src_top    <= '0;
      src_wrap   <= '0;
      for (int i = 0; i < VOICES; i++) begin
        vs[i]       <= '0;
        vs[i].noise <= NOISE_SEED;  // an LFSR of all zeros would stay there
      end
    end
    else begin
      done    <= 1'b0;
      f_start <= 1'b0;
      unique case (step)
        S_IDLE: begin
          v     <= '0;
          sum   <= '0;
          sum_r <= '0;
          wet   <= '0;
          if (tick == 1'b1) begin
            step <= S_LOAD;
            for (int i = 0; i < VOICES; i++) begin
              src_top[i]  <= vs[i].phase[31];
              src_wrap[i] <= vs[i].wrap;
            end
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
          wave_phase <= cur.phase[31-:WP_W];
          w_kind     <= c.wave;
          w_ring     <= SUBTRACTIVE & c.ring & src_top[src];
          step       <= S_PICK;
        end
        S_PICK: begin
          if (ENV_PIPE == 1'b1) begin
            step <= S_KEEP;  // picked waits a clock in picked_r
          end
          else begin
            vs[v]       <= picked;
            vs[v].phase <= phase_next;
            if (SUBTRACTIVE == 1'b1) begin
              vs[v].wrap <= wrapped;
              if (noise_step == 1'b1) begin
                vs[v].noise <= lfsr_next(cur.noise);
              end
            end
            wait_cnt <= 5'(CORDIC_LAT - 1);
            step     <= ROTATE ? S_SINE : S_WAIT;
          end
        end
        S_SINE: begin  // ROTATE: the CORDIC starts (env is in)
          step <= S_WAIT;
        end
        S_WAIT: begin
          wait_cnt <= wait_cnt - 5'd1;
          if (sine_ok == 1'b1) begin
            step <= S_VCA;
          end
        end
        S_VCA: begin
          step <= S_LEVEL;
        end
        S_LEVEL: begin
          step <= ROTATE ? S_PAN : S_MIX;
        end
        S_PAN: begin  // ROTATE: the CORDIC starts again (amp is in)
          step <= S_PANW;
        end
        S_PANW: begin
          if (rot_done == 1'b1) begin
            step <= S_MIX;
          end
        end
        S_MIX: begin
          // filt: to the filter (wet); else straight to the mix (dry).
          // ROTATE: the pan's left and right
          // amp / 256, floor: under 1 LSB low a voice, nothing fed back
          sum   <= sum + ((SUBTRACTIVE & c.filt) ? '0 : (ROTATE ? 20'(rot_x) : 20'(amp >>> 8)));
          sum_r <= sum_r + (ROTATE ? 20'(sine_cordic) : '0);
          wet   <= wet + ((SUBTRACTIVE & c.filt) ? 20'(amp >>> 8) : '0);
          if (v == VW'(VOICES - 1)) begin
            f_start <= SUBTRACTIVE;
            step    <= SUBTRACTIVE ? S_FILT : S_OUT;
          end
          else begin
            v    <= v + 1'b1;
            step <= S_LOAD;
          end
        end
        S_FILT: begin  // the filter's sample
          if ((f_start == 1'b0) && (f_done == 1'b1)) begin
            step <= S_OUT;
          end
        end
        S_OUT: begin  // the sum clipped: saturated, not wrapped
          sample   <= clip16(26'(sum) + 26'(f_y));
          sample_r <= ROTATE ? clip16(26'(sum_r)) : clip16(26'(sum) + 26'(f_y));
          done     <= 1'b1;
          step     <= S_IDLE;
        end
        default: begin
          step <= S_IDLE;
        end
      endcase

      // ENV_PIPE, S_KEEP: S_PICK's write-back, a clock later, from the
      // pipeline register. Outside the case, after its default: without
      // ENV_PIPE, the case is the same as ever
      if ((ENV_PIPE == 1'b1) && (step == S_KEEP)) begin
        vs[v]       <= picked_r;
        vs[v].phase <= phase_next;
        if (SUBTRACTIVE == 1'b1) begin
          vs[v].wrap <= wrapped;
          if (noise_step == 1'b1) begin
            vs[v].noise <= lfsr_next(cur.noise);
          end
        end
        wait_cnt <= 5'(CORDIC_LAT - 1);
        step     <= ROTATE ? S_SINE : S_WAIT;
      end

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
