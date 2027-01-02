// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The synthesizer's numbers and types (lab 15, soundbeeps; lab 16,
//   soundmath-minus; lab 17, soundmath-plus): what a voice is told, what it
//   keeps, the constants of the CORDIC, the noise and the filter; the
//   partials of additive synthesis.
//
//   A voice: a phase accumulator (the pitch), a waveform from the phase,
//   an ADSR envelope, and its loudness. The controller (the CPU, or a tune
//   player) writes a voice_cfg_t and starts the note; the hardware counts
//   the note's length and plays it to the end. Lab 16 adds noise (an LFSR),
//   one voice steering the next (ring modulation, hard sync) and a filter
//   for the voices routed to it.
//
//   The numbers, all fixed point:
//    - phase: 32 bits, a turn is 2**32. f = step x rate / 2**32
//    - a sample: 16 bits, signed, Q15: 32767 is +1.0
//    - the envelope: 22 bits, 0 to ENV_MAX; the VCA takes its top 16
//==========================================================================

package synth_pkg;

  localparam int VOICES = 4;               // voices, played one after the other each sample
  localparam int VW     = $clog2(VOICES);

  // the waveforms
  typedef enum logic [2:0] {
    WAVE_SQUARE = 3'd0,  // the phase's top bit: +1 or -1 (lab 08's)
    WAVE_SAW    = 3'd1,  // the phase itself: a ramp
    WAVE_TRI    = 3'd2,  // the phase folded: up, then down
    WAVE_PULSE  = 3'd3,  // high while the phase is below the width
    WAVE_SINE   = 3'd4,  // a quarter sine from a table (sine_rom)
    WAVE_CORDIC = 3'd5,  // the sine computed by CORDIC (cordic_sine)
    WAVE_NOISE  = 3'd6,  // lab 16: 8 bits of an LFSR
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
    logic [7:0]  pan;    // [141:134] lab 15, ROTATE: pan x 90 / 256 degrees, 0 left, 128 the middle
    logic [31:0] step;   // [133:102] the pitch: the phase's step a sample
    wave_t       wave;   // [101:99]
    logic [7:0]  width;  // [98:91] the pulse: high while phase[31:24] < width
    logic [7:0]  level;  // [90:83] the voice's loudness: 0 to 255 (1.0)
    logic        ring;   // [82]    lab 16: the wave's sign flipped while the voice before is high
    logic        sync;   // [81]    lab 16: the phase back to 0 when the voice before wraps
    logic        filt;   // [80]    lab 16: through the filter
    env_cfg_t    env;    // [79:0]
  } voice_cfg_t;

  //--------------------------------------
  // The note table, at eduSOC's rate, 108 MHz / (64 x 70) = 24 107.14 Hz.
  // An oscillator adds step to its phase each sample, so
  //
  //   f = step x 24 107.14 / 2**32        step = f x 2**32 / 24 107.14
  //
  // The table holds the 12 steps of the top octave (C9 to B9); an octave
  // lower is half the step, one shift right. The lab chips' tune players
  // use it; in eduSOC the CPU computes it (voices.h)
  //--------------------------------------
  // a note: an octave (4: C4 is middle C) and a semitone (0 C ... 11 B)
  typedef struct packed {
    logic [3:0] octave;  // [7:4]
    logic [3:0] semi;    // [3:0]
  } pitch_t;

  // the top octave, C9 to B9: round(f x 2**32 / 24 107.14). f = 440 x
  // 2**((n - 69) / 12) for the MIDI note n: each semitone 2**(1/12) above
  // the one before
  function automatic logic [31:0] top_step(input logic [3:0] semi);
    logic [31:0] s;
    unique case (semi)
      4'd0:    s = 32'd1491572191;  // C9  8372.02 Hz
      4'd1:    s = 32'd1580265689;
      4'd2:    s = 32'd1674233177;  // D9
      4'd3:    s = 32'd1773788262;
      4'd4:    s = 32'd1879263201;  // E9
      4'd5:    s = 32'd1991010006;  // F9
      4'd6:    s = 32'd2109401622;
      4'd7:    s = 32'd2234833170;  // G9
      4'd8:    s = 32'd2367723265;
      4'd9:    s = 32'd2508515417;  // A9 14 080 Hz: A4 x 32
      4'd10:   s = 32'd2657679506;
      default: s = 32'd2815713354;  // B9
    endcase
    return s;
  endfunction

  // a note's step: the top octave's, one shift right an octave down.
  // Floor: at most 1 off a step of 2**21 or more, below 1 ppm flat.
  // Octaves 10 to 15 play as 9: the shift would wrap
  function automatic logic [31:0] note_step(input pitch_t p);
    logic [3:0] oct;
    oct = (p.octave > 4'd9) ? 4'd9 : p.octave;
    return top_step(p.semi) >> (4'd9 - oct);
  endfunction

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

  localparam int NOISE_W = 23;  // the LFSR, the SID's: 2**23 - 1 states

  // what a voice keeps from sample to sample
  typedef struct packed {
    logic [31:0]        phase;  // [105:74]
    logic [ENV_W-1:0]   level;  // [73:52] the envelope now
    env_stage_t         stage;  // [51:49]
    logic               key;    // [48]    the key is down
    logic [23:0]        left;   // [47:24] samples left with the key down (length > 0)
    logic               wrap;   // [23]    lab 16: the phase wrapped at its last step
    logic [NOISE_W-1:0] noise;  // [22:0]  lab 16: the LFSR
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
    voice_state_t     s;    // [196:91] the state, the key's change made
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
  // Noise (lab 16): the SID's LFSR, 23 bits, x**23 + x**18 + 1: the bit
  // shifted in is bit 22 xor bit 17. It never holds all zeros, and walks
  // through the other 2**23 - 1 states before it repeats. A voice shifts
  // its LFSR each time its phase passes a 16th of a turn, at most once a
  // sample: a low note, a dark noise; a high one, white
  //--------------------------------------
  localparam logic [NOISE_W-1:0] NOISE_SEED = 23'h7FFFF8;  // the SID's after a reset

  function automatic logic [NOISE_W-1:0] lfsr_next(input logic [NOISE_W-1:0] r);
    return {r[NOISE_W-2:0], r[22] ^ r[17]};
  endfunction

  //--------------------------------------
  // The waveforms that need no table: from the phase's top 16 bits, and
  // the noise: 8 bits of the voice's LFSR (lab 16), the sample's top byte
  //--------------------------------------
  function automatic logic signed [15:0] wave_simple(
      input wave_t        w,
      input logic  [15:0] p,
      input logic  [7:0]  width,
      input logic  [7:0]  noise
  );
    logic        [14:0] t;
    logic signed [15:0] s;
    t = p[15] ? ~p[14:0] : p[14:0];  // up for half a turn, then down
    unique case (w)
      WAVE_SQUARE: s = p[15] ? -16'sd32767 : 16'sd32767;
      WAVE_SAW:    s = $signed({~p[15], p[14:0]});  // -32768 at 0, up to 32767
      WAVE_TRI:    s = $signed({~t[14], t[13:0], 1'b0});
      WAVE_PULSE:  s = (p[15:8] < width) ? 16'sd32767 : -16'sd32767;
      WAVE_NOISE:  s = $signed({noise, 8'h00});
      default:     s = '0;
    endcase
    return s;
  endfunction

  //--------------------------------------
  // The filter (lab 16): one for all voices, on the sum of the voices
  // routed to it (voice_cfg_t.filt). Two kinds on the same input, a mode
  // bit each, their outputs added (low + high: a notch):
  //   lp1    a one-pole low-pass:  y += a (x - y)
  //   low, band, high: a state-variable filter (Chamberlin), two
  //          integrators in a loop:
  //            low  += f band
  //            high  = x - low - q band
  //            band += f high
  // cutoff: f = 2 sin(pi fc / rate) and a = 1 - exp(-2 pi fc / rate),
  // both about 2 pi fc / rate; one number for both, 2**16 is 1.0.
  // damping: q = 1/Q = damping / 128; a small q, a high peak at fc.
  //
  // Stable while q > 0 and f**2 + 2 f q < 4 (the poles inside the unit
  // circle); q = 0 rings forever: an oscillator. The filter keeps its
  // numbers inside the limits below (filter_limit), whatever is asked:
  // f <= 0.875 and 1/16 <= q <= 1.5 give f**2 + 2 f q <= 3.39
  //--------------------------------------
  typedef struct packed {
    logic lp1;   // [3]   the one-pole low-pass
    logic low;   // [2]   the SVF's low-pass
    logic band;  // [1]   band-pass
    logic high;  // [0]   high-pass
  } filter_mode_t;

  typedef struct packed {
    logic [15:0]  cutoff;   // [27:12] f (and a) x 2**16
    logic [7:0]   damping;  // [11:4] q x 128
    filter_mode_t mode;     // [3:0]
  } filter_cfg_t;

  localparam logic [15:0] F_MAX = 16'd57344;  // 0.875: fc up to 3474 Hz at 24 107 Hz
  localparam logic [ 7:0] Q_MIN = 8'd8;       // q = 1/16: a peak of 16 x (24 dB) at most
  localparam logic [ 7:0] Q_MAX = 8'd192;     // q = 1.5: Q 0.67, no peak

  function automatic filter_cfg_t filter_limit(input filter_cfg_t c);
    filter_cfg_t l;
    l = c;
    if (c.cutoff > F_MAX) begin
      l.cutoff = F_MAX;
    end
    if (c.damping < Q_MIN) begin
      l.damping = Q_MIN;
    end
    else if (c.damping > Q_MAX) begin
      l.damping = Q_MAX;
    end
    return l;
  endfunction

  // a sum to a 16-bit sample: clipped at +-32767, never wrapped
  function automatic logic signed [15:0] clip16(input logic signed [25:0] v);
    logic signed [15:0] s;
    if (v > 26'sd32767) begin
      s = 16'sd32767;
    end
    else if (v < -26'sd32767) begin
      s = -16'sd32767;
    end
    else begin
      s = 16'(v);
    end
    return s;
  endfunction

  //--------------------------------------
  // Additive synthesis (lab 17): a sound built from partials, sines each
  // at its own pitch and loudness. A partial follows a note, a voice:
  //   its step = the note's step x ratio / 1024, plus detune x 256
  // Each partial has its own envelope, so the high ones can die first.
  // One datapath computes them one after the other (synth_additive)
  //--------------------------------------
  localparam int PARTIALS = 32;  // 7 clocks each: 224 of a sample's 4480
  typedef logic [$clog2(PARTIALS)-1:0] part_t;  // a partial's number

  // a partial's envelope: lab 15's ADSR, without the length (the note's)
  typedef struct packed {
    logic [15:0] attack_step;    // [55:40]
    logic [15:0] decay_step;     // [39:24]
    logic [7:0]  sustain_level;  // [23:16]
    logic [15:0] release_step;   // [15:0]
  } part_env_t;

  // what the controller writes for a partial
  typedef struct packed {
    logic [VW-1:0]      voice;   // [100:99] the note it follows
    wave_t              wave;    // [98:96] WAVE_SINE; lab 15's square or saw, to compare
    logic [15:0]        ratio;   // [95:80] its pitch: the note's x ratio / 1024
    logic signed [15:0] detune;  // [79:64] x 256 added to the step: 1 Hz is 696
    logic [7:0]         gain;    // [63:56] its loudness: 0 to 255 (1.0)
    part_env_t          env;     // [55:0]
  } partial_cfg_t;

  // what a partial keeps from sample to sample
  typedef struct packed {
    logic [31:0]      phase;  // [56:25]
    logic [ENV_W-1:0] level;  // [24:3] the envelope now
    env_stage_t       stage;  // [2:0]
  } partial_state_t;

  // a partial's envelope as lab 15's: the note counts the length
  function automatic env_cfg_t part_env(input part_env_t e);
    env_cfg_t c;
    c.attack_step   = e.attack_step;
    c.decay_step    = e.decay_step;
    c.sustain_level = e.sustain_level;
    c.release_step  = e.release_step;
    c.length        = '0;
    return c;
  endfunction

  // a partial's state as a voice's, for env_prep and env_pick: no key of
  // its own (its note has it), no noise
  function automatic voice_state_t part_state(input partial_state_t s);
    voice_state_t v;
    v       = '0;
    v.phase = s.phase;
    v.level = s.level;
    v.stage = s.stage;
    return v;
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

  // the same steps, built three ways (lab 15): all 16 side by side, one
  // used 16 times, or one a bit wide used 16 x 21 times
  typedef enum logic [1:0] {
    CORDIC_NONE      = 2'd0,  // none: WAVE_CORDIC plays the table's sine
    CORDIC_ROLLED    = 2'd1,  // one stage: a sine every 17 clocks (cordic_sine_rolled)
    CORDIC_PIPELINED = 2'd2,  // 16 stages: a sine every clock (cordic_sine)
    CORDIC_SERIAL    = 2'd3   // a bit a clock: a sine every 379 clocks (cordic_sine_serial)
  } cordic_t;

  // the first step: the phase (a turn is 2**20) as an angle, folded into
  // -90 to +90 degrees, where the steps reach: sin(180 - a) = sin(a)
  function automatic logic signed [ANGLE_W-1:0] cordic_fold(input logic [19:0] phase);
    logic signed [ANGLE_W-1:0] a;
    logic signed [ANGLE_W-1:0] z;
    a = ANGLE_W'($signed(phase));  // -180 to +180 degrees
    if (a >= ANGLE_W'(2 ** 18)) begin  // 90 degrees
      z = ANGLE_W'(2 ** 19) - a;  // 180 - a
    end
    else if (a < -ANGLE_W'(2 ** 18)) begin
      z = -ANGLE_W'(2 ** 19) - a;  // -180 - a
    end
    else begin
      z = a;
    end
    return z;
  endfunction

  // y / 8, rounded, back to 16 bits: 32767.5 rounds to 32768, one too many
  function automatic logic signed [15:0] cordic_clip(input logic signed [CORDIC_W-4:0] r);
    logic signed [15:0] s;
    if (r > 32767) begin
      s = 16'sd32767;
    end
    else if (r < -32767) begin
      s = -16'sd32767;
    end
    else begin
      s = 16'(r);
    end
    return s;
  endfunction

  // the last step: y back to Q15 (y / 8, rounded), kept within +-32767
  function automatic logic signed [15:0] cordic_out(input logic signed [CORDIC_W-1:0] y);
    return cordic_clip((CORDIC_W - 3)'((y + CORDIC_W'(4)) >>> 3));
  endfunction

endpackage : synth_pkg

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
