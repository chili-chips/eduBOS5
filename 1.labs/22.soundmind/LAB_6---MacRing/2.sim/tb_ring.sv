// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 6 bench: the MAC array with X as a ring (mac6_soc),
// against a model. The bench is the CPU, one access at a time, as
// tb_mac (step 3).
//
//   - random rings: 2^log2 bytes, log2(N) to 7, filled with random bytes
//     first; random windows (chunks), filters (rows), weights, scale and
//     clamp
//   - pushes: each a sample in at the head and the layer on the newest
//     chunks x N samples; every R output against the model's. The window
//     starts on any lane and wraps round the ring's end
//   - clocks: chunks x rows + 9 a push, as a step 3 layer
//   - the head goes back to byte 0 with ctrl.clear
//
// N: the lanes; SEED: the random rings; WAVES=1: tb_ring.fst.
//==========================================================================

module tb_ring
  import soc_pkg::*;
  import mac_pkg::*;
#(
    parameter int N     = 8,
    parameter int SEED  = 1,
    parameter int RINGS = 60,  // random rings
    parameter bit WAVES = 1'b0
);

  localparam int PAGE = 32'h6000_0000;
  localparam int W_ADR = PAGE + 32'h1_0000;
  localparam int P_ADR = PAGE + 32'h2_0000;
  localparam int X_ADR = PAGE + 32'h3_0000;
  localparam int R_ADR = PAGE + 32'h4_0000;

  // the registers, word offsets (mac6.rdl)
  localparam int R_CTRL = 0;
  localparam int R_W_BASE = 2;
  localparam int R_SHAPE = 3;
  localparam int R_X_IO = 4;
  localparam int R_POST = 5;
  localparam int R_LO = 6;
  localparam int R_HI = 7;
  localparam int R_CLOCKS = 8;
  localparam int R_RING = 9;
  localparam int R_PUSH = 10;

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
      $dumpfile("tb_ring.fst");
      $dumpvars(0, tb_ring);
    end
  end

  //--------------------------------------
  // The DUT
  //--------------------------------------
  soc_if bus (
      .arst_n (arst_n),
      .clk    (clk)
  );

  mac6_soc #(
      .N (N)
  ) dut (
      .bus (bus)
  );

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;
  int checks = 0;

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

  // call it just after a rising edge; it returns just after one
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

  task automatic rd32(int a, output int q);
    access(4'h0, a, 0, q);
  endtask

  task automatic reg_wr(int r, int d);
    wr32(PAGE + 4 * r, d);
  endtask

  task automatic reg_rd(int r, output int q);
    rd32(PAGE + 4 * r, q);
  endtask

  //--------------------------------------
  // The model: the ring, the filters, and an output
  //--------------------------------------
  localparam int ROWS = 4;  // filters on one window, at most
  localparam int CHUNKS = 128 / N;  // a window as long as the largest ring

  byte w_img[ROWS][CHUNKS*N];
  int  p_bias[ROWS];
  int  p_mul[ROWS];
  byte ring[128];
  int  head;

  // filter r on the newest chunks x N samples of a ring of size bytes
  function automatic longint model_out(int r, int chunks, int size, int shift, int lo, int hi);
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
    return v;
  endfunction

  //--------------------------------------
  // One random ring: its bytes, its filters, then pushes
  //--------------------------------------
  task automatic one_ring(int n);
    int log2 = $clog2(N) + ($urandom % (8 - $clog2(N)));
    int size = 1 << log2;
    int chunks = 1 + $urandom % (size / N);
    int rows = 1 + $urandom % ROWS;
    int shift = $urandom % 16;
    int lo = -(1 << ($urandom % 24));
    int hi = 1 << ($urandom % 24);
    int pushes = size + $urandom % (2 * size);
    int q, c0, c1;

    reg_wr(R_RING, log2);
    reg_wr(R_CTRL, 2);  // clocks, the head, to 0
    head = 0;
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

    for (int p = 0; p < pushes; p++) begin
      byte s = byte'($urandom);
      reg_rd(R_CLOCKS, c0);
      reg_wr(R_PUSH, int'(s) & 8'hFF);
      ring[head] = s;
      head       = (head + 1) % size;
      for (int r = 0; r < rows; r++) begin
        rd32(R_ADR + 4 * r, q);  // the first read waits for the layer
        check($sformatf("ring %0d (%0d bytes, %0d chunks), push %0d: R[%0d]", n, size, chunks, p,
                        r), q, model_out(r, chunks, size, shift, lo, hi));
      end
      reg_rd(R_CLOCKS, c1);
      check($sformatf("ring %0d: clocks a push", n), c1 - c0, rows * chunks + 9);
    end
  endtask

  //--------------------------------------
  // The test
  //--------------------------------------
  initial begin
    process::self().srandom(SEED);
    wait (arst_n === 1'b1);
    @(posedge clk);
    for (int n = 0; n < RINGS; n++) begin
      one_ring(n);
    end
    $display("tb_ring: N = %0d, %0d rings, %0d checks, %0d errors", N, RINGS, checks, errors);
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL");
    end
    $finish;
  end

  initial begin
    #50ms;
    $display("FAIL: timeout");
    $finish;
  end

endmodule : tb_ring

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
