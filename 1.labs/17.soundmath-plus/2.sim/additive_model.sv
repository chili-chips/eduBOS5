// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 17, the benches' scoreboard: synth_additive written again from the
// lab's rules, in plain integers. Both benches (tb_additive, tb_lab_17)
// feed it what the engine is told (m_set, m_play, m_stop) and compare
// each sample (m_sample) and each partial's state with the chip's.
//   - a note: a voice's key goes down for `length` samples (0: until a
//     stop), as lab 15's voice
//   - a partial: phase += note step x ratio / 1024 + detune x 256; 0 at a
//     new note; muted at half the rate or above
//   - its envelope: lab 15's ADSR, started and released by its note
//   - its part: sine x envelope x gain; the sum clipped to +-32767
//==========================================================================

package additive_model;

  import synth_pkg::*;

  localparam int  EMAX = 2 ** 22 - 1;  // the envelope's full scale
  localparam real PI = 3.14159265358979;
  localparam real RATE = 108.0e6 / (64.0 * 70.0);  // 24 107.14 Hz
  localparam real AMP1 = 32767.0 * 65535.0 / 65536.0 / 256.0;  // a full sine at gain 1

  // the partials and the notes, as the engine holds them
  partial_cfg_t mc     [PARTIALS];
  bit           mon    [PARTIALS];
  bit    [31:0] mphase [PARTIALS];
  int           mlevel [PARTIALS];
  int           mstage [PARTIALS];  // 0 idle, 1 attack, 2 decay, 3 sustain, 4 release
  bit           mmute  [PARTIALS];  // muted at its last sample
  int           mpart  [PARTIALS];  // its part of the last sample
  bit    [31:0] mvstep [VOICES];
  int           mvlen  [VOICES];
  int           mleft  [VOICES];
  bit           mkey   [VOICES];
  bit           mstart [VOICES];
  bit           mstop  [VOICES];

  function automatic void m_reset();
    for (int p = 0; p < PARTIALS; p++) begin
      mc[p]     = '0;
      mon[p]    = 1'b0;
      mphase[p] = '0;
      mlevel[p] = 0;
      mstage[p] = 0;
      mmute[p]  = 1'b0;
      mpart[p]  = 0;
    end
    for (int v = 0; v < VOICES; v++) begin
      mvstep[v] = '0;
      mvlen[v]  = 0;
      mleft[v]  = 0;
      mkey[v]   = 1'b0;
      mstart[v] = 1'b0;
      mstop[v]  = 1'b0;
    end
  endfunction

  function automatic void m_set(input int p, input partial_cfg_t c);
    mc[p]  = c;
    mon[p] = 1'b1;
  endfunction

  function automatic void m_play(input int v, input bit [31:0] step, input int len);
    mvstep[v] = step;
    mvlen[v]  = len;
    mstart[v] = 1'b1;
    mstop[v]  = 1'b0;
  endfunction

  function automatic void m_stop(input int v);
    mstop[v] = 1'b1;
  endfunction

  // a partial's frequency: its step, as the engine computes it
  function automatic real m_hz(input bit [31:0] note, input partial_cfg_t c);
    bit [47:0] prod;
    bit [31:0] s;
    prod = 48'(note) * 48'(c.ratio);
    s    = prod[41:10] + 32'(longint'(c.detune) * 256);
    return real'(s) * RATE / 4294967296.0;
  endfunction

  // the table's sine (sine_rom): 1024 to a turn, at the middle of each step
  function automatic int sine_of(input bit [31:0] p);
    return int'($rtoi($floor(32767.0 * $sin(2.0 * PI * (real'(p[31:22]) + 0.5) / 1024.0) + 0.5)));
  endfunction

  function automatic int wave_of(input wave_t w, input bit [31:0] p);
    unique case (w)
      WAVE_SINE:   return sine_of(p);
      WAVE_SQUARE: return p[31] ? -32767 : 32767;
      WAVE_SAW:    return int'(p[31:16]) - 32768;
      default:     return 0;
    endcase
  endfunction

  function automatic int floor_shift(input longint x, input int n);  // x >>> n
    return int'(x >>> n);
  endfunction

  // the sustain level on the 22-bit scale: the byte three times over
  function automatic int sustain_of(input logic [7:0] s);
    return int'({s, s, s[7:2]});
  endfunction

  // the envelope, a sample on: start (go), release (up), then the stage's step
  function automatic void m_env(input int p, input bit go, input bit up);
    int sus;
    part_env_t c;
    c   = mc[p].env;
    sus = sustain_of(c.sustain_level);
    if (go) begin
      mstage[p] = 1;
    end
    else if (up && (mstage[p] != 0)) begin
      mstage[p] = 4;
    end
    unique case (mstage[p])
      1: begin
        mlevel[p] += int'(c.attack_step);
        if (mlevel[p] > EMAX) begin
          mlevel[p] = EMAX;
          mstage[p] = 2;
        end
      end
      2: begin
        if (mlevel[p] > sus + int'(c.decay_step)) begin
          mlevel[p] -= int'(c.decay_step);
        end
        else begin
          mlevel[p] = sus;
          mstage[p] = 3;
        end
      end
      3: mlevel[p] = sus;
      4: begin
        if (mlevel[p] > int'(c.release_step)) begin
          mlevel[p] -= int'(c.release_step);
        end
        else begin
          mlevel[p] = 0;
          mstage[p] = 0;
        end
      end
      default: mlevel[p] = 0;
    endcase
  endfunction

  // one sample: the notes' keys, then every partial that is on, in turn
  function automatic int m_sample();
    bit             go[VOICES], up[VOICES];
    bit     [31:0]  ph;
    bit     [47:0]  prod;
    bit     [31:0]  pstep;
    int             v, w, vca, sum;
    for (int i = 0; i < VOICES; i++) begin
      go[i] = mstart[i];
      up[i] = !mstart[i] && (mstop[i] || (mkey[i] && (mleft[i] == 1)));
      if (mstart[i]) begin
        mkey[i]  = 1'b1;
        mleft[i] = mvlen[i];
      end
      else if (mstop[i] || (mkey[i] && (mleft[i] == 1))) begin
        mkey[i]  = 1'b0;
        mleft[i] = 0;
      end
      else if (mkey[i] && (mleft[i] != 0)) begin
        mleft[i]--;
      end
      mstart[i] = 1'b0;
      mstop[i]  = 1'b0;
    end
    sum = 0;
    for (int p = 0; p < PARTIALS; p++) begin
      if (mon[p]) begin
        v  = int'(mc[p].voice);
        ph = go[v] ? '0 : mphase[p];
        m_env(p, go[v], up[v]);
        prod     = 48'(mvstep[v]) * 48'(mc[p].ratio);
        mmute[p] = (prod[47:41] != '0);
        pstep    = prod[41:10] + 32'(longint'(mc[p].detune) * 256);
        w        = wave_of(mc[p].wave, ph);
        vca      = floor_shift(longint'(w) * longint'(mlevel[p] >> 6), 16);
        mpart[p] = floor_shift(longint'(vca) * longint'(mmute[p] ? 0 : int'(mc[p].gain)), 8);
        sum += mpart[p];
        mphase[p] = ph + pstep;
      end
    end
    return (sum > 32767) ? 32767 : (sum < -32767) ? -32767 : sum;
  endfunction

endpackage : additive_model

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 17: soundmath-plus
// -----------------------------------------------------------------------------
