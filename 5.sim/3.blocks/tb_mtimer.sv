// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The machine timer bench (2.rtl/3.eduSOC/mtimer.sv), through its CSR
// ports, as the firmware sees it. The bench plays the CSR block (it sets
// from_csr.mtimer.mtimecmp_*) and the clock generator (tick_1us, here every
// 1 to 4 clocks: only the count of ticks matters).
//
// Every clock it checks mtime against the ticks counted, and irq_timer
// against mtime >= mtimecmp of 2 clocks before (the compare's two flops):
//   1. from reset: mtimecmp all ones, no interrupt
//   2. mtimecmp a few ticks ahead: the interrupt comes when mtime gets there
//   3. FreeRTOS's write order, hi = all ones, lo, hi: never an early one
//   4. mtimecmp behind mtime: the interrupt at once
//   5. the carry from mtime's lo into hi (mtime set by force), with
//      mtimecmp just after it: the compare of the hi halves decides
//   6. mtime's wrap from all ones to 0
//   7. random mtimecmp near mtime, also across the hi carry, at random clocks
// PASS or FAIL at the end.
//==========================================================================

module tb_mtimer #(
    parameter int N_RAND = 300  // random rearms in step 7
);
  import csr_pkg::*;

  // the reset falls at 1 ns, not low from time 0: with random start values
  // (SEED) an asynchronous reset needs an edge before the first clock
  logic             arst_n = 1'b1;
  logic             clk;
  logic             tick_1us = 1'b0;
  csr__out_t        from_csr;
  csr__mtimer__in_t to_csr;
  logic             irq_timer;

  mtimer dut (
      .arst_n    (arst_n),
      .clk       (clk),
      .tick_1us  (tick_1us),
      .from_csr  (from_csr),
      .to_csr    (to_csr),
      .irq_timer (irq_timer)
  );

  initial #1ns arst_n = 1'b0;
  initial begin
    clk = 1'b0;
    forever #4.630ns clk = ~clk;  // about 108 MHz
  end

  int fails = 0, checks = 0;

  // the random numbers: xorshift32, the same in every simulator
  logic [31:0] rng = 32'h1234_5678;
  function automatic logic [31:0] rand32();
    rng ^= rng << 13;
    rng ^= rng >> 17;
    rng ^= rng << 5;
    return rng;
  endfunction
  function automatic int rand_range(input int lo, input int hi);
    return lo + int'(rand32() % 32'(hi - lo + 1));
  endfunction

  task automatic check(input bit ok, input string what);
    checks++;
    if (!ok) begin
      fails++;
      if (fails <= 20) begin
        $display("%t FAIL: %s", $realtime, what);
      end
    end
  endtask

  //--------------------------------------------------------
  // the model: mtime from the ticks, the interrupt 2 clocks late
  //--------------------------------------------------------
  logic [63:0] mtime_exp;  // the ticks counted
  logic [63:0] mtimecmp;  // what the CSR holds
  logic        irq_hist[2];  // mtime >= mtimecmp, 1 and 2 clocks ago
  logic        irq_seen;  // irq_timer was high in the last run()
  int          gap;  // clocks between two ticks, 1 to 4

  function automatic logic [63:0] mtime_rd();
    return {to_csr.mtime_hi.count.next, to_csr.mtime_lo.count.next};
  endfunction

  // the CSR's mtimecmp, one half (a firmware write: the value a clock later)
  task automatic write_cmp(input bit hi, input logic [31:0] v);
    if (hi) begin
      from_csr.mtimer.mtimecmp_hi.cmp.value = v;
      mtimecmp[63:32] = v;
    end
    else begin
      from_csr.mtimer.mtimecmp_lo.cmp.value = v;
      mtimecmp[31:0] = v;
    end
  endtask

  // clocks, each checked at its negedge, where the inputs change too
  task automatic run(input int clocks, input string what);
    irq_seen = 1'b0;
    for (int i = 0; i < clocks; i++) begin
      check(mtime_rd() == mtime_exp,
            $sformatf("%s: mtime %h, expected %h", what, mtime_rd(), mtime_exp));
      check(irq_timer === irq_hist[1], $sformatf(
            "%s: irq_timer %b, expected %b (mtime %h, mtimecmp %h)", what, irq_timer,
            irq_hist[1], mtime_rd(), mtimecmp));
      irq_seen |= irq_timer;
      irq_hist[1] = irq_hist[0];
      irq_hist[0] = (mtime_exp >= mtimecmp);
      // a tick every gap clocks: the edge ahead counts it
      tick_1us = (rand_range(1, gap) == 1);
      if (tick_1us) begin
        mtime_exp++;
      end
      @(negedge clk);
    end
    tick_1us = 1'b0;
  endtask

  // FreeRTOS's order: hi all ones first, then lo, then hi, a few clocks apart
  task automatic rearm(input logic [63:0] t, input string what);
    write_cmp(1'b1, '1);
    run(rand_range(1, 6), what);
    write_cmp(1'b0, t[31:0]);
    run(rand_range(1, 6), what);
    write_cmp(1'b1, t[63:32]);
  endtask

  // mtime set to t, as if it had counted there (it has no write port). The
  // forced value is a module variable: a force cannot read a task's argument
  logic [63:0] mtime_set;

  task automatic set_mtime(input logic [63:0] t);
    mtime_set = t;
    force dut.mtime = mtime_set;
    #1ns;
    release dut.mtime;
    mtime_exp = t;
  endtask

  initial begin
    int seed;
    if ($value$plusargs("SEED=%d", seed)) begin
      rng = (seed == 0) ? 32'h1234_5678 : 32'(seed);
    end
    // only the fields of the timer; mtimer.sv reads no others
    from_csr.mtimer.mtimecmp_lo.cmp.value = '1;  // the CSR's reset value
    from_csr.mtimer.mtimecmp_hi.cmp.value = '1;
    mtimecmp    = '1;
    mtime_exp   = '0;
    irq_hist[0] = 1'b0;
    irq_hist[1] = 1'b0;
    gap         = 1;
    #20ns;
    arst_n = 1'b1;
    @(negedge clk);

    run(500, "1. from reset");
    check(!irq_seen, "1. no interrupt with mtimecmp all ones");

    gap = 3;
    rearm(mtime_exp + 40, "2. ahead");
    run(400, "2. ahead");
    check(irq_seen, "2. the interrupt came");

    rearm(mtime_exp + 30, "3. the write order");
    run(200, "3. the write order");

    write_cmp(1'b0, 32'(mtime_exp - 5));
    run(5, "4. behind");
    check(irq_seen, "4. the interrupt at once");

    set_mtime(64'h0000_0001_FFFF_FFF0);
    rearm(64'h0000_0002_0000_0008, "5. lo into hi");
    run(150, "5. lo into hi");
    check(irq_seen, "5. the interrupt after the carry");

    set_mtime('1 - 64'd20);
    rearm(64'd3, "6. the wrap");
    run(150, "6. the wrap");

    for (int i = 0; i < N_RAND; i++) begin
      gap = rand_range(1, 4);
      if (i % 4 == 0) begin
        set_mtime({rand32(), 32'hFFFF_FFFF - 32'(rand_range(0, 40))});  // near the hi carry
      end
      rearm(mtime_exp + 64'(rand_range(0, 60)) - 64'd20, "7. random");
      run(rand_range(10, 150), "7. random");
    end

    $display("%s: tb_mtimer, %0d checks, %0d failed", fails == 0 ? "PASS" : "FAIL", checks, fails);
    $finish;
  end

endmodule : tb_mtimer

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
