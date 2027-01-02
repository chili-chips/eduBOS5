// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 16, bench: the filter, synth_filter, a sample at a time.
//   - every sample: y must equal a model of its own, the lab's equations
//     in integers (the one-pole, the state-variable filter, the limits,
//     saturation, the modes added, the clip)
//   - the response: a sine at a few frequencies, through each mode; the
//     gain measured (the output's sine and cosine parts, over whole
//     periods, after the filter settles) must be within 2% of the
//     analytic one, |H(e^jw)| of the same equations with real numbers
//   - the resonance: Q 8, the low-pass's peak at the cutoff, 8 x
//   - the limits: a damping of 0 acts as Q_MIN (Q 16, not an oscillator:
//     the ringing after a click dies away); a cutoff past F_MAX as F_MAX
//   - saturation: a full square at the peak of Q 16: the band state
//     reaches its limit and stays there, never wraps
//   - DC: the one-pole settles as close to a step up as to a step down
// TRACE=1: response.csv, the gain of each output measured at 40
// frequencies, for Q 0.7 and Q 8 (the drawings), and ring.csv: the
// ringing after a click, damping 0 asked (Q 16 by the limit).
//==========================================================================

module tb_filter
  import synth_pkg::*;
#(
    parameter bit TRACE = 1'b0
);

  logic               clk = 1'b0;
  logic               srst_n = 1'b0;
  logic               start = 1'b0;
  logic signed [15:0] x = '0;
  filter_cfg_t        cfg = '0;
  logic               done;
  logic signed [15:0] y;

  initial begin
    forever begin
      #4.63ns clk = ~clk;
    end
  end

  synth_filter dut (
      .clk    (clk),
      .srst_n (srst_n),
      .start  (start),
      .x      (x),
      .cfg    (cfg),
      .done   (done),
      .y      (y)
  );

  localparam real    PI     = 3.14159265358979;
  localparam real    RATE   = 108.0e6 / (64.0 * 70.0);
  localparam int     N      = 2048;  // samples measured: a bin of RATE / N
  localparam int     SETTLE = 4096;  // samples first, while it settles
  localparam longint SMAX   = 2 ** 23 - 1;  // a state's limit

  int errors = 0;
  int n_checked = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      if (errors <= 10) begin
        $display("ERROR: %s", what);
      end
    end
  endtask

  //--------------------------------------
  // The model: the lab's equations, in integers (>>> is a floor; the
  // one-pole rounds half up)
  //--------------------------------------
  longint m_lp1, m_low, m_band, m_high;

  function automatic longint msat(input longint v);
    return (v > SMAX) ? SMAX : (v < -SMAX - 1) ? -SMAX - 1 : v;
  endfunction

  function automatic longint f_of(input filter_cfg_t c);  // f, inside its limit
    return (c.cutoff > 16'd57344) ? 57344 : longint'(c.cutoff);
  endfunction

  function automatic longint d_of(input filter_cfg_t c);  // q x 128, inside its limits
    return (c.damping < 8'd8) ? 8 : (c.damping > 8'd192) ? 192 : longint'(c.damping);
  endfunction

  function automatic int model_step(input int xin, input filter_cfg_t c);
    longint f, d, xs, s;
    f      = f_of(c);
    d      = d_of(c);
    xs     = longint'(xin) * 16;
    m_lp1  = msat(m_lp1 + (((xs - m_lp1) * f + 32768) >>> 16));  // round half up
    m_low  = msat(m_low + ((m_band * f) >>> 16));
    m_high = msat(xs - m_low - ((m_band * d * 512) >>> 16));
    m_band = msat(m_band + ((m_high * f) >>> 16));
    s = 0;
    s += c.mode.lp1 ? m_lp1 : 0;
    s += c.mode.low ? m_low : 0;
    s += c.mode.band ? m_band : 0;
    s += c.mode.high ? m_high : 0;
    s = s >>> 4;
    return int'((s > 32767) ? 32767 : (s < -32767) ? -32767 : s);
  endfunction

  //--------------------------------------
  // The analytic response of the same equations: H(z), z = e^jw
  //   low  = f^2 z^-1 / den,  band = f D / den,  high = D^2 / den
  //   den  = D^2 + f^2 z^-1 + f q z^-1 D,  D = 1 - z^-1
  //   lp1  = a / (1 - (1 - a) z^-1)
  //--------------------------------------
  function automatic real gain(input filter_cfg_t c, input real hz);
    real w, f, q, zr, zi, dr, di, d2r, d2i, er, ei, nr, ni, hr, hi, t, lr, li, ld;
    w   = 2.0 * PI * hz / RATE;
    f   = real'(f_of(c)) / 65536.0;
    q   = real'(d_of(c)) / 128.0;
    zr  = $cos(w);  // z^-1
    zi  = -$sin(w);
    dr  = 1.0 - zr;  // D
    di  = -zi;
    d2r = dr * dr - di * di;  // D^2
    d2i = 2.0 * dr * di;
    er  = d2r + f * f * zr + f * q * (zr * dr - zi * di);  // den
    ei  = d2i + f * f * zi + f * q * (zr * di + zi * dr);
    nr  = 0.0;  // the modes' numerators, added
    ni  = 0.0;
    if (c.mode.low) begin
      nr += f * f * zr;
      ni += f * f * zi;
    end
    if (c.mode.band) begin
      nr += f * dr;
      ni += f * di;
    end
    if (c.mode.high) begin
      nr += d2r;
      ni += d2i;
    end
    t  = er * er + ei * ei;  // num / den
    hr = (nr * er + ni * ei) / t;
    hi = (ni * er - nr * ei) / t;
    if (c.mode.lp1) begin  // a / (1 - (1 - a) z^-1)
      lr = 1.0 - (1.0 - f) * zr;
      li = -(1.0 - f) * zi;
      ld = lr * lr + li * li;
      hr += f * lr / ld;
      hi += -f * li / ld;
    end
    return $sqrt(hr * hr + hi * hi);
  endfunction

  //--------------------------------------
  // The tools
  //--------------------------------------
  // a fresh filter: its states and the model's to 0
  task automatic fresh();
    srst_n = 1'b0;
    repeat (2) @(posedge clk);
    #1ns srst_n = 1'b1;
    m_lp1  = 0;
    m_low  = 0;
    m_band = 0;
    m_high = 0;
    @(posedge clk);
  endtask

  // one sample through the filter, checked against the model
  task automatic one(input int xin, output int yout);
    int want;
    @(negedge clk);
    x     = 16'(xin);
    start = 1'b1;
    @(negedge clk);
    start = 1'b0;
    while (done !== 1'b1) begin
      @(negedge clk);
    end
    yout = int'(y);
    want = model_step(xin, cfg);
    n_checked++;
    check(yout == want, $sformatf("sample %0d: %0d, want %0d (x %0d)", n_checked, yout, want, xin));
  endtask

  // the frequency nearest hz with a whole number of periods in N samples
  function automatic real bin(input real hz);
    return real'($rtoi(hz * real'(N) / RATE + 0.5)) * RATE / real'(N);
  endfunction

  // a sine of amplitude amp at hz, through the filter as cfg is now: its
  // gain, measured
  task automatic measure(input real hz, input real amp, output real g);
    real w, sr, si, v;
    int  yo;
    w  = 2.0 * PI * hz / RATE;
    sr = 0.0;
    si = 0.0;
    for (int n = 0; n < SETTLE + N; n++) begin
      v = amp * $sin(w * real'(n));
      one(int'($rtoi($floor(v + 0.5))), yo);
      if (n >= SETTLE) begin
        sr += real'(yo) * $sin(w * real'(n));
        si += real'(yo) * $cos(w * real'(n));
      end
    end
    g = 2.0 * $sqrt(sr * sr + si * si) / real'(N) / amp;
  endtask

  function automatic real db(input real g);
    return 20.0 * $log10((g > 1.0e-9) ? g : 1.0e-9);
  endfunction

  // a case: fresh, then each frequency measured against the analytic gain
  task automatic response(input string name, input filter_cfg_t c, input real amp,
                          input real hz[3]);
    real g, want, fq;
    string line;
    cfg  = c;
    line = $sformatf("tb_filter: %-24s", name);
    foreach (hz[k]) begin
      fresh();
      fq = bin(hz[k]);
      measure(fq, amp, g);
      want = gain(c, fq);
      // 2%, and a few counts of the output for the deep stop band
      check(((g - want) < (0.02 * want + 3.0 / amp)) && ((want - g) < (0.02 * want + 3.0 / amp)),
            $sformatf("%s, %0.1f Hz: gain %0.4f (%0.2f dB), want %0.4f (%0.2f dB)", name, fq, g,
                      db(g), want, db(want)));
      line = {line, $sformatf("  %6.0f Hz %6.2f dB (%6.2f)", fq, db(g), db(want))};
    end
    $display("%s", line);
  endtask

  // f for a cutoff in Hz: 2 sin(pi fc / rate), and a = 1 - exp(-2 pi fc / rate)
  function automatic logic [15:0] f_hz(input real hz);
    return 16'($rtoi(65536.0 * 2.0 * $sin(PI * hz / RATE) + 0.5));
  endfunction
  function automatic logic [15:0] a_hz(input real hz);
    return 16'($rtoi(65536.0 * (1.0 - $exp(-2.0 * PI * hz / RATE)) + 0.5));
  endfunction

  localparam filter_mode_t LP1 = '{lp1: 1'b1, low: 1'b0, band: 1'b0, high: 1'b0};
  localparam filter_mode_t LOW = '{lp1: 1'b0, low: 1'b1, band: 1'b0, high: 1'b0};
  localparam filter_mode_t BAND = '{lp1: 1'b0, low: 1'b0, band: 1'b1, high: 1'b0};
  localparam filter_mode_t HIGH = '{lp1: 1'b0, low: 1'b0, band: 1'b0, high: 1'b1};
  localparam filter_mode_t NOTCH = '{lp1: 1'b0, low: 1'b1, band: 1'b0, high: 1'b1};

  //--------------------------------------
  // The tests
  //--------------------------------------
  initial begin : tests
    filter_cfg_t c;
    real g, peak, want, fq;
    int yo, last_max, n_sat, fd, fd2;
    real hzs[3];

    // 1. the response of each mode, fc 1000 Hz
    hzs = '{250.0, 1000.0, 4000.0};
    response("one-pole, fc 1000 Hz", '{a_hz(1000.0), 8'd181, LP1}, 16000.0, hzs);
    response("low-pass, Q 0.7", '{f_hz(1000.0), 8'd181, LOW}, 16000.0, hzs);
    response("band-pass, Q 0.7", '{f_hz(1000.0), 8'd181, BAND}, 16000.0, hzs);
    response("high-pass, Q 0.7", '{f_hz(1000.0), 8'd181, HIGH}, 16000.0, hzs);
    response("notch, Q 0.7", '{f_hz(1000.0), 8'd181, NOTCH}, 16000.0, hzs);

    // 2. the resonance: Q 8, a peak at the cutoff
    hzs = '{500.0, 1000.0, 2000.0};
    response("low-pass, Q 8", '{f_hz(1000.0), 8'd16, LOW}, 2000.0, hzs);
    cfg = '{f_hz(1000.0), 8'd16, LOW};
    fresh();
    measure(bin(1000.0), 2000.0, peak);
    check(peak > 7.5, $sformatf("Q 8: the peak %0.2f x, want about 8", peak));
    $display("tb_filter: Q 8, the low-pass at its cutoff: %0.2f x (%0.2f dB)", peak, db(peak));

    // 3. the limits. A damping of 0 asked: Q_MIN's, Q 16, its peak
    response("low-pass, damping 0", '{f_hz(1000.0), 8'd0, LOW}, 1000.0, hzs);
    // ... and a click rings, then dies away: stable
    cfg = '{f_hz(1000.0), 8'd0, BAND};
    fresh();
    fd = TRACE ? $fopen("ring.csv", "w") : 0;
    if (fd != 0) begin
      $fwrite(fd, "n,y\n");
    end
    last_max = 0;
    for (int n = 0; n < 12000; n++) begin
      one((n == 0) ? 16000 : 0, yo);
      if (n >= 11000) begin
        last_max = (yo > last_max) ? yo : (-yo > last_max) ? -yo : last_max;
      end
      if ((fd != 0) && (n < 2000)) begin
        $fwrite(fd, "%0d,%0d\n", n, yo);
      end
    end
    check(last_max <= 1, $sformatf("damping 0: still %0d after 11000 samples", last_max));
    $display("tb_filter: a click at damping 0 (Q 16 by the limit): %0d left after 11000 samples",
             last_max);
    if (fd != 0) begin
      $fclose(fd);
    end
    // a cutoff past F_MAX acts as F_MAX
    hzs = '{1000.0, 3000.0, 6000.0};
    response("low-pass, cutoff 65535", '{16'hFFFF, 8'd128, LOW}, 8000.0, hzs);
    fq = bin(3474.0);
    cfg = '{16'hFFFF, 8'd128, LOW};
    fresh();
    measure(fq, 8000.0, g);
    want = gain('{F_MAX, 8'd128, LOW}, fq);
    check((g - want < 0.02 * want) && (want - g < 0.02 * want),
          $sformatf("cutoff 65535: %0.3f at %0.0f Hz, want F_MAX's %0.3f", g, fq, want));

    // 4. saturation: a full square at the peak of Q 16, band-pass
    cfg = '{f_hz(500.0), 8'd8, BAND};
    fresh();
    n_sat = 0;
    for (int n = 0; n < 4000; n++) begin
      one(((n / 24) % 2 == 0) ? 32767 : -32767, yo);
      n_sat += int'((dut.band == 24'sh7FFFFF) || (dut.band == -24'sh800000));
    end
    check(n_sat > 0, "the band state never reached its limit: saturation not tested");
    $display("tb_filter: a full square at Q 16: the band state at its limit %0d times", n_sat);

    // 5. DC: the one-pole at 20 Hz settles on a step up as close as on a step
    // down: within half its dead zone, 32768 / a on the states' scale, either side
    for (int k = 0; k < 2; k++) begin
      int want_dc, err;
      cfg     = '{a_hz(20.0), 8'd181, LP1};
      want_dc = (k == 0) ? 1000 : -1000;
      fresh();
      for (int n = 0; n < 6000; n++) begin
        one(want_dc, yo);
      end
      err = (yo > want_dc) ? yo - want_dc : want_dc - yo;
      check(err <= 32768 / int'(a_hz(20.0)) / 16 + 1, $sformatf(
            "DC %0d through the one-pole at 20 Hz: %0d, %0d off", want_dc, yo, err));
      $display("tb_filter: DC %0d through the one-pole at 20 Hz: it settles on %0d", want_dc, yo);
    end

    // TRACE: the response of each output, Q 0.7 and Q 8, fc 1000 Hz
    if (TRACE) begin
      fd2 = $fopen("response.csv", "w");
      $fwrite(fd2, "q,hz,lp1,low,band,high,lp1_a,low_a,band_a,high_a\n");
      for (int qi = 0; qi < 2; qi++) begin
        for (int k = 0; k < 40; k++) begin
          real gm[4];
          fq = bin(50.0 * $pow(2.0, real'(k) * 8.0 / 39.0));  // 50 Hz to 12.8 kHz
          for (int m = 0; m < 4; m++) begin
            c      = '{f_hz(1000.0), (qi == 0) ? 8'd181 : 8'd16, '0};
            c.mode = filter_mode_t'(4'b1000 >> m);
            if (m == 0) begin
              c.cutoff = a_hz(1000.0);
            end
            cfg = c;
            fresh();
            measure(fq, (qi == 0) ? 8000.0 : 1000.0, gm[m]);
          end
          $fwrite(fd2, "%0d,%0.2f,%0.5f,%0.5f,%0.5f,%0.5f,%0.5f,%0.5f,%0.5f,%0.5f\n",
                  (qi == 0) ? 181 : 16, fq, gm[0], gm[1], gm[2], gm[3],
                  gain('{a_hz(1000.0), 8'd181, LP1}, fq),
                  gain('{f_hz(1000.0), (qi == 0) ? 8'd181 : 8'd16, LOW}, fq),
                  gain('{f_hz(1000.0), (qi == 0) ? 8'd181 : 8'd16, BAND}, fq),
                  gain('{f_hz(1000.0), (qi == 0) ? 8'd181 : 8'd16, HIGH}, fq));
        end
      end
      $fclose(fd2);
    end

    $display("tb_filter: %0d samples against the model, %0d errors", n_checked, errors);
    // a run that checks nothing fails too
    $display("%s: tb_filter", (errors == 0 && n_checked >= 187000) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog  // a hung block: the run ends in 29 ms
    #(1s);
    $display("ERROR: timeout");
    $display("FAIL: tb_filter");
    $finish;
  end

endmodule : tb_filter

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 16: soundmath-minus
// -----------------------------------------------------------------------------
