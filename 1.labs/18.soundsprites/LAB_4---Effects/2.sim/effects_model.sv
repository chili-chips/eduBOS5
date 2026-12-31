// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 4: the effects as their formulas say, for the benches. Every
// sample ever made is kept, by its number: x[n - D] is just that. No
// circle, no steps.
//==========================================================================

package effects_model;

  import effects_pkg::*;

  int  m_x[$];  // the input
  int  m_e[$];  // the echo's output
  int  m_v[REV_N][$];  // the reverb's delays

  function automatic int old(ref int h[$], input int d);
    return (h.size() >= d) ? h[h.size()-d] : 0;
  endfunction

  // a product or a half, towards 0: SystemVerilog's / does that
  function automatic int gain(input int g, input int x);
    return g * x / 32768;
  endfunction

  function automatic int lim(input int x);
    return (x > 32767) ? 32767 : (x < -32767) ? -32767 : x;
  endfunction

  function automatic void m_effects_reset();
    m_x = {};
    m_e = {};
    for (int k = 0; k < REV_N; k++) m_v[k] = {};
  endfunction

  function automatic int m_echo(input int x);
    int y;
    y = lim(x + old(m_e, ECHO_D) / 2);
    m_e.push_back(y);
    return y;
  endfunction

  function automatic int m_chorus(input int x);
    longint ph;
    int     swing, d, a, b, late;
    ph  = (longint'(m_x.size()) * longint'(CHORUS_LFO)) % 64'h1_0000_0000;
    swing = int'((ph / 32768) % 65536);
    if (ph >= 64'h8000_0000) swing = 65535 - swing;
    d = CHORUS_D * 256 + (3 * swing) / 4;
    a = old(m_x, d / 256);  // m_x ends with the sample before x
    b = old(m_x, d / 256 + 1);
    // the line, rounded to the nearest: floor of + 1/2
    late = a + ((b - a) * (d % 256) + 128 + 256 * 65536) / 256 - 65536;
    m_x.push_back(x);
    return (x + late + 131072) / 2 - 65536;
  endfunction

  function automatic int m_reverb(input int x);
    int v, o, sum, a;
    sum = 0;
    for (int k = 0; k < 4; k++) begin
      o = old(m_v[k], REV_D[k]);
      v = lim((x + 262144) / 4 - 65536 + gain(int'(REV_G[k]), o));
      m_v[k].push_back(v);
      sum += o;
    end
    a = lim((sum + 262144) / 2 - 131072);
    for (int k = 4; k < REV_N; k++) begin
      o = old(m_v[k], REV_D[k]);
      v = lim(a + gain(int'(REV_G[k]), o));
      m_v[k].push_back(v);
      if (k == REV_N - 1) begin
        return lim((x + 131072) / 2 - 65536 + o - gain(int'(REV_G[k]), v));
      end
      a = lim(o - gain(int'(REV_G[k]), v));
    end
    return 0;
  endfunction

endpackage : effects_model

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
