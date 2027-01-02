// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 17, bench: the additive engine alone, synth_additive, a sample as
// soon as the last is done (no I2S between: fast). Every sample and every
// partial's state against the scoreboard (additive_model). The tests:
//   1. the square: odd harmonics 1 to 15 at 160 / k (lab_17_pkg's
//      PRE_SQUARE), a steady A4. The clocks a sample takes, with all 32
//      partials on: the budget. For wav_partials.py: the level of each
//      harmonic against its gain; the even ones absent; the peak, Gibbs's
//      overshoot, against the sum of the sines
//   2. half the rate: a partial at 28 x A4 (12 320 Hz) is muted, at 27 x
//      (11 880 Hz) it sounds
//   3. Risset's bell (PRE_BELL), struck once: each partial's envelope on
//      the chip reaches 0 when its length says; for wav_partials.py: the
//      peaks at their inharmonic frequencies, and when each partial
//      fades out in the sound
// Writes additive.txt (the samples, one a line) and additive-partials.txt
// (the checks, for 5.sim/0.models/wav_partials.py).
//
// WAVES=1: tb_additive.fst.
//==========================================================================

module tb_additive
  import synth_pkg::*;
  import lab_17_pkg::*;
  import additive_model::*;
#(
    parameter int  BELL_SAMPLES = 30000,  // the bell: 1.24 s, past the decays of partials 4 to 10
    parameter bit  WAVES        = 1'b0
);

  logic                  clk = 1'b0;
  logic                  srst_n = 1'b0;
  logic                  set = 1'b0;
  part_t part = '0;
  partial_cfg_t          pcfg = '0;
  logic                  play = 1'b0;
  logic                  stop = 1'b0;
  logic         [VW-1:0] voice = '0;
  logic         [  31:0] step = '0;
  logic         [  23:0] length = '0;
  logic                  tick = 1'b0;
  logic                  idle;
  logic                  done;
  logic signed  [  15:0] sample;

  initial begin
    forever begin
      #4.63ns clk = ~clk;  // 108 MHz
    end
  end

  synth_additive dut (
      .clk    (clk),
      .srst_n (srst_n),
      .set    (set),
      .part   (part),
      .pcfg   (pcfg),
      .play   (play),
      .stop   (stop),
      .voice  (voice),
      .step   (step),
      .length (length),
      .busy   (  /*LINT:OK*/),
      .tick   (tick),
      .idle   (idle),
      .done   (done),
      .sample (sample)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_additive.fst");
      $dumpvars(0, tb_additive);
    end
  end

  int errors = 0;
  int n = 0;  // samples so far
  int fd_s = 0;  // additive.txt
  int fd_c = 0;  // additive-partials.txt

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      if (errors <= 10) begin
        $display("ERROR %t: %s", $realtime, what);
      end
    end
  endtask

  //--------------------------------------
  // The engine's orders, to it and to the model
  //--------------------------------------
  task automatic set_partial(input int p, input partial_cfg_t c);
    @(posedge clk);
    set  <= 1'b1;
    part <= part_t'(p);
    pcfg <= c;
    @(posedge clk);
    set <= 1'b0;
    m_set(p, c);
  endtask

  task automatic set_preset(input preset_t pre);
    for (int p = 0; p < PARTIALS; p++) begin
      set_partial(p, voicing(pre, 1'b0, part_t'(p)));
    end
  endtask

  task automatic play_note(input bit [31:0] s, input int len);
    @(posedge clk);
    play   <= 1'b1;
    step   <= s;
    length <= 24'(len);
    @(posedge clk);
    play <= 1'b0;
    m_play(0, s, len);
  endtask

  task automatic stop_note();
    @(posedge clk);
    stop <= 1'b1;
    @(posedge clk);
    stop <= 1'b0;
    m_stop(0);
  endtask

  // a sample: tick, wait for done; the sample and every state against the model
  task automatic one_sample(output int clocks);
    int             want;
    partial_state_t s;
    @(posedge clk);
    tick <= 1'b1;
    @(posedge clk);
    tick   <= 1'b0;
    clocks = 1;
    do begin
      @(posedge clk);
      clocks++;
    end while (done !== 1'b1);
    want = m_sample();
    check(int'(sample) == want, $sformatf("sample %0d: %0d, want %0d", n, sample, want));
    for (int p = 0; p < PARTIALS; p++) begin
      if (mon[p]) begin
        s = partial_state_t'(dut.state_ram[p]);
        check(s.phase == mphase[p] && int'(s.level) == mlevel[p] && int'(s.stage) == mstage[p],
              $sformatf("sample %0d, partial %0d: phase %h level %0d stage %0d, want %h %0d %0d",
                        n, p, s.phase, s.level, s.stage, mphase[p], mlevel[p], mstage[p]));
      end
    end
    $fwrite(fd_s, "%0d\n", sample);
    n++;
  endtask

  task automatic run(input int k);
    int c;
    repeat (k) one_sample(c);
  endtask

  //--------------------------------------
  // The tests
  //--------------------------------------
  localparam pitch_t A4 = '{4'd4, 4'd9};

  initial begin : tests
    int           clocks, first, bell0, seen, attack;
    real          f0, top, x, y, want_s;
    bit    [31:0] a4;
    int           ends[BELL_N];
    partial_cfg_t c;

    m_reset();
    a4   = note_step(A4);
    // octaves 10 to 15 play as 9: the shift must not wrap
    for (int o = 10; o < 16; o++) begin
      check(note_step(pitch_t'({4'(o), 4'd9})) == note_step(pitch_t'({4'd9, 4'd9})),
            $sformatf("note_step, octave %0d: %0d, want octave 9's", o,
                      note_step(pitch_t'({4'(o), 4'd9}))));
    end
    f0   = real'(a4) * RATE / 4294967296.0;
    fd_s = $fopen("additive.txt", "w");
    fd_c = $fopen("additive-partials.txt", "w");
    $fwrite(fd_c, "# tb_additive's checks for wav_partials.py: kind, name, first sample, samples, ...\n");
    $fwrite(fd_c, "rate %0.6f\n", RATE);
    repeat (5) @(posedge clk);
    srst_n <= 1'b1;
    wait (idle === 1'b1);  // the state RAM cleared

    //------------------------------------------------------------------
    // 1. the square, from odd harmonics; the budget, all 32 on
    //------------------------------------------------------------------
    set_preset(PRE_SQUARE);
    play_note(a4, 0);
    one_sample(clocks);
    $display("tb_additive: a sample of %0d partials takes %0d clocks of 4480 (%0d a partial)",
             PARTIALS, clocks, (clocks - 4) / PARTIALS);
    check(clocks < 300, $sformatf("a sample takes %0d clocks", clocks));
    run(9299);
    first = 1000;
    top   = 0.0;
    for (int i = 0; i < 20000; i++) begin  // the sum of the sines, at its highest
      x = 2.0 * PI * real'(i) / 20000.0;
      y = 0.0;
      for (int p = 0; p < 8; p++) begin
        y += real'(mc[p].gain) * $sin(real'(2 * p + 1) * x);
      end
      top = (y > top) ? y : top;
    end
    for (int p = 0; p < 8; p++) begin
      $fwrite(fd_c, "level square_h%0d %0d 8192 %0.4f %0.2f 0.1\n", 2 * p + 1, first,
              m_hz(a4, mc[p]), AMP1 * real'(mc[p].gain));
    end
    for (int k = 2; k <= 8; k += 2) begin
      $fwrite(fd_c, "absent square_h%0d %0d 8192 %0.4f %0.2f\n", k, first, real'(k) * f0,
              AMP1 * real'(mc[0].gain) / 1000.0);
    end
    // the square the harmonics build: 160 x pi / 4; Gibbs: the overshoot
    $fwrite(fd_c, "max square_gibbs %0d 8192 %0.2f 1.0\n", first, AMP1 * top);
    $display("tb_additive: the square %0.0f, its harmonics' peak %0.0f: %0.1f%% of the jump over (Gibbs)",
             AMP1 * 160.0 * PI / 4.0, AMP1 * top, 50.0 * (top / (160.0 * PI / 4.0) - 1.0));
    stop_note();
    run(400);

    //------------------------------------------------------------------
    // 2. half the rate: muted above it
    //------------------------------------------------------------------
    for (int p = 1; p < PARTIALS; p++) begin
      set_partial(p, harmonic(1, 8'd0, ENV_ORGAN));
    end
    set_partial(0, harmonic(28, 8'd160, ENV_ORGAN));
    play_note(a4, 0);
    seen = 0;
    for (int i = 0; i < 300; i++) begin
      one_sample(clocks);
      seen += int'(sample != 0);
    end
    check(seen == 0 && mmute[0], $sformatf("28 x A4 (%0.0f Hz): %0d samples not 0",
                                           m_hz(a4, mc[0]), seen));
    stop_note();
    run(300);
    set_partial(0, harmonic(27, 8'd160, ENV_ORGAN));
    play_note(a4, 0);
    seen = 0;
    for (int i = 0; i < 300; i++) begin
      one_sample(clocks);
      seen += int'(sample != 0);
    end
    check(seen > 200 && !mmute[0], $sformatf("27 x A4 (%0.0f Hz): only %0d samples not 0",
                                             m_hz(a4, mc[0]), seen));
    $display("tb_additive: 28 x A4 (%0.0f Hz) muted, 27 x A4 (%0.0f Hz) sounds", 28.0 * f0,
             27.0 * f0);
    stop_note();
    run(300);

    //------------------------------------------------------------------
    // 3. Risset's bell, struck once
    //------------------------------------------------------------------
    set_preset(PRE_BELL);
    play_note(a4, 0);
    bell0 = n;
    for (int k = 0; k < BELL_N; k++) begin
      ends[k] = -1;
    end
    for (int i = 0; i < BELL_SAMPLES; i++) begin
      one_sample(clocks);
      for (int k = 0; k < BELL_N; k++) begin  // the decay done: the level at 0
        if (ends[k] < 0 && mstage[k] == 3) begin
          ends[k] = n - bell0;
        end
      end
    end
    attack = (EMAX + 65534) / 65535;  // samples up, at 65 535 a sample
    for (int k = 0; k < BELL_N; k++) begin
      c      = mc[k];
      want_s = real'(EMAX) / real'(c.env.decay_step);  // samples down to 0
      if (ends[k] >= 0) begin
        $display("tb_additive: bell partial %0d, %0.1f Hz: gone after %0.3f s", k, m_hz(a4, c),
                 real'(ends[k]) / RATE);
        check((real'(ends[k] - attack) - want_s <= 2.0) && (want_s - real'(ends[k] - attack) <= 2.0),
              $sformatf("bell partial %0d: gone after %0d samples, want %0.0f", k, ends[k],
                        real'(attack) + want_s));
      end
      // its end in the sound: the partials that beat in pairs aside
      if (k >= 4 && (attack + want_s) < real'(BELL_SAMPLES - 1024)) begin
        $fwrite(fd_c, "end bell_p%0d %0d %0d %0.4f %0.1f 1\n", k, bell0, BELL_SAMPLES,
                m_hz(a4, c), real'(attack) + want_s);
      end
    end
    // the peaks, in the first 8192 samples: the pairs as one, between their two
    $fwrite(fd_c, "peak bell_p0_p1 %0d 8192 %0.4f %0.4f\n", bell0, m_hz(a4, mc[0]),
            m_hz(a4, mc[1]));
    $fwrite(fd_c, "peak bell_p2_p3 %0d 8192 %0.4f %0.4f\n", bell0, m_hz(a4, mc[2]),
            m_hz(a4, mc[3]));
    for (int k = 4; k < BELL_N; k++) begin
      $fwrite(fd_c, "peak bell_p%0d %0d 8192 %0.4f %0.4f\n", k, bell0, m_hz(a4, mc[k]),
              m_hz(a4, mc[k]));
    end

    $fclose(fd_s);
    $fclose(fd_c);
    $display("tb_additive: %0d samples against the model, %0d errors", n, errors);
    // a run that checks nothing fails too
    $display("%s: tb_additive", (errors == 0 && n > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(2s);
    $display("ERROR: timeout");
    $display("FAIL: tb_additive");
    $finish;
  end

endmodule : tb_additive

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 17: soundmath-plus
// -----------------------------------------------------------------------------
