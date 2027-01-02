// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 14, bench: the whole chip, lab_14, from its pins. Three listeners on
// the I2S pins:
//   - i2s_rx (5.sim/0.models): the MAX98357A's view, the left samples
//   - i2s_wav (5.sim/0.models): a speaker, the sound into lab14.wav
//   - i2s_check: the I2S rules at the pins, and left = right
// The tests, each over a window of samples after the change has gone
// through the FIFO:
//   1. power-up: C4, loudness 1
//   2. S1: D4
//   3. S2: D4, loudness 2
//   4. S1 six times: C5
//   5. S1, S2 twice: C4 again, loudness 0 (the counters wrap)
// In each window: every sample is +A or -A (A the loudness's); each half
// period (a run of equal samples) is the note's R / 2f samples, rounded
// down or up; over the window the runs add up to the note's pitch within
// one sample; the LEDs show the note and the loudness. All along: no
// underrun (LED5 dark), PA_EN high.
//
// WAVES=1: tb_lab_14.fst. TRACE=1: for the README's drawings, i2s.csv (the
// pins of two frames), level.csv (the FIFO's level over 2 ms) and tone.csv
// (the first 1000 samples).
//==========================================================================

module tb_lab_14
  import lab_14_pkg::*;
#(
    parameter int TICK_CLKS = 20,  // button samples (the board: 540 000)
    parameter bit TRACE     = 1'b0,
    parameter bit WAVES     = 1'b0
);

  //--------------------------------------
  // The chip and the listeners
  //--------------------------------------
  logic       clk_27 = 1'b0;
  logic       btn_s1 = 1'b0;
  logic       btn_s2 = 1'b0;
  logic       i2s_bclk;
  logic       i2s_lrck;
  logic       i2s_din;
  logic       pa_en;
  logic [5:0] led_n;
  int         n_wav;

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_14 #(
      .TICK_CLKS (TICK_CLKS)
  ) dut (
      .clk_27   (clk_27),
      .btn_s1   (btn_s1),
      .btn_s2   (btn_s2),
      .i2s_bclk (i2s_bclk),
      .i2s_lrck (i2s_lrck),
      .i2s_din  (i2s_din),
      .pa_en    (pa_en),
      .led_n    (led_n)
  );

  i2s_rx u_amp (
      .bclk  (i2s_bclk),
      .lrclk (i2s_lrck),
      .din   (i2s_din),
      .pa_en (pa_en)
  );

  i2s_wav #(
      .FILE ("lab14.wav")
  ) u_wav (
      .bclk    (i2s_bclk),
      .lrclk   (i2s_lrck),
      .din     (i2s_din),
      .en      (pa_en),
      .samples (n_wav)
  );

  i2s_check #(
      .BCLK_HALF (I2S_HALF)
  ) u_chk (
      .clk   (dut.clk),
      .rst_n (dut.srst_n),
      .bclk  (i2s_bclk),
      .lrck  (i2s_lrck),
      .sdata (i2s_din)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_14.fst");
      $dumpvars(0, tb_lab_14);
    end
  end

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      $display("ERROR %t: %s", $realtime, what);
    end
  endtask

  //--------------------------------------
  // The tests' tools
  //--------------------------------------
  localparam int RATE_DHZ = rate_dhz(CLK_HZ, I2S_HALF);  // the sample rate, tenths of a Hz

  string NAMES[8] = '{"C4", "D4", "E4", "F4", "G4", "A4", "B4", "C5"};

  // until the amplifier has n left samples
  task automatic wait_samples(input int n);
    while (u_amp.left.size() < n) begin
      @(posedge i2s_lrck);
    end
  endtask

  // a button held long enough for the debouncer (3 ticks in a row)
  task automatic press(input int s);
    if (s == 1) begin
      btn_s1 <= 1'b1;
    end
    else begin
      btn_s2 <= 1'b1;
    end
    repeat (10 * TICK_CLKS) @(posedge dut.clk);
    btn_s1 <= 1'b0;
    btn_s2 <= 1'b0;
    repeat (10 * TICK_CLKS) @(posedge dut.clk);
  endtask

  // samples [from, to) of the amplifier: the note n at the loudness v
  task automatic check_note(input int from, input int to, input int n, input vol_t v,
                            input string what);
    logic signed [15:0] a, s;
    int bad, i, j, len, k, sum, lo, odd;
    real half, f, cents;
    a    = amplitude(v);
    half = real'(RATE_DHZ) / (2.0 * real'(note_dhz(note_t'(n))));
    lo   = RATE_DHZ / (2 * note_dhz(note_t'(n)));  // a run: lo or lo + 1 samples
    bad  = 0;
    for (i = from; i < to; i++) begin
      s = u_amp.left[i];
      if ((s != a) && (s != -a)) begin
        bad++;
      end
    end
    check(bad == 0, $sformatf("%s: %0d samples are not +-%0d", what, bad, a));

    // the runs: skip the first (it may have started before the window)
    i = from;
    while ((i < to) && (u_amp.left[i] == u_amp.left[from])) begin
      i++;
    end
    k   = 0;
    sum = 0;
    odd = 0;
    while (1) begin
      j = i;
      while ((j < to) && (u_amp.left[j] == u_amp.left[i])) begin
        j++;
      end
      if (j >= to) begin
        break;  // the last run goes on past the window
      end
      len = j - i;
      if ((len != lo) && (len != lo + 1)) begin
        odd++;
      end
      k++;
      sum += len;
      i = j;
    end
    check(odd == 0, $sformatf("%s: %0d half periods not %0d or %0d samples", what, odd, lo,
                              lo + 1));
    check(k >= 4, $sformatf("%s: %0d half periods, too few", what, k));
    check((real'(sum) > real'(k) * half - 1.0) && (real'(sum) < real'(k) * half + 1.0),
          $sformatf("%s: %0d half periods in %0d samples, want %0.2f", what, k, sum,
                    real'(k) * half));
    f     = (real'(RATE_DHZ) / 10.0) * real'(k) / (2.0 * real'(sum));
    cents = 1200.0 * $ln(f / (real'(note_dhz(note_t'(n))) / 10.0)) / $ln(2.0);
    check(led_n === ~{1'b0, v, note_t'(n)}, $sformatf("%s: LEDs %b, want %b", what, ~led_n,
                                                       {1'b0, v, note_t'(n)}));
    $display("%t %s: %s, loudness %0d: %0d half periods of %0d or %0d samples, %0.2f Hz (%0.1f cents)",
             $realtime, what, NAMES[n], v, k, lo, lo + 1, f, cents);
  endtask

  //--------------------------------------
  // TRACE: the pins, the FIFO level, the samples
  //--------------------------------------
  int fd_pins = 0;
  int fd_level = 0;

  always @(i2s_bclk or i2s_lrck or i2s_din) begin
    if (fd_pins != 0) begin
      $fwrite(fd_pins, "%0.3f,%b,%b,%b\n", $realtime / 1ns, i2s_bclk, i2s_lrck, i2s_din);
    end
  end

  always @(dut.u_i2s.level) begin
    if (fd_level != 0) begin
      $fwrite(fd_level, "%0.3f,%0d\n", $realtime / 1ns, dut.u_i2s.level);
    end
  end

  task automatic trace_start();
    // the pins: from an LRCK fall, two frames
    @(negedge i2s_lrck);
    fd_pins = $fopen("i2s.csv", "w");
    $fwrite(fd_pins, "t_ns,bclk,lrck,din\n");
    $fwrite(fd_pins, "%0.3f,%b,%b,%b\n", $realtime / 1ns, i2s_bclk, i2s_lrck, i2s_din);
    fd_level = $fopen("level.csv", "w");
    $fwrite(fd_level, "t_ns,level\n");
    $fwrite(fd_level, "%0.3f,%0d\n", $realtime / 1ns, dut.u_i2s.level);
    repeat (2) @(negedge i2s_lrck);
    $fclose(fd_pins);
    fd_pins = 0;
  endtask

  //--------------------------------------
  // The tests
  //--------------------------------------
  localparam int SETTLE = 48;  // samples for a change to get through the FIFO (32)
  localparam int WINDOW = 600;

  initial begin : tests
    int n0, fd;
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    if (TRACE) begin
      repeat (200) @(posedge i2s_lrck);
      trace_start();
    end

    // 1. power-up
    wait_samples(1100);
    if (fd_level != 0) begin
      $fclose(fd_level);
      fd_level = 0;
    end
    check_note(8, 1100, 0, VOL_START, "power-up");

    // 2. S1: the next note
    press(1);
    n0 = u_amp.left.size();
    wait_samples(n0 + SETTLE + WINDOW);
    check_note(n0 + SETTLE, n0 + SETTLE + WINDOW, 1, VOL_START, "S1");

    // 3. S2: louder
    press(2);
    n0 = u_amp.left.size();
    wait_samples(n0 + SETTLE + WINDOW);
    check_note(n0 + SETTLE, n0 + SETTLE + WINDOW, 1, VOL_START + 1, "S2");

    // 4. S1 six times: C5
    repeat (6) press(1);
    n0 = u_amp.left.size();
    wait_samples(n0 + SETTLE + WINDOW);
    check_note(n0 + SETTLE, n0 + SETTLE + WINDOW, 7, VOL_START + 1, "S1 x6");

    // 5. both wrap: C4, loudness 0
    press(1);
    press(2);
    press(2);
    n0 = u_amp.left.size();
    wait_samples(n0 + SETTLE + WINDOW);
    check_note(n0 + SETTLE, n0 + SETTLE + WINDOW, 0, 2'd0, "S1, S2 x2");

    // all along: the frames left = right, the rules at the pins
    for (int i = 0; i < u_chk.frames.size(); i++) begin
      if (u_chk.frames[i].left != u_chk.frames[i].right) begin
        check(0, $sformatf("frame %0d: left %0d, right %0d", i, u_chk.frames[i].left,
                           u_chk.frames[i].right));
        break;
      end
    end
    check(u_chk.errors == 0, $sformatf("i2s_check: %0d errors", u_chk.errors));
    check(dut.clicked == 1'b0, "the FIFO ran empty: a click");
    check(pa_en == 1'b1, "PA_EN is low");

    if (TRACE) begin
      fd = $fopen("tone.csv", "w");
      $fwrite(fd, "n,left\n");
      for (int i = 0; i < 1000; i++) begin
        $fwrite(fd, "%0d,%0d\n", i, u_amp.left[i]);
      end
      $fclose(fd);
    end

    $display("tb_lab_14: %0d samples, %0d frames checked at the pins, %0d errors",
             u_amp.left.size(), u_chk.n_frames, errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_14", (errors == 0 && u_amp.left.size() > 0 && u_chk.n_frames > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(200ms);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_14");
    $finish;
  end

endmodule : tb_lab_14

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------
