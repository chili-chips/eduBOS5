// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, bonus 3 bench: the MAC array with X as a ring and a result
// queue (macq_soc), against a model. The bench is the CPU, one access at
// a time, as tb_ring (step 6).
//
//   - random rings and filters, as tb_ring; the queue on
//   - bursts of pushes, 0 to slots + 3, then pops, 0 to all that wait
//     and a few more: so the queue fills, wraps, overflows and runs dry
//   - after each burst (the array idle): counts.entries, counts.free and
//     flags.overflow against the model's; each pop against the model's
//     oldest result; a pop of an empty queue reads 0
//   - flags.overflow stays up until a write of 1, and only then
//   - PLUS_PUSHPOP: some pushes are push-and-pop reads, each checked as
//     a pop; PLUS_POP_VALID: some pops read popv, its valid bit checked
//     too; outq says which the chip has
//
// BUG plants a bug in mac_queue; the bench must fail. 1: the pointers one
// slot short; 2 (with PLUS_POP_VALID): the valid bit one result early.
// N: the lanes; SLOTS: the queue; SEED; WAVES=1: tb_queue.fst.
//==========================================================================

module tb_queue
  import soc_pkg::*;
  import mac_pkg::*;
#(
    parameter int N      = 8,
    parameter int SLOTS          = 16,
    parameter bit PLUS_PUSHPOP   = 1'b0,
    parameter bit PLUS_POP_VALID = 1'b0,
    parameter int BUG            = 0,
    parameter int SEED   = 1,
    parameter int RINGS  = 40,  // random rings
    parameter int BURSTS = 30,  // bursts a ring
    parameter bit WAVES  = 1'b0
);

  localparam int PAGE = 32'h6000_0000;
  localparam int W_ADR = PAGE + 32'h1_0000;
  localparam int P_ADR = PAGE + 32'h2_0000;
  localparam int X_ADR = PAGE + 32'h3_0000;
  localparam int PP_ADR = PAGE + 32'h4_0400;  // push-and-pop: R's window, 1 KB up

  // the registers, word offsets (macq.rdl)
  localparam int R_CTRL = 0;
  localparam int R_STATUS = 1;
  localparam int R_W_BASE = 2;
  localparam int R_SHAPE = 3;
  localparam int R_X_IO = 4;
  localparam int R_POST = 5;
  localparam int R_LO = 6;
  localparam int R_HI = 7;
  localparam int R_RING = 9;
  localparam int R_PUSH = 10;
  localparam int R_OUTQ = 11;
  localparam int R_COUNTS = 12;
  localparam int R_FLAGS = 13;
  localparam int R_POP = 14;
  localparam int R_POPV = 15;

  //--------------------------------------
  // Clock, reset
  //--------------------------------------
  logic clk = 1'b0;
  logic arst_n = 1'b0;

  initial begin
    forever begin
      #4.630ns clk = ~clk;  // 108 MHz
    end
  end

  initial begin
    repeat (4) @(posedge clk);
    arst_n <= 1'b1;
  end

  initial begin
    if (WAVES) begin
      $dumpfile("tb_queue.fst");
      $dumpvars(0, tb_queue);
    end
  end

  //--------------------------------------
  // The DUT
  //--------------------------------------
  soc_if bus (
      .arst_n (arst_n),
      .clk    (clk)
  );

  macq_soc #(
      .N     (N),
      .SLOTS          (SLOTS),
      .PLUS_PUSHPOP   (PLUS_PUSHPOP),
      .PLUS_POP_VALID (PLUS_POP_VALID),
      .BUG            (BUG)
  ) dut (
      .bus (bus)
  );

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;
  int checks = 0;
  int overflows = 0;  // bursts that overflowed: the bench must see some
  int wraps = 0;  // results through the queue: many times its size
  int pushpops = 0;  // push-and-pop reads
  int popvs = 0;  // popv reads

  task automatic check(string what, longint got, longint want);
    checks++;
    if (got != want) begin
      errors++;
      if (errors <= 20) begin
        $display("ERROR %0t: %s: %0d, want %0d", $time, what, got, want);
      end
    end
  endtask

  //--------------------------------------
  // The CPU: one access at a time, held until rdy
  //--------------------------------------
  initial begin
    bus.vld  <= 1'b0;
    bus.addr <= '0;
    bus.we   <= '0;
    bus.wdat <= '0;
  end

  task automatic access(logic [3:0] we, int a, int d, output int q);
    bus.vld  <= 1'b1;
    bus.addr <= soc_addr_t'(a >>> 2);
    bus.we   <= we;
    bus.wdat <= d;
    do begin
      @(posedge clk);
    end while (bus.rdy !== 1'b1);
    q = int'(bus.rdat);
    bus.vld <= 1'b0;
  endtask

  task automatic wr32(int a, int d);
    int q;
    access(4'hF, a, d, q);
  endtask

  task automatic reg_wr(int r, int d);
    wr32(PAGE + 4 * r, d);
  endtask

  task automatic reg_rd(int r, output int q);
    access(4'h0, PAGE + 4 * r, 0, q);
  endtask

  // until the array is idle: its last outputs are in the queue
  task automatic wait_idle();
    int q;
    do begin
      reg_rd(R_STATUS, q);
    end while (q[0] == 1'b1);
  endtask

  //--------------------------------------
  // The model: the ring, the filters, the queue
  //--------------------------------------
  localparam int ROWS = 3;
  localparam int CHUNKS = 128 / N;

  byte w_img[ROWS][CHUNKS*N];
  int  p_bias[ROWS];
  int  p_mul[ROWS];
  byte ring[128];
  int  head;
  int  fifo[$];  // the results that wait
  bit  ovf;  // the sticky flag

  function automatic int model_out(int r, int chunks, int size, int shift, int lo, int hi);
    longint z = 0;
    longint v;
    int     first = (head - chunks * N + 2 * size) % size;
    for (int i = 0; i < chunks * N; i++) begin
      z += longint'(w_img[r][i]) * longint'(ring[(first+i)%size]);
    end
    v = z * longint'(p_mul[r]) + longint'(p_bias[r]);
    if (shift > 0) begin
      v += longint'(1) <<< (shift - 1);
    end
    v = v >>> shift;
    v = (v < lo) ? lo : (v > hi) ? hi : v;
    return int'(v);
  endfunction

  // the oldest result out of the model, as pop reads it; with PLUS_POP_VALID,
  // as popv and push-and-pop read it: the valid bit over 31 bits
  function automatic int model_pop(bit with_valid);
    int v;
    if (fifo.size() == 0) begin
      return 0;
    end
    v = fifo.pop_front();
    return with_valid ? {1'b1, v[30:0]} : v;
  endfunction

  // a sample in, as push, or as push-and-pop: then its pop is checked
  task automatic one_push(byte s, string at);
    int q, want;
    if (PLUS_PUSHPOP && ($urandom % 2)) begin
      want = model_pop(PLUS_POP_VALID);
      access(4'h0, PP_ADR + 4 * (int'(s) & 8'hFF), 0, q);
      check({at, ": push-and-pop"}, q, want);
      pushpops++;
      wraps++;
    end
    else begin
      reg_wr(R_PUSH, int'(s) & 8'hFF);
    end
  endtask

  // a pop, as pop or popv
  task automatic one_pop(string at);
    int q, want;
    if (PLUS_POP_VALID && ($urandom % 2)) begin
      want = model_pop(1'b1);
      reg_rd(R_POPV, q);
      check({at, " (popv)"}, q, want);
      popvs++;
    end
    else begin
      want = model_pop(1'b0);
      reg_rd(R_POP, q);
      check(at, q, want);
    end
    wraps++;
  endtask

  // the counters and the flag, against the model's
  task automatic check_counts(string at);
    int q;
    reg_rd(R_COUNTS, q);
    check({at, ": entries"}, q & 'h7F, fifo.size());
    check({at, ": free"}, (q >> 8) & 'h7F, SLOTS - fifo.size());
    reg_rd(R_FLAGS, q);
    check({at, ": overflow"}, q & 1, ovf);
  endtask

  //--------------------------------------
  // One random ring: its filters, then bursts
  //--------------------------------------
  task automatic one_ring(int n);
    int log2 = $clog2(N) + ($urandom % (8 - $clog2(N)));
    int size = 1 << log2;
    int chunks = 1 + $urandom % (size / N);
    int rows = 1 + $urandom % ROWS;
    int shift = $urandom % 16;
    int lo = -(1 << ($urandom % 24));
    int hi = 1 << ($urandom % 24);
    int q;

    reg_wr(R_RING, log2);
    reg_wr(R_OUTQ, 1);
    reg_wr(R_CTRL, 2);  // clocks, the head, the queue to 0
    head = 0;
    fifo.delete();
    for (int i = 0; i < size / 4; i++) begin
      int d = $urandom;
      wr32(X_ADR + 4 * i, d);
      for (int b = 0; b < 4; b++) begin
        ring[4*i+b] = byte'(d >>> (8 * b));
      end
    end
    for (int r = 0; r < rows; r++) begin
      for (int i = 0; i < chunks * N; i += 4) begin
        int d = $urandom;
        wr32(W_ADR + (r * chunks * N + i), d);
        for (int b = 0; b < 4; b++) begin
          w_img[r][i+b] = byte'(d >>> (8 * b));
        end
      end
      p_bias[r] = int'($urandom) >>> ($urandom % 32);
      p_mul[r]  = int'(shortint'($urandom));
      wr32(P_ADR + 8 * r, p_bias[r]);
      wr32(P_ADR + 8 * r + 4, p_mul[r]);
    end
    reg_wr(R_W_BASE, 0);
    reg_wr(R_SHAPE, rows | (chunks << 8));
    reg_wr(R_X_IO, 0);
    reg_wr(R_POST, shift << 8);
    reg_wr(R_LO, lo);
    reg_wr(R_HI, hi);
    check_counts($sformatf("ring %0d, empty", n));

    for (int b = 0; b < BURSTS; b++) begin
      int pushes = $urandom % (SLOTS / rows + 4);
      int pops = $urandom % (fifo.size() + pushes * rows + 3);
      bit lost = 1'b0;
      for (int p = 0; p < pushes; p++) begin
        byte s = byte'($urandom);
        one_push(s, $sformatf("ring %0d, burst %0d: push %0d", n, b, p));
        ring[head] = s;
        head       = (head + 1) % size;
        for (int r = 0; r < rows; r++) begin
          if (fifo.size() < SLOTS) begin
            fifo.push_back(model_out(r, chunks, size, shift, lo, hi));
          end
          else begin
            lost = 1'b1;
          end
        end
      end
      ovf |= lost;
      overflows += lost;
      wait_idle();
      check_counts($sformatf("ring %0d, burst %0d, %0d pushes", n, b, pushes));
      for (int p = 0; p < pops; p++) begin
        one_pop($sformatf("ring %0d, burst %0d: pop %0d", n, b, p));
      end
      check_counts($sformatf("ring %0d, burst %0d, %0d pops", n, b, pops));
      if (ovf && ($urandom % 2)) begin
        reg_wr(R_FLAGS, 0);  // a 0 leaves it up
        check_counts($sformatf("ring %0d, burst %0d, flags written 0", n, b));
        reg_wr(R_FLAGS, 1);  // a 1 clears it
        ovf = 1'b0;
        check_counts($sformatf("ring %0d, burst %0d, flags written 1", n, b));
      end
    end
  endtask

  //--------------------------------------
  // The test
  //--------------------------------------
  initial begin
    process::self().srandom(SEED);
    wait (arst_n === 1'b1);
    @(posedge clk);
    begin
      int q;
      reg_rd(R_OUTQ, q);
      check("outq.size", (q >> 8) & 'h7F, SLOTS);
      check("outq.pushpop", (q >> 16) & 1, PLUS_PUSHPOP);
      check("outq.pop_valid", (q >> 17) & 1, PLUS_POP_VALID);
    end
    for (int n = 0; n < RINGS; n++) begin
      one_ring(n);
    end
    check("bursts that overflowed: some", longint'(overflows > 0), 1);
    check("push-and-pops: some", longint'(pushpops > 0), longint'(PLUS_PUSHPOP));
    check("popv reads: some", longint'(popvs > 0), longint'(PLUS_POP_VALID));
    $display("tb_queue: N = %0d, SLOTS = %0d, PUSHPOP = %0d, POP_VALID = %0d, BUG = %0d: %0d rings, %0d pops (%0d push-and-pop, %0d popv), %0d overflows, %0d checks, %0d errors",
             N, SLOTS, PLUS_PUSHPOP, PLUS_POP_VALID, BUG, RINGS, wraps, pushpops, popvs,
             overflows, checks, errors);
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL");
    end
    $finish;
  end

  initial begin
    #100ms;
    $display("FAIL: timeout");
    $finish;
  end

endmodule : tb_queue

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
