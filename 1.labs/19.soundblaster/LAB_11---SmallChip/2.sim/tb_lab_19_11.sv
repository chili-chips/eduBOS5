// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 11, bench: the chip, lab_19_11, from its pins, with
// Nuked-OPL3 as the golden model (opl3_ref.cpp, DPI-C).
//   - every register write on the host bus goes into Nuked-OPL3 too
//   - at each sample of the OPL3 (sample_valid), Nuked makes one. All
//     four outputs are kept, A, B, C, D, though the board plays A and B.
//     At the end opl3_ref compares them, section by section, and against
//     the baseline. Any other result fails
//   - the pins: the amplifier model (i2s_rx) must get the mono sums, in
//     order; i2s_check checks the I2S rules (lab 14's); i2s_wav writes
//     lab19_11.wav
//
// SAMPLES=n: stop after n samples (JanusHDL); 0: the whole music, 9.5 s.
// BASELINE: the baseline file ("": none, write one). LAG_L, LAG_R: Nuked's
// sample k + LAG is the RTL's k, left and right. TRACE=1: lab19_11.csv,
// every sample of both.
// WAVES=1: tb_lab_19_11.fst.
//==========================================================================

module tb_lab_19_11
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
#(
    parameter int    SAMPLES  = 0,
    parameter string SECTIONS = "opl3-test.sections",
    parameter string BASELINE = "",
    parameter int    LAG_L    = 1,
    parameter int    LAG_R    = 0,
    parameter bit    TRACE    = 1'b0,
    parameter bit    WAVES    = 1'b0
);

  import "DPI-C" function int ref_open(input string sections, input string baseline,
                                       input string out, input int lag_l, input int lag_r,
                                       input int csv);
  import "DPI-C" function void ref_write(input int reg9, input int data);
  import "DPI-C" function void ref_mark(input int id);
  import "DPI-C" function void ref_sample4(input int a, input int b, input int c, input int d);
  import "DPI-C" function int ref_close(input int complete);

  localparam int SAMPLE_CLKS = 2176;  // lab_19_11's frame

  //--------------------------------------
  // The chip and the listeners
  //--------------------------------------
  logic       clk_27 = 1'b0;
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

  lab_19_11 #(
      .LOOP (1'b0)
  ) dut (
      .clk_27   (clk_27),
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
      .FILE ("lab19_11.wav")
  ) u_wav (
      .bclk    (i2s_bclk),
      .lrclk   (i2s_lrck),
      .din     (i2s_din),
      .en      (pa_en),
      .samples (n_wav)
  );

  i2s_check #(
      .BCLK_HALF (SAMPLE_CLKS / 64)
  ) u_chk (
      .clk   (dut.clk),
      .rst_n (dut.srst_n),
      .bclk  (i2s_bclk),
      .lrck  (i2s_lrck),
      .sdata (i2s_din)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_19_11.fst");
      $dumpvars(0, tb_lab_19_11);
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
  // The taps: the host bus, the sections, the samples
  //--------------------------------------
  logic [8:0] sel = '0;  // the register the last address cycle chose
  logic       wr_q = 1'b1;
  int         made[$];  // the mono sums, as the chip sent them
  int         n_writes = 0;
  int         n_clipped = 0;
  bit         ended = 1'b0;
  bit         was_reset = 1'b0;  // srst_n seen low: the flops hold real values

  always @(posedge dut.clk) begin : _taps
    // before a reset the flops hold power-up noise: listen only after one
    if (dut.srst_n !== 1'b1) begin
      was_reset = 1'b1;
      wr_q      = 1'b1;
    end
    else if (was_reset) begin
      // a bus cycle starts: wr_n and cs_n fall
      if ((dut.wr_n === 1'b0) && (dut.cs_n === 1'b0) && (wr_q === 1'b1)) begin
        if (dut.address[0] == 1'b0) begin
          sel = {dut.address[1], dut.din};
        end
        else begin
          ref_write(int'(sel), int'(dut.din));
          n_writes++;
        end
      end
      wr_q = dut.wr_n | dut.cs_n;

      if ((dut.u_player.mark === 1'b1) && (dut.u_player.section != 16'hffff)) begin
        ref_mark(int'(dut.u_player.section));
      end
      if (dut.u_player.done === 1'b1) begin
        ended = 1'b1;
      end

      if ((dut.opl_valid === 1'b1) && !ended) begin
        ref_sample4(int'(dut.opl_out[OUT_A]), int'(dut.opl_out[OUT_B]), int'(dut.opl_out[OUT_C]),
                    int'(dut.opl_out[OUT_D]));
        made.push_back(int'(dut.mono));
        n_clipped += int'(dut.clip);
      end
    end
  end : _taps

  //--------------------------------------
  // The test
  //--------------------------------------
  initial begin : tests
    int rc;
    rc = ref_open(SECTIONS, BASELINE, "lab19_11", LAG_L, LAG_R, int'(TRACE));
    check(rc == 0, "opl3_ref cannot start");
    @(posedge dut.srst_n);  // the PLL is locked

    if (SAMPLES > 0) begin
      wait (made.size() >= SAMPLES);
    end
    else begin
      wait (ended);
    end
    @(posedge dut.clk);
    rc = ref_close(int'(SAMPLES == 0));
    check(rc == 0, "the samples are not as the baseline (above)");

    // the pins: the mono sums, in order
    wait (u_amp.left.size() >= made.size() - 2);
    for (int i = 0; i < u_amp.left.size(); i++) begin
      if (int'(u_amp.left[i]) != made[i]) begin
        check(0, $sformatf("pins, sample %0d: %0d, the chip made %0d", i, u_amp.left[i],
                           made[i]));
        break;
      end
    end
    check(u_chk.errors == 0, $sformatf("i2s_check: %0d errors", u_chk.errors));
    check(dut.clicked == 1'b0, "the FIFO ran empty: a click");
    check(pa_en == 1'b1, "PA_EN is low");

    $display("tb_lab_19_11: %0d register writes, %0d samples, %0d clipped in the mono sum",
             n_writes, made.size(), n_clipped);
    $display("tb_lab_19_11: %0d samples at the pins, %0d frames checked, %0d errors",
             u_amp.left.size(), u_chk.n_frames, errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_19_11", (errors == 0 && made.size() > 0 && u_chk.n_frames > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(12s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_19_11");
    $finish;
  end

  // A hang: no sample for two sample times. Ends the run long before the
  // timeout above
  int idle = 0;  // clocks since the last sample
  int n_valid = 0;  // samples so far

  always @(posedge dut.clk) begin : sample_watchdog
    if ((dut.srst_n !== 1'b1) || (dut.opl_valid === 1'b1)) begin
      n_valid += int'(dut.opl_valid === 1'b1);
      idle = 0;
    end
    else begin
      idle++;
      if (idle > 2 * SAMPLE_CLKS) begin
        $display("ERROR: timeout, no sample %0d in %0d clocks", n_valid, idle);
        $display("FAIL: tb_lab_19_11");
        $finish;
      end
    end
  end : sample_watchdog

endmodule : tb_lab_19_11

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
