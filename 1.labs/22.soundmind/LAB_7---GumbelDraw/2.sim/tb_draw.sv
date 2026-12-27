// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 7 bench: the MAC array and its draw on the bus (mac7_soc),
// against a model. The bench is the CPU, one access at a time, as tb_mac
// (step 3).
//
//   - random layers into R, the draw on: each drawn row against the
//     model's Gumbel-max (gumbel_pkg's noise, xorshift32 from the seed)
//   - between them, layers into X (to_x) and layers with the draw off:
//     neither may step the random numbers
//   - a new seed now and then: the draws start again from it
//   - the drawn row's read waits for the layer, as a read of R
//
// N: the lanes; SEED: the random layers; WAVES=1: tb_draw.fst.
//==========================================================================

module tb_draw
  import soc_pkg::*;
  import mac_pkg::*;
  import gumbel_pkg::*;
#(
    parameter int N      = 8,
    parameter int SEED   = 1,
    parameter int LAYERS = 300,  // random layers
    parameter bit WAVES  = 1'b0
);

  localparam int PAGE = 32'h6000_0000;
  localparam int W_ADR = PAGE + 32'h1_0000;
  localparam int P_ADR = PAGE + 32'h2_0000;
  localparam int X_ADR = PAGE + 32'h3_0000;
  localparam int R_ADR = PAGE + 32'h4_0000;
  localparam int PICK = R_ADR + 32'h100;

  // the registers, word offsets (mac7.rdl)
  localparam int R_CTRL = 0;
  localparam int R_W_BASE = 2;
  localparam int R_SHAPE = 3;
  localparam int R_X_IO = 4;
  localparam int R_POST = 5;
  localparam int R_LO = 6;
  localparam int R_HI = 7;
  localparam int R_DRAW = 9;
  localparam int R_SEED = 10;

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
      $dumpfile("tb_draw.fst");
      $dumpvars(0, tb_draw);
    end
  end

  //--------------------------------------
  // The DUT
  //--------------------------------------
  soc_if bus (
      .arst_n (arst_n),
      .clk    (clk)
  );

  mac7_soc #(
      .N (N)
  ) dut (
      .bus (bus)
  );

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;
  int checks = 0;
  int upsets = 0;  // draws the noise won: not the largest output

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

  //--------------------------------------
  // The model: the layer's outputs, then the draw
  //--------------------------------------
  localparam int ROWS = 32;
  localparam int CHUNKS = 64 / N;  // the inputs: 64 bytes of X at most

  byte         w_img [ROWS][CHUNKS*N];
  int          p_bias[ROWS];
  int          p_mul [ROWS];
  byte         x_img [CHUNKS*N];
  logic [31:0] rng;  // the model's next u

  function automatic logic [31:0] xorshift(logic [31:0] x);
    logic [31:0] y;
    y = x ^ (x << 13);
    y = y ^ (y >> 17);
    return y ^ (y << 5);
  endfunction

  function automatic longint out_of(int r, int chunks, int shift);
    longint z = 0;
    longint v;
    for (int i = 0; i < chunks * N; i++) begin
      z += longint'(w_img[r][i]) * longint'(x_img[i]);
    end
    v = z * longint'(p_mul[r]) + longint'(p_bias[r]);
    if (shift > 0) begin
      v += longint'(1) <<< (shift - 1);
    end
    return v >>> shift;  // lo, hi: wide enough to never clamp
  endfunction

  // the first row of the largest 16 x out + noise; steps the model's rng
  function automatic int model_pick(int rows, int chunks, int shift);
    longint best = 0;
    int     k = 0;
    for (int r = 0; r < rows; r++) begin
      longint s = 16 * out_of(r, chunks, shift) + longint'(noise(entry(rng)));
      rng = xorshift(rng);
      if (r == 0 || s > best) begin
        best = s;
        k    = r;
      end
    end
    return k;
  endfunction

  //--------------------------------------
  // One random layer
  //--------------------------------------
  task automatic one_layer(int n);
    int rows = 1 + $urandom % ROWS;
    int chunks = 1 + $urandom % CHUNKS;
    int shift = 14 + $urandom % 6;  // logits of tens to hundreds: the noise counts
    int kind = $urandom % 8;  // 0: into X; 1: the draw off; else: a draw
    int q, want, top;

    if ($urandom % 16 == 0) begin
      int s = $urandom | 1;
      reg_wr(R_SEED, s);
      rng = xorshift(s);
    end
    for (int i = 0; i < chunks * N; i += 4) begin
      int d = $urandom;
      wr32(X_ADR + i, d);
      for (int b = 0; b < 4; b++) begin
        x_img[i+b] = byte'(d >>> (8 * b));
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
      p_bias[r] = int'($urandom) >>> 15;  // +-2^16
      p_mul[r]  = int'($urandom % 129) - 64;
      wr32(P_ADR + 8 * r, p_bias[r]);
      wr32(P_ADR + 8 * r + 4, p_mul[r]);
    end
    reg_wr(R_W_BASE, 0);
    reg_wr(R_SHAPE, rows | (chunks << 8));
    reg_wr(R_X_IO, (kind == 0) ? (32'h1_0000 | (64 << 8)) : 0);  // to_x: into X at 64
    reg_wr(R_POST, shift << 8);
    reg_wr(R_LO, 32'h8000_0000);
    reg_wr(R_HI, 32'h7FFF_FFFF);
    reg_wr(R_DRAW, (kind == 1) ? 0 : 1);
    reg_wr(R_CTRL, 1);
    if (kind >= 2) begin
      top = 0;  // the largest output, no noise
      for (int r = 1; r < rows; r++) begin
        if (out_of(r, chunks, shift) > out_of(top, chunks, shift)) begin
          top = r;
        end
      end
      rd32(PICK, q);  // waits for the layer and its draw
      want = model_pick(rows, chunks, shift);
      check($sformatf("layer %0d (%0d rows, %0d chunks): drawn row", n, rows, chunks), q, want);
      if (want != top) begin
        upsets++;  // the noise picked a row that is not the largest
      end
    end
    else begin
      rd32(R_ADR, q);  // waits for the layer: the rng must not have moved
    end
  endtask

  //--------------------------------------
  // The test
  //--------------------------------------
  initial begin
    process::self().srandom(SEED);
    rng = xorshift(32'd1);  // as the reset leaves it
    wait (arst_n === 1'b1);
    @(posedge clk);
    for (int n = 0; n < LAYERS; n++) begin
      one_layer(n);
    end
    check("draws the noise won (none: no noise)", upsets > 0, 1);
    $display("tb_draw: N = %0d, %0d layers, %0d draws checked (%0d not the largest), %0d errors",
             N, LAYERS, checks - 1, upsets, errors);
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

endmodule : tb_draw

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
