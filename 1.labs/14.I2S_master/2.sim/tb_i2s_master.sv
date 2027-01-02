// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 14, bench: i2s_master alone, at 108 MHz. The bench writes random
// samples (left and right differ, never 0) and i2s_check reads the pins:
// the I2S rules, and every frame against the samples written, in order.
//   1. a burst: the FIFO full, level 2**AW; one more write is dropped
//   2. a sample now and then, at random: no frame is silent
//   3. no writes: the FIFO runs empty, then each frame is silent (zeros)
//      and underrun pulses once for it
//   4. writes again, in bursts; at the end the FIFO is empty and every
//      sample went out once
// run-sim.sh runs it at BCLK_HALF 2, 3 (odd) and 35 (the board's).
//==========================================================================

module tb_i2s_master
  import i2s_pkg::*;
  import lab_14_pkg::*;
#(
    parameter int BCLK_HALF = 2,
    parameter int AW        = 3,
    parameter int SEED      = 1
);

  localparam int DEPTH = 2 ** AW;
  localparam int FRAME = 64 * BCLK_HALF;  // clocks a frame

  logic          clk = 1'b0;
  logic          srst_n = 1'b0;
  logic          wr = 1'b0;
  sample_t       wr_data = '0;
  logic          full;
  logic [AW:0]   level;
  logic          underrun;
  logic          bclk;
  logic          lrck;
  logic          sdata;

  initial begin
    forever begin
      #4.6296ns clk = ~clk;  // 108 MHz
    end
  end

  i2s_master #(
      .BCLK_HALF (BCLK_HALF),
      .AW        (AW)
  ) dut (
      .clk      (clk),
      .srst_n   (srst_n),
      .wr       (wr),
      .wr_data  (wr_data),
      .full     (full),
      .level    (level),
      .underrun (underrun),
      .bclk     (bclk),
      .lrck     (lrck),
      .sdata    (sdata)
  );

  i2s_check #(
      .BCLK_HALF (BCLK_HALF)
  ) u_chk (
      .clk   (clk),
      .rst_n (srst_n),
      .bclk  (bclk),
      .lrck  (lrck),
      .sdata (sdata)
  );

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
  // The scoreboard: what went in (seen at the clock edge the FIFO takes
  // it), the silent frames due, what came out
  //--------------------------------------
  sample_t want[$];
  int      n_in = 0;
  int      n_out = 0;
  int      n_silent = 0;
  int      silent_due = 0;
  int      n_underruns = 0;

  always @(posedge clk) begin : _score
    sample_t f;
    if ((wr === 1'b1) && (full === 1'b0)) begin
      want.push_back(wr_data);
      n_in++;
    end
    if (underrun === 1'b1) begin
      silent_due++;
      n_underruns++;
    end
    while (u_chk.frames.size() > 0) begin
      f = u_chk.frames.pop_front();
      if ((f == '0) && (silent_due > 0)) begin
        silent_due--;
        n_silent++;
      end
      else if (want.size() == 0) begin
        check(0, $sformatf("frame %08x, but nothing was written", f));
      end
      else begin
        check(f == want[0], $sformatf("frame %08x, want %08x (sample %0d)", f, want[0], n_out));
        void'(want.pop_front());
        n_out++;
      end
    end
  end : _score

  //--------------------------------------
  // The writer
  //--------------------------------------
  int unsigned rnd;

  function automatic sample_t random_sample();
    sample_t s;
    s.left  = 16'($urandom());
    s.right = 16'($urandom());
    s.left[0] = 1'b1;  // never 0: a silent frame is zeros
    return s;
  endfunction

  // n writes, each after 0 to max_gap clocks, while the FIFO has room
  task automatic write_some(input int n, input int max_gap);
    int done = 0;
    while (done < n) begin
      repeat ($urandom_range(max_gap, 0)) @(posedge clk);
      while (full === 1'b1) begin
        @(posedge clk);
      end
      wr      <= 1'b1;
      wr_data <= random_sample();
      @(posedge clk);
      wr <= 1'b0;
      done++;
    end
  endtask

  initial begin : tests
    rnd = $urandom(SEED);
    repeat (10) @(posedge clk);
    srst_n <= 1'b1;

    // 1. a burst to full, then a write to the full FIFO
    while (full !== 1'b1) begin
      wr      <= 1'b1;
      wr_data <= random_sample();
      @(posedge clk);
    end
    wr_data <= random_sample();  // dropped: full
    @(posedge clk);
    wr <= 1'b0;
    @(posedge clk);
    check(level === (AW + 1)'(DEPTH), $sformatf("full: level %0d, want %0d", level, DEPTH));
    check(n_in == DEPTH + 1 || n_in == DEPTH,  // a frame may have taken one meanwhile
          $sformatf("full: %0d samples taken, want %0d", n_in, DEPTH));

    // 2. a sample now and then: faster than the frames take them
    write_some(3 * DEPTH, FRAME / 2);
    check(n_underruns == 0, $sformatf("%0d silent frames while fed", n_underruns));

    // 3. nothing: empty, then silent frames
    repeat ((DEPTH + 4) * FRAME) @(posedge clk);
    check(level === '0, $sformatf("not fed: level %0d, want 0", level));
    check(n_underruns >= 3, $sformatf("not fed: %0d silent frames, want 3 or more", n_underruns));

    // 4. bursts again, then let it all go out
    write_some(2 * DEPTH, FRAME / 4);
    while (level != '0) begin
      @(posedge clk);
    end
    repeat (2 * FRAME) @(posedge clk);

    check(want.size() == 0, $sformatf("%0d samples never went out", want.size()));
    // the last silent frame may still be on the wire
    check(silent_due <= 1, $sformatf("%0d underrun pulses with no silent frame", silent_due));
    check(u_chk.errors == 0, $sformatf("i2s_check: %0d errors", u_chk.errors));
    $display("tb_i2s_master: BCLK_HALF %0d, FIFO %0d: %0d samples in, %0d out, %0d silent frames",
             BCLK_HALF, DEPTH, n_in, n_out, n_silent);
    // a run that checks nothing fails too
    $display("%s: tb_i2s_master", (errors == 0 && n_out > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(20ms);
    $display("ERROR: timeout");
    $display("FAIL: tb_i2s_master");
    $finish;
  end

endmodule : tb_i2s_master

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------
