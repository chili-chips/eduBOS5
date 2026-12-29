// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 3 bench: the MAC array on its bus (mac_soc), against a
// model. The bench is the CPU: it writes W, P and X and the registers,
// starts a layer and reads R, one access at a time, as soc_if.
//
//   - random layers: any shape that fits, any shift and clamp; each R
//     output against the model's (z * mul + bias) >> shift, rounded half
//     up, clamped
//   - chains: a layer writes its int8 outputs into X (to_x), the next
//     reads them; checked through the next one's R
//   - X by bytes: the CPU's sb, one byte enable, its byte on every lane
//   - the bus waits: a write into W right after start lands after the
//     layer; a read of R right after start gets its new outputs
//   - the registers: busy while a layer runs (a register read passes),
//     lanes_log2, and clocks = rows x chunks + 9
//
// Race-free: everything the bench drives changes with nonblocking
// assignments just after a rising edge; it samples rdy and rdat at the
// edge, before the design's flops change.
// N: the lanes; SEED: the random layers; WAVES=1: tb_mac.fst.
//==========================================================================

module tb_mac
  import soc_pkg::*;
  import mac_pkg::*;
#(
    parameter int N      = 8,
    parameter int SEED   = 1,
    parameter int LAYERS = 300,  // random layers
    parameter bit WAVES  = 1'b0,
    parameter int ROUND_BUG = 0  // mac_array's planted bug (1): it must fail
);

  localparam int W_CHUNKS = W_BYTES / N;
  localparam int PAGE = 32'h6000_0000;
  localparam int W_ADR = PAGE + 32'h1_0000;
  localparam int P_ADR = PAGE + 32'h2_0000;
  localparam int X_ADR = PAGE + 32'h3_0000;
  localparam int R_ADR = PAGE + 32'h4_0000;

  // the registers, word offsets (mac.rdl)
  localparam int R_CTRL = 0;
  localparam int R_STATUS = 1;
  localparam int R_W_BASE = 2;
  localparam int R_SHAPE = 3;
  localparam int R_X_IO = 4;
  localparam int R_POST = 5;
  localparam int R_LO = 6;
  localparam int R_HI = 7;
  localparam int R_CLOCKS = 8;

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
      $dumpfile("tb_mac.fst");
      $dumpvars(0, tb_mac);
    end
  end

  //--------------------------------------
  // The DUT
  //--------------------------------------
  soc_if bus (
      .arst_n (arst_n),
      .clk    (clk)
  );

  mac_soc #(
      .N         (N),
      .ROUND_BUG (ROUND_BUG)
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

  // a byte, as sb: one byte enable, the byte on every lane
  task automatic wr8(int a, int d);
    int q;
    access(4'b0001 << (a % 4), a, {4{d[7:0]}}, q);
  endtask

  task automatic reg_wr(int r, int d);
    wr32(PAGE + 4 * r, d);
  endtask

  task automatic reg_rd(int r, output int q);
    rd32(PAGE + 4 * r, q);
  endtask

  //--------------------------------------
  // The model: what the bench wrote, and a layer's outputs
  //--------------------------------------
  byte    w_img [W_BYTES];
  int     p_bias[ROWS_MAX];
  int     p_mul [ROWS_MAX];
  byte    x_img [X_BYTES];
  longint r_img [ROWS_MAX];

  typedef struct {
    int w_base;
    int rows;
    int chunks;
    int x_in;
    int x_out;
    bit to_x;
    int p_base;
    int shift;
    int lo;
    int hi;
  } lay_t;

  function automatic longint model_out(lay_t ly, int r);
    longint z = 0;
    longint v;
    int     p = (ly.p_base + r) % ROWS_MAX;
    for (int c = 0; c < ly.chunks; c++) begin
      for (int l = 0; l < N; l++) begin
        z += longint'(w_img[(ly.w_base+r*ly.chunks+c)*N+l]) * longint'(x_img[ly.x_in+c*N+l]);
      end
    end
    v = z * longint'(p_mul[p]) + longint'(p_bias[p]);
    if (ly.shift > 0) begin
      v += longint'(1) <<< (ly.shift - 1);
    end
    v = v >>> ly.shift;
    v = (v < ly.lo) ? ly.lo : (v > ly.hi) ? ly.hi : v;
    return v;
  endfunction

  task automatic model_run(lay_t ly);
    longint y[ROWS_MAX];
    for (int r = 0; r < ly.rows; r++) begin
      y[r] = model_out(ly, r);
    end
    for (int r = 0; r < ly.rows; r++) begin
      if (ly.to_x) begin
        x_img[ly.x_out+r] = byte'(y[r]);
      end
      else begin
        r_img[r] = y[r];
      end
    end
  endtask

  //--------------------------------------
  // The memories and a layer, through the bus
  //--------------------------------------
  task automatic w_write(int word, int d);
    wr32(W_ADR + 4 * word, d);
    for (int b = 0; b < 4; b++) begin
      w_img[4*word+b] = byte'(d >>> (8 * b));
    end
  endtask

  task automatic p_write(int e, int bias, int mul);
    wr32(P_ADR + 8 * e, bias);
    wr32(P_ADR + 8 * e + 4, mul);
    p_bias[e] = bias;
    p_mul[e]  = int'(shortint'(mul));
  endtask

  task automatic x_write(int word, int d);
    wr32(X_ADR + 4 * word, d);
    for (int b = 0; b < 4; b++) begin
      x_img[4*word+b] = byte'(d >>> (8 * b));
    end
  endtask

  task automatic layer_set(lay_t ly);
    reg_wr(R_W_BASE, ly.w_base);
    reg_wr(R_SHAPE, ly.rows | (ly.chunks << 8));
    reg_wr(R_X_IO, ly.x_in | (ly.x_out << 8) | (int'(ly.to_x) << 16));
    reg_wr(R_POST, ly.p_base | (ly.shift << 8));
    reg_wr(R_LO, ly.lo);
    reg_wr(R_HI, ly.hi);
  endtask

  // run it and check: its R outputs, or (to_x) only its clocks
  task automatic layer_run(lay_t ly, string name);
    int q;
    layer_set(ly);
    reg_wr(R_CTRL, 2);  // clocks to 0
    reg_wr(R_CTRL, 1);
    reg_rd(R_STATUS, q);
    check({name, ": busy"}, q & 1, 1);
    model_run(ly);
    for (int r = 0; r < ly.rows && !ly.to_x; r++) begin
      rd32(R_ADR + 4 * r, q);  // the first read waits for the layer
      check($sformatf("%s: R[%0d]", name, r), q, r_img[r]);
    end
    reg_rd(R_STATUS, q);  // an idle register read: the layer is done
    while ((q & 1) == 1) begin
      reg_rd(R_STATUS, q);
    end
    reg_rd(R_CLOCKS, q);
    check({name, ": clocks"}, q, ly.rows * ly.chunks + 9);
  endtask

  //--------------------------------------
  // Random layers
  //--------------------------------------
  function automatic lay_t random_layer(bit to_x);
    lay_t ly;
    int   in_chunks = X_BYTES / N;
    int   x_in_c = $urandom_range(in_chunks - 1);
    ly.chunks = $urandom_range(in_chunks - x_in_c, 1);
    ly.x_in   = x_in_c * N;
    ly.rows   = $urandom_range(ROWS_MAX, 1);
    ly.to_x   = 1'b0;
    ly.x_out  = 0;
    if (to_x) begin
      // its outputs below or above its inputs, never on them
      int below = ly.x_in;
      int above = X_BYTES - (ly.x_in + ly.chunks * N);
      int room = (below > above) ? below : above;
      if (room > 0) begin
        ly.to_x  = 1'b1;
        ly.rows  = $urandom_range((room < ROWS_MAX) ? room : ROWS_MAX, 1);
        ly.x_out = (below > above) ? $urandom_range(below - ly.rows) :
            ly.x_in + ly.chunks * N + $urandom_range(above - ly.rows);
      end
    end
    ly.w_base = $urandom_range(W_CHUNKS - ly.rows * ly.chunks);
    ly.p_base = $urandom_range(ROWS_MAX - 1);
    ly.shift  = $urandom_range(31);
    unique case ($urandom_range(2))
      0: begin  // no clamp
        ly.lo = 32'h8000_0000;
        ly.hi = 32'h7FFF_FFFF;
      end
      1: begin  // int8, as a ReLU
        ly.lo = 0;
        ly.hi = 127;
      end
      default: begin
        ly.lo = -int'($urandom_range(100000));
        ly.hi = int'($urandom_range(100000));
      end
    endcase
    if (ly.to_x) begin
      ly.lo = -128;
      ly.hi = 127;
    end
    return ly;
  endfunction

  //--------------------------------------
  // The tests
  //--------------------------------------
  int layers = 0;
  int chained = 0;

  initial begin
    int   q;
    lay_t ly;
    process::self().srandom(SEED);
    wait (arst_n === 1'b1);
    @(posedge clk);

    // the registers: what the array is
    reg_rd(R_STATUS, q);
    check("status: idle", q & 1, 0);
    check("status: lanes_log2", (q >> 8) & 15, $clog2(N));

    // every memory written once: they start as X
    for (int i = 0; i < W_BYTES / 4; i++) begin
      w_write(i, int'($urandom()));
    end
    for (int e = 0; e < ROWS_MAX; e++) begin
      p_write(e, int'($urandom_range(2000000)) - 1000000, int'($urandom_range(4000)) - 2000);
    end
    for (int i = 0; i < X_BYTES / 4; i++) begin
      x_write(i, int'($urandom()));
    end

    // X by bytes
    for (int i = 0; i < 16; i++) begin
      automatic int a = $urandom_range(X_BYTES - 1);
      automatic int d = $urandom_range(255);
      wr8(X_ADR + a, d);
      x_img[a] = byte'(d);
    end

    // random layers, some chained through X
    for (int k = 0; k < LAYERS; k++) begin
      ly = random_layer($urandom_range(3) == 0);
      layer_run(ly, $sformatf("layer %0d", k));
      layers++;
      if (ly.to_x) begin
        // the next reads what this one wrote
        automatic lay_t nx = random_layer(1'b0);
        nx.x_in   = (ly.x_out / N) * N;
        nx.chunks = $urandom_range((X_BYTES - nx.x_in) / N, 1);
        nx.w_base = $urandom_range(W_CHUNKS - nx.rows * nx.chunks);
        layer_run(nx, $sformatf("layer %0d, chained", k));
        layers++;
        chained++;
      end
    end

    // the bus waits: a W write and an R read right after start
    ly        = random_layer(1'b0);
    ly.w_base = 0;
    layer_set(ly);
    reg_wr(R_CTRL, 1);
    model_run(ly);  // with W as it was
    wr32(W_ADR, 32'h7F7F_7F7F);  // waits for the layer
    rd32(R_ADR, q);
    check("after the wait: R[0]", q, r_img[0]);
    for (int b = 0; b < 4; b++) begin
      w_img[b] = 8'sh7F;
    end
    layer_run(ly, "the W written while busy");
    layers += 2;

    if (errors == 0) begin
      $display("tb_mac: N = %0d, %0d layers (%0d chained), %0d checks", N, layers, chained,
               checks);
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s) of %0d checks", errors, checks);
    end
    $finish;
  end

  initial begin
    #50ms;
    $display("FAIL: timeout");
    $finish;
  end

endmodule : tb_mac

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
