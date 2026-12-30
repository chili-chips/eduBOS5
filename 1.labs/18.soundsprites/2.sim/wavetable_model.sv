// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, the benches' scoreboard: synth_wavetable written again from the
// lab's rules, in plain integers, with no FIFO and no memory wait. Both
// benches (tb_wavetable, tb_lab_18) feed it the notes (m_play, m_stop)
// and compare each sample (m_sample) with the chip's.
//   - a voice: a place k in its recording's stream (the samples in the
//     order they play: the loop after the loop) and a fraction, 1024ths
//   - a sample: s(k) + (s(k+1) - s(k)) x frac / 1024, rounded; times the
//     gain / 65536; the sum clipped to +-32767
//   - then k += (frac + step) / 1024, frac = (frac + step) mod 1024
//   - a change: the step and the gain, the place kept; a silent voice
//     plays on while its key is down
//   - the key up: the gain falls by rel_step a sample; at 0 the voice
//     stops. A recording with no loop stops when s(k+1) is its last
//     sample and the step would go past
//==========================================================================

package wavetable_model;

  import wavetable_pkg::*;
  import sounds_pkg::*;

  localparam int  MV = 16;  // voices, at most (lab 22 step 9: 16)
  localparam real RATE = 108.0e6 / (64.0 * 70.0);  // 24 107.14 Hz

  wt_note_t mn   [MV];
  bit       mon  [MV];
  bit       mkey [MV];
  int       mk   [MV];  // the place in the stream
  int       mfrac[MV];
  int       mgain[MV];

  function automatic void m_reset();
    for (int v = 0; v < MV; v++) begin
      mn[v]    = '0;
      mon[v]   = 1'b0;
      mkey[v]  = 1'b0;
      mk[v]    = 0;
      mfrac[v] = 0;
      mgain[v] = 0;
    end
  endfunction

  function automatic void m_play(input int v, input wt_note_t n);
    mn[v]    = n;
    mon[v]   = 1'b1;
    mkey[v]  = 1'b1;
    mk[v]    = 0;
    mfrac[v] = 0;
    mgain[v] = int'({n.level, n.level});
  endfunction

  // a new step and level, the place kept
  function automatic void m_change(input int v, input wt_note_t n);
    mn[v].step = n.step;
    mgain[v]   = int'({n.level, n.level});
  endfunction

  function automatic void m_stop(input int v);
    mkey[v] = 1'b0;
  endfunction

  // part 3's recordings, not the ROM's: from sample address m_base on
  int m_ram[];
  int m_base;

  // a sample, by its address
  function automatic int rom_sample(input int a);
    logic [31:0] w;
    if (m_ram.size() != 0) begin
      return (a >= m_base && a < m_base + m_ram.size()) ? m_ram[a-m_base] : 0;
    end
    w = SOUND_ROM[a / 2];
    return (a % 2 == 1) ? int'($signed(w[31:16])) : int'($signed(w[15:0]));
  endfunction

  // the stream: place k's address
  function automatic int stream_addr(input sound_t s, input int k);
    int intro;
    intro = int'(s.loop_end) - int'(s.start);
    if (!s.loop || k < intro) begin
      return int'(s.start) + k;
    end
    return int'(s.loop_start) + (k - intro) % (int'(s.loop_end) - int'(s.loop_start));
  endfunction

  // the next sample, all voices
  function automatic int m_sample();
    int sum, adv, n, rem, s0, s1, f, interp, part, g;
    bit last;
    sum = 0;
    for (int v = 0; v < MV; v++) begin
      if (!mon[v]) begin
        continue;
      end
      adv  = mfrac[v] + int'(mn[v].step);
      n    = adv / 1024;
      rem  = mn[v].sound.loop ? n + 2 : int'(mn[v].sound.stop) - int'(mn[v].sound.start) - mk[v];
      last = 1'b0;
      if (rem < n + 2) begin
        if (rem < 2) begin
          mon[v] = 1'b0;
          continue;
        end
        last = 1'b1;
      end
      s0     = rom_sample(stream_addr(mn[v].sound, mk[v]));
      s1     = rom_sample(stream_addr(mn[v].sound, mk[v] + 1));
      f      = mn[v].nearest ? 0 : mfrac[v];
      interp = s0 + (((s1 - s0) * f + 512) >>> 10);
      part   = int'((longint'(interp) * longint'(mgain[v])) >>> 16);
      sum += part;
      mk[v]    = mk[v] + n;
      mfrac[v] = adv % 1024;
      g        = mgain[v];
      if (!mkey[v]) begin
        g = (g > int'(mn[v].rel_step)) ? g - int'(mn[v].rel_step) : 0;
      end
      mgain[v] = g;
      if (last || (!mkey[v] && g == 0)) begin
        mon[v] = 1'b0;
      end
    end
    return (sum > 32767) ? 32767 : (sum < -32767) ? -32767 : sum;
  endfunction

  // a note's pitch: the root, 24 107.14 / 55 Hz, times the step
  function automatic real m_hz(input wstep_t s);
    return RATE / real'(ROOT_PERIOD) * real'(s) / 1024.0;
  endfunction

  // harmonic h of the string's loop: its amplitude, from one period
  function automatic real loop_amp(input int h);
    real re, im;
    re = 0.0;
    im = 0.0;
    for (int i = 0; i < ROOT_PERIOD; i++) begin
      re += real'(rom_sample(int'(STRING.loop_start) + i)) * $cos(2.0 * 3.14159265358979 * h * i / ROOT_PERIOD);
      im += real'(rom_sample(int'(STRING.loop_start) + i)) * $sin(2.0 * 3.14159265358979 * h * i / ROOT_PERIOD);
    end
    return 2.0 * $sqrt(re * re + im * im) / real'(ROOT_PERIOD);
  endfunction

endpackage : wavetable_model

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
