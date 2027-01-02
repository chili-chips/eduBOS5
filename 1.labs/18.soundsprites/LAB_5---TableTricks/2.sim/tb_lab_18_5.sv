// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 5, bench: the chip from its pins. S1 goes through the four
// sines, then S2 and again: their errors, x 64. The glide runs 40 times
// faster. Each sample must be the chosen sine's, halved, or its error; the
// pins must carry the same. The largest error of each sine is checked
// against the README's table. Writes lab18_5.wav.
//==========================================================================

module tb_lab_18_5 #(
    parameter int PART      = 3000,  // samples of each sine, and of each error
    parameter int TICK_CLKS = 20,    // button samples (the board: 540 000)
    parameter bit WAVES     = 1'b0
);

  //--------------------------------------
  // The chip and the listeners
  //--------------------------------------
  logic        clk_27 = 1'b0;
  logic        btn_s1 = 1'b0;
  logic        btn_s2 = 1'b0;
  logic        i2s_bclk;
  logic        i2s_lrck;
  logic        i2s_din;
  logic        pa_en;
  logic [ 5:0] led_n;
  int          n_wav;

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_18_5 #(
      .GLIDE_RATE (40),
      .TICK_CLKS  (TICK_CLKS)
  ) dut (
      .clk_27        (clk_27),
      .btn_s1        (btn_s1),
      .btn_s2        (btn_s2),
      .i2s_bclk      (i2s_bclk),
      .i2s_lrck      (i2s_lrck),
      .i2s_din       (i2s_din),
      .pa_en         (pa_en),
      .led_n         (led_n)
  );

  i2s_rx u_amp (
      .bclk  (i2s_bclk),
      .lrclk (i2s_lrck),
      .din   (i2s_din),
      .pa_en (pa_en)
  );

  i2s_wav #(
      .FILE ("lab18_5.wav")
  ) u_wav (
      .bclk    (i2s_bclk),
      .lrclk   (i2s_lrck),
      .din     (i2s_din),
      .en      (pa_en),
      .samples (n_wav)
  );

  i2s_check #(
      .BCLK_HALF (70)
  ) u_chk (
      .clk   (dut.clk),
      .rst_n (dut.srst_n),
      .bclk  (i2s_bclk),
      .lrck  (i2s_lrck),
      .sdata (i2s_din)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_18_5.fst");
      $dumpvars(0, tb_lab_18_5);
    end
  end

  int errors = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      if (errors <= 10) begin
        $display("ERROR %t: %s", $realtime, what);
      end
    end
  endtask

  //--------------------------------------
  // Each sample against its sine
  //--------------------------------------
  int n_samples = 0;
  int n_sel[2][4] = '{default: 0};
  int peak[2][4] = '{default: 0};
  int made[$];
  int s_now, r_now;
  bit running = 1'b0;
  bit moving = 1'b0;  // a button is pressed

  always @(posedge dut.clk) begin : _score
    if (running) begin
      if (dut.age[14] === 1'b1) begin
        unique case (dut.sel)
          2'd0:    s_now = int'(dut.s_table);
          2'd1:    s_now = int'(dut.s_dither);
          2'd2:    s_now = int'(dut.s_sunder);
          default: s_now = int'(dut.s_taylor);
        endcase
        r_now = int'(dut.s_ref);
      end
      if (dut.done === 1'b1) begin
        int e, k, a, w;
        e = int'(dut.err_on);
        k = int'(dut.sel);
        w = int'(dut.y);
        a = (w < 0) ? -w : w;
        if (!moving) begin  // not the sample a button changes
          check(w == ((e == 1) ? 64 * (s_now - r_now) : (s_now >>> 1)), $sformatf("sample %0d: %0d, sine %0d, ref %0d",
                                                                                  n_samples, w, s_now, r_now));
          n_sel[e][k]++;
          if (a > peak[e][k]) peak[e][k] = a;
        end
        made.push_back(w);
        n_samples++;
      end
    end
  end : _score

  task automatic press(input int b);
    moving = 1'b1;
    if (b == 1) btn_s1 <= 1'b1;
    else btn_s2 <= 1'b1;
    repeat (8 * TICK_CLKS) @(posedge dut.clk);
    btn_s1 <= 1'b0;
    btn_s2 <= 1'b0;
    repeat (8 * TICK_CLKS) @(posedge dut.clk);
    repeat (2) @(posedge dut.done);
    moving = 1'b0;
  endtask

  task automatic wait_samples(input int k);
    int n;
    n = n_samples + k;
    while (n_samples < n) @(posedge dut.clk);
  endtask

  //--------------------------------------
  // The tests
  //--------------------------------------
  initial begin : tests
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    running = 1'b1;
    for (int e = 0; e < 2; e++) begin
      for (int k = 0; k < 4; k++) begin
        wait_samples(PART);
        check(led_n[2:0] == ~3'(4 * e + k), $sformatf("sine %0d, error %0d: LEDs %b", k, e, ~led_n));
        press(1);
      end
      press(2);
    end
    for (int k = 0; k < 4; k++) begin
      check(n_sel[0][k] > 100 && n_sel[1][k] > 100, $sformatf("sine %0d was not played", k));
      check(peak[0][k] > 16300, $sformatf("sine %0d: peak %0d", k, peak[0][k]));
    end
    // the errors: 101, 300, 8 and 1, and sine_interp's own 1
    check(peak[1][0] > 64 * 90 && peak[1][0] <= 64 * 103, $sformatf("the table's error: %0d", peak[1][0]));
    check(peak[1][1] > 64 * 150 && peak[1][1] <= 64 * 303, $sformatf("the dithered table's error: %0d", peak[1][1]));
    check(peak[1][2] > 64 * 4 && peak[1][2] <= 64 * 10, $sformatf("coarse and fine: %0d", peak[1][2]));
    check(peak[1][3] <= 64 * 3, $sformatf("Taylor: %0d", peak[1][3]));

    // the pins: the samples made, in order, left = right
    wait (u_amp.left.size() >= made.size() - 40);
    for (int i = 0; i < u_amp.left.size(); i++) begin
      if (int'(u_amp.left[i]) != made[i]) begin
        check(0, $sformatf("pins, sample %0d: %0d, made %0d", i, u_amp.left[i],
                           made[i]));
        break;
      end
    end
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

    $display("tb_lab_18_5: %0d samples; the largest error of each sine: %0d %0d %0d %0d", n_samples, peak[1][0] / 64,
             peak[1][1] / 64, peak[1][2] / 64, peak[1][3] / 64);
    $display("tb_lab_18_5: %0d samples at the pins, %0d frames checked; %0d errors", u_amp.left.size(), u_chk.n_frames,
             errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_18_5", (errors == 0 && n_samples > 0 && u_chk.n_frames > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(8s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_18_5");
    $finish;
  end

endmodule : tb_lab_18_5

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
