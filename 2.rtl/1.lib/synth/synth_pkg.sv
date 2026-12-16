// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The synthesizer's numbers and types (lab 15, soundbeeps): what a voice
//   is told, what it keeps, and the constants of the CORDIC.
//
//   A voice: a phase accumulator (the pitch), a waveform from the phase,
//   an ADSR envelope, and its loudness. The controller (the CPU, or a tune
//   player) writes a voice_cfg_t and starts the note; the hardware counts
//   the note's length and plays it to the end.
//
//   The numbers, all fixed point:
//    - phase: 32 bits, a turn is 2**32. f = step x rate / 2**32
//    - a sample: 16 bits, signed, Q15: 32767 is +1.0
//    - the envelope: 22 bits, 0 to ENV_MAX; the VCA takes its top 16
//==========================================================================

package synth_pkg;

  localparam int VOICES = 4;               // voices, played one after the other each sample
  localparam int VW     = $clog2(VOICES);

  // the waveforms; lab 16 adds noise
  typedef enum logic [2:0] {
    WAVE_SQUARE = 3'd0,  // the phase's top bit: +1 or -1 (lab 08's)
    WAVE_SAW    = 3'd1,  // the phase itself: a ramp
    WAVE_TRI    = 3'd2,  // the phase folded: up, then down
    WAVE_PULSE  = 3'd3,  // high while the phase is below the width
    WAVE_SINE   = 3'd4,  // a quarter sine from a table (sine_rom)
    WAVE_CORDIC = 3'd5,  // the sine computed by CORDIC (cordic_sine)
    WAVE_NOISE  = 3'd6,  // lab 16: an LFSR
    WAVE_OFF    = 3'd7   // silence
  } wave_t;

  // a note's envelope: how it rises and falls, and how long the key is down
  typedef struct packed {
    logic [15:0] attack_step;    // [79:64] the rise a sample, to ENV_MAX
    logic [15:0] decay_step;     // [63:48] the fall a sample, to the sustain level
    logic [7:0]  sustain_level;  // [47:40] the level while the key is down: 0 to 255
    logic [15:0] release_step;   // [39:24] the fall a sample once the key is up, to 0
    logic [23:0] length;         // [23:0] samples the key is down; 0: until a stop
  } env_cfg_t;

  // what the controller writes for a voice: a note and its sound
  typedef struct packed {
    logic [31:0] step;   // [130:99] the pitch: the phase's step a sample
    wave_t       wave;   // [98:96]
    logic [7:0]  width;  // [95:88] the pulse: high while phase[31:24] < width
    logic [7:0]  level;  // [87:80] the voice's loudness: 0 to 255 (1.0)
    env_cfg_t    env;    // [79:0]
  } voice_cfg_t;

  //--------------------------------------
  // The envelope: ADSR
  //--------------------------------------
  localparam int               ENV_W   = 22;
  localparam logic [ENV_W-1:0] ENV_MAX = '1;

  typedef enum logic [2:0] {
    ENV_IDLE    = 3'd0,  // silent
    ENV_ATTACK  = 3'd1,  // up to ENV_MAX
    ENV_DECAY   = 3'd2,  // down to the sustain level
    ENV_SUSTAIN = 3'd3,  // held while the key is down
    ENV_RELEASE = 3'd4   // the key is up: down to 0
  } env_stage_t;

  // what a voice keeps from sample to sample
  typedef struct packed {
    logic [31:0]      phase;  // [81:50]
    logic [ENV_W-1:0] level;  // [49:28] the envelope now
    env_stage_t       stage;  // [27:25]
    logic             key;    // [24]   the key is down
    logic [23:0]      left;   // [23:0] samples left with the key down (length > 0)
  } voice_state_t;

  // the sustain level on the envelope's scale
  function automatic logic [ENV_W-1:0] sustain_env(input logic [7:0] s);
    return {s, s, s[7:2]};  // 255: ENV_MAX, 128: half
  endfunction

  // The envelope, one sample on, in two steps of a clock each (108 MHz
  // leaves no time for one long path):
  //   env_prep  the key: start (the key goes down, the attack starts from
  //             the level now: no click), stop or the length passed (up);
  //             and every next level the stage may want: up, down by the
  //             decay, down by the release
  //   env_pick  the stage's choice among them
  typedef struct packed {
    voice_state_t     s;    // [172:91] the state, the key's change made
    logic [ENV_W:0]   up;   // [90:68] level + attack (bit ENV_W: past full)
    logic [ENV_W:0]   dec;  // [67:45] level - decay (bit ENV_W: below 0)
    logic [ENV_W:0]   rel;  // [44:22] level - release (bit ENV_W: below 0)
    logic [ENV_W-1:0] sus;  // [21:0]  the sustain level
  } env_next_t;

  function automatic env_next_t env_prep(
      input voice_state_t v,
      input env_cfg_t     c,
      input logic         start,
      input logic         stop
  );
    env_next_t e;
    e.s = v;
    if (start == 1'b1) begin
      e.s.stage = ENV_ATTACK;
      e.s.key   = 1'b1;
      e.s.left  = c.length;
    end
    else if ((stop == 1'b1) || ((v.key == 1'b1) && (v.left == 24'd1))) begin
      e.s.key  = 1'b0;  // the key goes up: stop, or the length has passed
      e.s.left = '0;
      if (v.stage != ENV_IDLE) begin
        e.s.stage = ENV_RELEASE;
      end
    end
    else if ((v.key == 1'b1) && (v.left != '0)) begin
      e.s.left = v.left - 24'd1;
    end
    e.up  = {1'b0, v.level} + (ENV_W + 1)'(c.attack_step);
    e.dec = {1'b0, v.level} - (ENV_W + 1)'(c.decay_step);
    e.rel = {1'b0, v.level} - (ENV_W + 1)'(c.release_step);
    e.sus = sustain_env(c.sustain_level);
    return e;
  endfunction

  function automatic voice_state_t env_pick(input env_next_t e);
    voice_state_t n;
    n = e.s;
    unique case (e.s.stage)
      ENV_ATTACK: begin  // up to full, then the decay
        if (e.up[ENV_W] == 1'b1) begin
          n.level = ENV_MAX;
          n.stage = ENV_DECAY;
        end
        else begin
          n.level = e.up[ENV_W-1:0];
        end
      end
      ENV_DECAY: begin  // down while above the sustain level
        if ((e.dec[ENV_W] == 1'b0) && (e.dec[ENV_W-1:0] > e.sus)) begin
          n.level = e.dec[ENV_W-1:0];
        end
        else begin
          n.level = e.sus;
          n.stage = ENV_SUSTAIN;
        end
      end
      ENV_SUSTAIN: begin
        n.level = e.sus;
      end
      ENV_RELEASE: begin  // down to 0, then silence
        if ((e.rel[ENV_W] == 1'b0) && (e.rel[ENV_W-1:0] != '0)) begin
          n.level = e.rel[ENV_W-1:0];
        end
        else begin
          n.level = '0;
          n.stage = ENV_IDLE;
        end
      end
      default: begin  // ENV_IDLE
        n.level = '0;
      end
    endcase
    return n;
  endfunction

  //--------------------------------------
  // The waveforms that need no table: from the phase's top 16 bits
  //--------------------------------------
  function automatic logic signed [15:0] wave_simple(
      input wave_t        w,
      input logic  [15:0] p,
      input logic  [7:0]  width
  );
    logic        [14:0] t;
    logic signed [15:0] s;
    t = p[15] ? ~p[14:0] : p[14:0];  // up for half a turn, then down
    unique case (w)
      WAVE_SQUARE: s = p[15] ? -16'sd32767 : 16'sd32767;
      WAVE_SAW:    s = $signed({~p[15], p[14:0]});  // -32768 at 0, up to 32767
      WAVE_TRI:    s = $signed({~t[14], t[13:0], 1'b0});
      WAVE_PULSE:  s = (p[15:8] < width) ? 16'sd32767 : -16'sd32767;
      default:     s = '0;
    endcase
    return s;
  endfunction

  //--------------------------------------
  // CORDIC: the angles it turns by, atan(2**-i), with a turn = 2**20
  //--------------------------------------
  localparam int CORDIC_N = 16;  // steps: about one bit of the sine each
  localparam int ANGLE_W  = 21;  // the angle: a turn is 2**20, and a sign

  function automatic logic [ANGLE_W-1:0] cordic_atan(input int i);
    logic [ANGLE_W-1:0] a;
    unique case (i)
      0:       a = 21'd131072;  // atan(1) = 45 degrees: an eighth of a turn
      1:       a = 21'd77376;
      2:       a = 21'd40884;
      3:       a = 21'd20753;
      4:       a = 21'd10417;
      5:       a = 21'd5213;
      6:       a = 21'd2607;
      7:       a = 21'd1304;
      8:       a = 21'd652;
      9:       a = 21'd326;
      10:      a = 21'd163;
      11:      a = 21'd81;
      12:      a = 21'd41;
      13:      a = 21'd20;
      14:      a = 21'd10;
      default: a = 21'd5;  // 15
    endcase
    return a;
  endfunction

  // the start vector's length: 1 / the gain of the 16 steps (1.6468), on
  // the scale of 32767 x 8 (3 more bits against rounding)
  localparam int CORDIC_X0  = 159183;        // 0.6072529 x 32767 x 8
  localparam int CORDIC_LAT = CORDIC_N + 2;  // clocks from a phase to its sine
  localparam int CORDIC_W   = 20;            // x and y: at most 32767 x 8, a sign, a bit of room

endpackage : synth_pkg

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
