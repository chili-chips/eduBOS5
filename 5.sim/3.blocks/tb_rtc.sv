// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The RTC bench (2.rtl/1.lib/rtc.sv), through its CSR ports only, as the
// firmware sees it. The bench plays the CSR block: it raises
// from_csr.rtc.nsec.nsec.swacc for a read of csr.rtc.nsec and
// from_csr.rtc.ctrl.load for a write of 1 to csr.rtc.ctrl.
//
// Every clock it reads the time (nsec, then the latched sec_lo and sec_hi)
// and compares it with the exact time: the time loaded plus
// floor(n * 1000 / CLK_MHZ) ns after n clocks. The loads:
//   1. 0 at reset: 1 ms of clocks (the 28 ns left over per us at 108 MHz)
//   2. a second's end: the carry from nsec into sec
//   3. sec_lo all ones: the carry from sec_lo into sec_hi
//   4. sec all ones: sec wraps to 0
//   5. a load in the middle of a count (the leftover restarts)
//   6. random times, with reads at random clocks: sec_lo, sec_hi hold the
//      seconds of the last read of nsec, never newer ones
//   7. set_nsec at 1 s or more (csr.rdl: below 1 s): from the next clock
//      on, the time is normalized, the excess carried into the seconds
// PASS or FAIL at the end.
// WAVES: the RTC's view (5.sim/5.wavecrux/rtc_view.sv) to tb_rtc.fst, for
// WaveCrux and the pictures of lab 1 (1.labs/01.poor-student-RTC/2.sim,
// WAVES=1 bash run-sim.sh; make rtc-waves in 5.sim). Not the whole 1 ms of
// step 1: its first 3 us, then from 20 clocks before the first load on.
//==========================================================================

module tb_rtc #(
    parameter int N_RAND = 200,  // random loads in step 6
    parameter bit WAVES  = 1'b0  // 1: rtc_view to tb_rtc.fst
);
  import csr_pkg::*;
  import soc_pkg::*;

  localparam longint unsigned NS_PER_S = 64'd1_000_000_000;

  // the reset falls at 1 ns, not low from time 0: with random start values
  // (SEED) an asynchronous reset needs an edge before the first clock
  logic          arst_n = 1'b1;
  logic          clk;
  csr__out_t     from_csr;
  csr__rtc__in_t to_csr;

  rtc dut (
      .arst_n  (arst_n),
      .clk     (clk),
      .from_csr(from_csr),
      .to_csr  (to_csr)
  );

  initial #1ns arst_n = 1'b0;
  initial begin
    clk = 1'b0;
    forever #4.630ns clk = ~clk;  // about 108 MHz; only the count of clocks matters
  end

  //--------------------------------------------------------
  // the exact time: base + floor(n * 1000 / CLK_MHZ) ns
  //--------------------------------------------------------
  longint unsigned base_sec, base_ns, n;

  function automatic void expected(input longint unsigned k, output longint unsigned sec,
                                   output longint unsigned ns);
    longint unsigned t = base_ns + (k * 1000) / 64'(CLK_MHZ);
    sec = base_sec + t / NS_PER_S;
    ns  = t % NS_PER_S;
  endfunction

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
  // the CSR side: a load (write 1 to ctrl.load), reads of nsec
  //--------------------------------------------------------
  task automatic load(input longint unsigned sec, input longint unsigned ns);
    @(negedge clk);
    from_csr.rtc.set_sec_hi.sec.value = sec[63:32];
    from_csr.rtc.set_sec_lo.sec.value = sec[31:0];
    from_csr.rtc.set_nsec.nsec.value  = ns[29:0];
    from_csr.rtc.ctrl.load.value      = 1'b1;  // singlepulse: one clock
    @(negedge clk);
    from_csr.rtc.ctrl.load.value = 1'b0;
    base_sec = sec;
    base_ns  = ns;
    n        = 0;  // the clock edge just gone took the new time
  endtask

  // count clocks; read the time on each clock with probability rd_pct
  task automatic run(input int clocks, input int rd_pct, input string what);
    longint unsigned es, en, read_sec, read_ns;
    bit read_pending = 0;
    for (int i = 0; i < clocks; i++) begin
      // at the negedge: nsec now is the time of clock n
      expected(n, es, en);
      check(64'(to_csr.nsec.nsec.next) == en,
            $sformatf("%s: clock %0d, nsec %0d, expected %0d", what, n, to_csr.nsec.nsec.next, en));
      // the latch: the seconds of the last read of nsec
      if (read_pending) begin
        check({to_csr.sec_hi.sec.next, to_csr.sec_lo.sec.next} == read_sec,
              $sformatf("%s: clock %0d, seconds %h, expected %h (the read's) at %0d ns", what, n,
                        {to_csr.sec_hi.sec.next, to_csr.sec_lo.sec.next}, read_sec, read_ns));
      end
      from_csr.rtc.nsec.nsec.swacc = (rand_range(0, 99) < rd_pct);
      if (from_csr.rtc.nsec.nsec.swacc) begin
        read_sec     = es;
        read_ns      = en;
        read_pending = 1;
      end
      @(negedge clk);
      n++;
    end
    from_csr.rtc.nsec.nsec.swacc = 1'b0;
  endtask

  initial begin
    int seed;
    if ($value$plusargs("SEED=%d", seed)) begin
      rng = (seed == 0) ? 32'h1234_5678 : 32'(seed);
    end
    // only the fields of the RTC; rtc.sv reads no others
    from_csr.rtc.nsec.nsec.swacc      = 1'b0;
    from_csr.rtc.ctrl.load.value      = 1'b0;
    from_csr.rtc.set_nsec.nsec.value  = '0;
    from_csr.rtc.set_sec_lo.sec.value = '0;
    from_csr.rtc.set_sec_hi.sec.value = '0;
    #20ns;
    arst_n = 1'b1;
    base_sec = 0;
    base_ns  = 0;
    n        = 0;
    @(negedge clk);
    n = 1;  // one clock since the reset

    run(CLK_MHZ * 1000, 100, "1. from reset, 1 ms");
    load(64'd41, NS_PER_S - 2000);
    run(1000, 100, "2. nsec into sec");
    load(64'h0000_0000_FFFF_FFFF, NS_PER_S - 500);
    run(300, 100, "3. sec_lo into sec_hi");
    load('1, NS_PER_S - 500);
    run(300, 100, "4. sec wraps");
    load(64'd7, 64'd123);
    run(57, 100, "5. a load in a count");  // the leftover is part-way
    load(64'd7, 64'd123);
    run(500, 100, "5. a load in a count");
    for (int i = 0; i < N_RAND; i++) begin
      longint unsigned s;
      s = {rand32(), rand32()};
      if (i % 2 == 1) begin
        s[31:0] = '1;  // the sec_hi carry often
      end
      load(s, NS_PER_S - 64'(rand_range(1, 3000)));
      run(rand_range(50, 400), rand_range(0, 100), "6. random");
    end

    // 7. set_nsec at 1 s or more: a clock later the excess carries into the
    // seconds (the firmware reads 5 clocks after a write at the soonest)
    load(64'd9, NS_PER_S + 500);
    @(negedge clk);
    n++;
    run(300, 100, "7. set_nsec past 1 s");
    load(64'd9, 64'h3FFF_FFFF);
    @(negedge clk);
    n++;
    run(300, 100, "7. set_nsec at its top");

    $display("%s: tb_rtc, %0d checks, %0d failed", fails == 0 ? "PASS" : "FAIL", checks, fails);
    $finish;
  end

  // WaveCrux (make rtc-waves in 5.sim): the RTC under short names
  if (WAVES) begin : g_waves
    rtc_view rtc_view (
        .clk        (clk),
        .frac       (dut.frac),
        .frac_carry (dut.frac_carry),
        .nsec       (to_csr.nsec.nsec.next),
        .ns_carry   (dut.ns_carry),
        .sec        (dut.sec),
        .nsec_read  (from_csr.rtc.nsec.nsec.swacc),
        .sec_lo     (to_csr.sec_lo.sec.next),
        .sec_hi     (to_csr.sec_hi.sec.next),
        .load       (from_csr.rtc.ctrl.load.value),
        .set_nsec   (from_csr.rtc.set_nsec.nsec.value),
        .set_sec_lo (from_csr.rtc.set_sec_lo.sec.value),
        .set_sec_hi (from_csr.rtc.set_sec_hi.sec.value)
    );
    initial begin
      $dumpfile("tb_rtc.fst");
      $dumpvars(0, rtc_view);
      // step 1 is 1 ms of the same: its start, then its end (a simulator
      // without $dumpoff dumps all of it)
      #3us;
      $dumpoff;
      wait (n >= 64'(CLK_MHZ * 1000 - 20));
      $dumpon;
    end
  end : g_waves

endmodule : tb_rtc

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
