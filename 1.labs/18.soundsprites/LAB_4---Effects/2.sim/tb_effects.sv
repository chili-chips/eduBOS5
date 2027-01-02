// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 4, bench: the three effects alone, a sample every 40 clocks.
// Every output sample must be effects_model's, for:
//   1. a click, then silence: each effect's own echoes
//   2. a tone, 441 Hz: what the chorus does to a pitch
//   3. full-scale noise: the clipping
//   4. silence: every tail must end in exact zeros
// and the reverb's delay number k never past its tables (0 to REV_N - 1).
// Writes effects.txt, a line a sample: x, echo, chorus, reverb, for
// effects_check.py. The delay lines start unknown, as RAM does.
//==========================================================================

module tb_effects
  import effects_pkg::*;
  import effects_model::*;
#(
    parameter int CLICK   = 48000,   // samples of each part
    parameter int TONE    = 48300,
    parameter int NOISE   = 4000,
    parameter int SILENCE = 125000
);

  logic clk = 1'b0;
  logic srst_n = 1'b1;
  logic vld = 1'b0;
  sample_t x = '0;
  sample_t y_e, y_c, y_r;
  logic r_e, r_c, r_r, done;

  always #4.63ns clk = ~clk;

  effect_echo u_echo (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (r_e),
      .vld    (vld),
      .x      (x),
      .y      (y_e)
  );

  effect_chorus u_chorus (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (r_c),
      .vld    (vld),
      .x      (x),
      .y      (y_c)
  );

  effect_reverb u_reverb (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (r_r),
      .vld    (vld),
      .x      (x),
      .done   (done),
      .y      (y_r)
  );

  int errors = 0, n = 0, n_clip = 0, clks, m_clks = 0, fd;
  int zero_e = 0, zero_c = 0, zero_r = 0;  // samples since the last that was not 0
  int k_out = 0;  // clocks with the reverb's delay number past its tables

  always @(posedge clk) begin
    k_out += int'(u_reverb.k >= 3'(REV_N));
  end

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      if (errors <= 10) $display("ERROR %t: %s", $realtime, what);
    end
  endtask

  task automatic feed(input int v);
    int we, wc, wr;
    @(negedge clk);
    x   = sample_t'(v);
    vld = 1'b1;
    @(negedge clk);
    vld  = 1'b0;
    clks = 1;
    while (done !== 1'b1 && clks < 60) begin
      @(negedge clk);
      clks++;
    end
    if (clks > m_clks) m_clks = clks;
    we = m_echo(v);
    wc = m_chorus(v);
    wr = m_reverb(v);
    check(int'(y_e) == we && !$isunknown(y_e), $sformatf("sample %0d: echo %0d, the model %0d", n, y_e, we));
    check(int'(y_c) == wc && !$isunknown(y_c), $sformatf("sample %0d: chorus %0d, the model %0d", n, y_c, wc));
    check(int'(y_r) == wr && !$isunknown(y_r), $sformatf("sample %0d: reverb %0d, the model %0d", n, y_r, wr));
    if (we == 32767 || we == -32767) n_clip++;
    zero_e = (we == 0) ? zero_e + 1 : 0;
    zero_c = (wc == 0) ? zero_c + 1 : 0;
    zero_r = (wr == 0) ? zero_r + 1 : 0;
    $fwrite(fd, "%0d %0d %0d %0d\n", v, y_e, y_c, y_r);
    n++;
  endtask

  initial begin
    fd = $fopen("effects.txt", "w");
    m_effects_reset();
    #20ns srst_n = 1'b0;
    #20ns srst_n = 1'b1;
    wait (r_e && r_c && r_r);
    for (int i = 0; i < CLICK; i++) feed(i == 0 ? 32000 : 0);
    for (int i = 0; i < TONE; i++) feed($rtoi(12000.0 * $sin(6.283185307 * 441.0 * i / 24107.142857)));
    for (int i = 0; i < NOISE; i++) feed(int'($urandom_range(65534)) - 32767);
    for (int i = 0; i < SILENCE; i++) feed(0);
    $fclose(fd);
    check(NOISE == 0 || n_clip > 0, "nothing clipped");
    check(k_out == 0, $sformatf("the reverb's k past its %0d delays for %0d clocks", REV_N, k_out));
    check(n == CLICK + TONE + NOISE + SILENCE && n > 0, $sformatf("%0d samples checked", n));
    check(SILENCE == 0 || (zero_e > 7232 && zero_c > 1024 && zero_r > 1100),
          $sformatf("the tails do not end: zeros for %0d %0d %0d samples", zero_e, zero_c, zero_r));
    $display("tb_effects: %0d samples of each effect as the model's; %0d clipped; %0d clocks a sample", n, n_clip,
             m_clks);
    $display("tb_effects: silent for the last %0d (echo), %0d (chorus), %0d (reverb) samples", zero_e, zero_c, zero_r);
    $display("%s: tb_effects, %0d errors", errors == 0 ? "PASS" : "FAIL", errors);
    $finish;
  end

  initial begin : watchdog  // a hung block: the run ends in 67 ms
    #(1s);
    $display("ERROR: timeout");
    $display("FAIL: tb_effects");
    $finish;
  end

endmodule : tb_effects

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
