// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 16, soundmath-minus: the numbers of the lab, its five sounds, the
//   filter's sweep and the tune.
//
//   The sample rate: eduSOC's, 108 MHz / (64 x 70) = 24 107.14 Hz, as lab
//   15. The note table is synth_pkg's (note_step).
//==========================================================================

package lab_16_pkg;

  import synth_pkg::*;

  localparam int BCLK_HALF = 70;    // 24 107 Hz, as eduSOC
  localparam int UNIT      = 3929;  // a beat's quarter in samples: 163 ms, the song's

  //--------------------------------------
  // The sounds. A voice steers the next one: voice 2 follows voice 1
  // (sync), voice 3 follows voice 2 (ring)
  //--------------------------------------
  typedef enum logic [2:0] {
    SND_LEAD = 3'd0,  // the tune: a saw through the filter, swept (the "wah")
    SND_BASS = 3'd1,  // a pulse through the filter
    SND_SYNC = 3'd2,  // a saw, hard-synced to the voice before: the bass's pitch, its own color
    SND_RING = 3'd3,  // a triangle, ring-modulated by the voice before: a bell
    SND_HAT  = 3'd4   // noise, short: a hi-hat
  } sound_t;

  // a sound's waveform, routing and envelope; the player adds the pitch
  // and the length. Rates on the envelope's scale, 2**22 a full swing
  function automatic voice_cfg_t patch(input sound_t s);
    voice_cfg_t c;
    c       = '0;
    c.width = 8'd64;  // the pulse: a quarter of the period high
    unique case (s)
      SND_LEAD: begin
        c.wave              = WAVE_SAW;
        c.filt              = 1'b1;
        c.level             = 8'd160;
        c.env.attack_step   = 16'd58254;  // 3 ms up
        c.env.decay_step    = 16'd1000;  // to the sustain level in 50 ms
        c.env.sustain_level = 8'd192;
        c.env.release_step  = 16'd5800;  // 30 ms
      end
      SND_BASS: begin
        c.wave              = WAVE_PULSE;
        c.filt              = 1'b1;
        c.level             = 8'd128;
        c.env.attack_step   = 16'd17399;  // 10 ms up
        c.env.decay_step    = 16'd2000;
        c.env.sustain_level = 8'd200;
        c.env.release_step  = 16'd3480;  // 50 ms
      end
      SND_SYNC: begin
        c.wave              = WAVE_SAW;
        c.sync              = 1'b1;
        c.level             = 8'd72;
        c.env.attack_step   = 16'd17399;
        c.env.decay_step    = 16'd2000;
        c.env.sustain_level = 8'd200;
        c.env.release_step  = 16'd3480;
      end
      SND_RING: begin
        c.wave              = WAVE_TRI;
        c.ring              = 1'b1;
        c.level             = 8'd72;
        c.env.attack_step   = 16'd58254;
        c.env.decay_step    = 16'd300;  // a bell: it dies away
        c.env.sustain_level = 8'd0;
        c.env.release_step  = 16'd3480;
      end
      default: begin  // SND_HAT
        c.wave              = WAVE_NOISE;
        c.level             = 8'd96;
        c.env.attack_step   = 16'd65535;  // at once
        c.env.decay_step    = 16'd6000;  // 30 ms down to nothing
        c.env.sustain_level = 8'd0;
        c.env.release_step  = 16'd6000;
      end
    endcase
    return c;
  endfunction

  //--------------------------------------
  // The filter: S1 picks the mode, S2 the resonance; the player sweeps
  // the cutoff up and down between these (synth_pkg: f x 2**16)
  //--------------------------------------
  localparam logic [15:0] SWEEP_LO    = 16'd4096;   // f 0.0625: 240 Hz
  localparam logic [15:0] SWEEP_HI    = 16'd40960;  // f 0.625: 2440 Hz
  localparam int          SWEEP_UNITS = 8;          // up and down again in about 8 units
  localparam logic [ 7:0] DAMP_SOFT   = 8'd90;      // q 0.7: Q 1.4, a soft corner
  localparam logic [ 7:0] DAMP_PEAK   = 8'd16;      // q 0.125: Q 8, a peak 8 x

  // S1: the filter modes, in turn (filter_mode_t: lp1, low, band, high)
  localparam int          MODES       = 5;

  function automatic filter_mode_t mode_of(input logic [2:0] i);
    filter_mode_t m;
    unique case (i)
      3'd0:    m = '{lp1: 1'b0, low: 1'b1, band: 1'b0, high: 1'b0};  // low-pass (SVF)
      3'd1:    m = '{lp1: 1'b0, low: 1'b0, band: 1'b1, high: 1'b0};  // band-pass
      3'd2:    m = '{lp1: 1'b0, low: 1'b0, band: 1'b0, high: 1'b1};  // high-pass
      3'd3:    m = '{lp1: 1'b0, low: 1'b1, band: 1'b0, high: 1'b1};  // notch: low + high
      default: m = '{lp1: 1'b1, low: 1'b0, band: 1'b0, high: 1'b0};  // one-pole low-pass
    endcase
    return m;
  endfunction

  //--------------------------------------
  // The tune: the first line of "Sto cu, majko" (lab 08's first song), a
  // swept lead; then four bars SID style: a bass, a synced saw and a ring
  // bell on the chord, a hi-hat on each unit. A step: a voice plays a note
  // with a sound, its key down for `hold` units; the next step `after`
  // units later (0: at once). A rest plays nothing
  //--------------------------------------
  typedef struct packed {
    logic       rest;   // [21]
    logic [1:0] voice;  // [20:19]
    sound_t     sound;  // [18:16]
    pitch_t     pitch;  // [15:8]
    logic [3:0] hold;   // [7:4]
    logic [3:0] after;  // [3:0]
  } tune_step_t;

  localparam int TUNE_LEN = 40;
  localparam int TUNE_W   = $clog2(TUNE_LEN);

  // a bar: the bass, its synced saw, the ring bell, then 4 hi-hats. The
  // synced saw is set a minor tenth (2.38 x) over the bass: it sounds at
  // the bass's pitch, each period cut short where its own would go on
  function automatic tune_step_t bar(
      input logic   [2:0] k,
      input pitch_t       bass,
      input pitch_t       sync,
      input pitch_t       bell
  );
    tune_step_t t;
    unique case (k)
      3'd0:    t = '{1'b0, 2'd1, SND_BASS, bass, 4'd4, 4'd0};
      3'd1:    t = '{1'b0, 2'd2, SND_SYNC, sync, 4'd4, 4'd0};
      3'd2:    t = '{1'b0, 2'd3, SND_RING, bell, 4'd4, 4'd0};
      default: t = '{1'b0, 2'd0, SND_HAT, '{4'd8, 4'd0}, 4'd1, 4'd1};
    endcase
    return t;
  endfunction

  function automatic tune_step_t tune(input logic [TUNE_W-1:0] i);
    tune_step_t t;
    if (i < 6'd11) begin
      // E4 E4 A4 A4 G4 F4 E4 G4 F4 E4 E4, voice 0, swept
      unique case (i)
        6'd0:    t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd4}, 4'd4, 4'd4};
        6'd1:    t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd4}, 4'd2, 4'd2};
        6'd2:    t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd9}, 4'd2, 4'd2};
        6'd3:    t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd9}, 4'd1, 4'd1};
        6'd4:    t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd7}, 4'd1, 4'd1};
        6'd5:    t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd5}, 4'd2, 4'd2};
        6'd6:    t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd4}, 4'd2, 4'd2};
        6'd7:    t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd7}, 4'd1, 4'd1};
        6'd8:    t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd5}, 4'd1, 4'd1};
        6'd9:    t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd4}, 4'd2, 4'd2};
        default: t = '{1'b0, 2'd0, SND_LEAD, '{4'd4, 4'd4}, 4'd2, 4'd2};
      endcase
    end
    else if (i < 6'd18) begin  // A minor: A2; C4 synced; C5
      t = bar(3'(i - 6'd11), '{4'd2, 4'd9}, '{4'd4, 4'd0}, '{4'd5, 4'd0});
    end
    else if (i < 6'd25) begin  // D minor: D3; F4 synced; F5
      t = bar(3'(i - 6'd18), '{4'd3, 4'd2}, '{4'd4, 4'd5}, '{4'd5, 4'd5});
    end
    else if (i < 6'd32) begin  // E major: E2; G3 synced; G#4
      t = bar(3'(i - 6'd25), '{4'd2, 4'd4}, '{4'd3, 4'd7}, '{4'd4, 4'd8});
    end
    else if (i < 6'd39) begin  // A minor again
      t = bar(3'(i - 6'd32), '{4'd2, 4'd9}, '{4'd4, 4'd0}, '{4'd5, 4'd0});
    end
    else begin  // a rest, then again
      t = '{1'b1, 2'd0, SND_LEAD, '{4'd0, 4'd0}, 4'd0, 4'd4};
    end
    return t;
  endfunction

endpackage : lab_16_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 16: soundmath-minus
// -----------------------------------------------------------------------------
