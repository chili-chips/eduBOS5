// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The IMEM bench (2.rtl/2.eduBOS5/imem.sv), words (PLUS_RVC = 0) or
// halfwords (PLUS_RVC = 1), against a model of the memory:
//   1. the initial value: every word fetched and loaded, and with PLUS_RVC
//      fetched from its upper half too, against imem.hex (the same image)
//   2. random fetches at any alignment and loads, idle clocks; random bits
//      above IMEM's address, which it must ignore
//   3. UART writes mixed in, in a few words and anywhere, then the few
//      words read at every alignment
// The rules (imem.sv): an answer comes a clock after its request, and an
// output holds when nothing reads it. PLUS_RVC = 0: the fetch reads while
// rvld and no write, port B every clock with no write. PLUS_RVC = 1: a
// write takes both ports, else a load, else the fetch; rdat and wrdat
// carry the same 32 bits, from the halfword h on.
// PASS or FAIL at the end.
//==========================================================================

module tb_imem #(
    parameter bit PLUS_RVC = 1'b0,

    parameter int N_RAND = 20000  // random clocks in steps 2 and 3
);
  import soc_pkg::*;

  localparam int NW = IMEM_WORDS;

  localparam int AW = $clog2(NW);

  logic clk;
  initial begin
    clk = 1'b0;
    forever #4.630ns clk = ~clk;  // about 108 MHz
  end

  logic      rvld;
  soc_addr_t raddr;
  logic      rhalf;
  soc_data_t rdat;
  logic      we;
  logic      lvld;
  soc_addr_t waddr;
  soc_data_t wdat;
  soc_data_t wrdat;

  imem #(
      .PLUS_RVC (PLUS_RVC)
  ) dut (
      .clk   (clk),
      .rvld  (rvld),
      .raddr (raddr),
      .rhalf (rhalf),
      .rdat  (rdat),
      .we    (we),
      .lvld  (lvld),
      .waddr (waddr),
      .wdat  (wdat),
      .wrdat (wrdat)
  );

  int fails = 0, checks = 0;

  // the random numbers: xorshift32, the same in every simulator
  logic [31:0] rng = 32'h1234_5678;
  function automatic logic [31:0] rand32();
    rng ^= rng << 13;
    rng ^= rng >> 17;
    rng ^= rng << 5;
    return rng;
  endfunction

  task automatic check(input logic ok, input string what);
    checks++;
    if (ok !== 1'b1) begin
      fails++;
      if (fails <= 10) begin
        $display("%t FAIL: %s", $realtime, what);
      end
    end
  endtask

  //--------------------------------------
  // The model
  //--------------------------------------
  soc_data_t model[NW];

  // the word an address takes: its low AW bits
  function automatic int word(input soc_addr_t addr);
    return int'(addr[AW+SOC_ADDRL-1:SOC_ADDRL]);
  endfunction

  // the halfword h: of word h / 2, its upper half when h is odd
  function automatic logic [15:0] half(input int h);
    soc_data_t w;
    w = model[(h / 2) % NW];
    return (h % 2 == 1) ? w[31:16] : w[15:0];
  endfunction

  // what the fetch reads: the word, or the 32 bits from the halfword on
  function automatic soc_data_t fetched(input soc_addr_t addr, input logic upper);
    int h;
    if (PLUS_RVC == 1'b0) begin
      return model[word(addr)];
    end
    h = 2 * word(addr) + int'(upper);
    return {half((h + 1) % (2 * NW)), half(h)};
  endfunction

  // the answers due at the next clock, once a read has set them
  soc_data_t want_rdat, want_wrdat;
  logic      rdat_set = 1'b0, wrdat_set = 1'b0;
  string     what = "";

  // one clock: check the last request's answers, then drive the next and
  // work out its answers; a write goes into the model
  task automatic step(input logic rv, input soc_addr_t ra, input logic rh, input logic w,
                      input logic lv, input soc_addr_t wa, input soc_data_t wd);
    @(negedge clk);
    if (rdat_set) begin
      check(rdat === want_rdat, $sformatf("rdat %h, wants %h (%s)", rdat, want_rdat, what));
    end
    if (wrdat_set) begin
      check(wrdat === want_wrdat, $sformatf("wrdat %h, wants %h (%s)", wrdat, want_wrdat, what));
    end
    rvld  = rv;
    raddr = ra;
    rhalf = rh;
    we    = w;
    lvld  = lv;
    waddr = wa;
    wdat  = wd;
    what  = $sformatf("rvld %b word %0d half %b, we %b lvld %b word %0d", rv, word(ra), rh, w,
                      lv, word(wa));
    if (PLUS_RVC == 1'b0) begin
      if (rv && !w) begin
        want_rdat = fetched(ra, rh);
        rdat_set  = 1'b1;
      end
      if (!w) begin
        want_wrdat = model[word(wa)];
        wrdat_set  = 1'b1;
      end
    end
    else if (!w && (lv || rv)) begin
      want_rdat  = lv ? model[word(wa)] : fetched(ra, rh);
      want_wrdat = want_rdat;
      rdat_set   = 1'b1;
      wrdat_set  = 1'b1;
    end
    if (w) begin
      model[word(wa)] = wd;
    end
  endtask

  // an address in IMEM's page: in the few words, or anywhere; random bits
  // above IMEM's
  function automatic soc_addr_t rand_addr(input logic [31:0] r);
    soc_addr_t a;
    a = r[0] ? soc_addr_t'(r[4:1]) : soc_addr_t'(r[5+:AW]);
    a[27:AW+SOC_ADDRL] = r[31:AW+SOC_ADDRL+4];
    return a;
  endfunction

  // a random clock: a write when wr and 1 in 4, a load 1 in 4, a fetch
  // 7 in 8
  task automatic rand_step(input logic wr);
    logic [31:0] r, ra, wa;
    r  = rand32();
    ra = rand32();
    wa = rand32();
    step(r[2:0] != 3'd0, rand_addr(ra), r[3], wr && (r[5:4] == 2'd0), r[7:6] == 2'd0,
         rand_addr(wa), rand32());
  endtask

  initial begin
    int seed;
    rvld  = 1'b0;
    raddr = '0;
    rhalf = 1'b0;
    we    = 1'b0;
    lvld  = 1'b0;
    waddr = '0;
    wdat  = '0;
    $readmemh("imem.hex", model);
    if ($value$plusargs("SEED=%d", seed)) begin
      rng = 32'(seed) ^ 32'h1234_5678;
    end
    void'(rand32());

    // 1. the initial value
    for (int i = 0; i < NW; i++) begin
      step(1'b1, soc_addr_t'(i), 1'b0, 1'b0, 1'b1, soc_addr_t'(i), '0);
      if (PLUS_RVC == 1'b1) begin
        step(1'b1, soc_addr_t'(i), 1'b0, 1'b0, 1'b0, '0, '0);
        step(1'b1, soc_addr_t'(i), 1'b1, 1'b0, 1'b0, '0, '0);
      end
    end

    // 2. random fetches and loads
    for (int i = 0; i < N_RAND; i++) begin
      rand_step(1'b0);
    end

    // 3. UART writes mixed in; then the few words at every alignment, the
    // last word's upper half (h + 1 wraps to 0) among them
    for (int i = 0; i < N_RAND; i++) begin
      rand_step(1'b1);
    end
    for (int i = 0; i < 16; i++) begin
      step(1'b1, soc_addr_t'(i), 1'b0, 1'b0, 1'b0, '0, '0);
      step(1'b1, soc_addr_t'(i), 1'b1, 1'b0, 1'b0, '0, '0);
      step(1'b0, '0, 1'b0, 1'b0, 1'b1, soc_addr_t'(i), '0);
    end
    step(1'b1, soc_addr_t'(NW - 1), 1'b1, 1'b0, 1'b0, '0, '0);
    step(1'b0, '0, 1'b0, 1'b0, 1'b0, '0, '0);
    step(1'b0, '0, 1'b0, 1'b0, 1'b0, '0, '0);

    if (fails == 0) begin
      $display("PASS: tb_imem PLUS_RVC=%0d, %0d checks", PLUS_RVC, checks);
    end
    else begin
      $display("FAIL: tb_imem PLUS_RVC=%0d, %0d of %0d checks", PLUS_RVC, fails, checks);
    end
    $finish;
  end

endmodule : tb_imem

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
