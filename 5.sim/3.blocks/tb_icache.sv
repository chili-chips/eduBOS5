// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The instruction cache bench (2.rtl/3.eduSOC/icache.sv, run-icache.sh):
// CPU123 lab 10's programs (the riscv-tests) on eduBOS5 (3-state), each
// one's trace into rtl/NAME.trace, line for line as lab 11's ISS writes
// its trace (LAB_11---ISS/2.iss/iss-trace.cpp):
//
//   PC INSTR [xN=VALUE] [mADDR=BYTES]
//
// all in hex: the instruction's address and word, as it retires (RVFI);
// the register it wrote (none for x0); for a store, its address and the
// bytes it writes, the lowest address first. A store to TOHOST
// (0x8000_0008) ends the test: "tohost=V".
//
// One memory of 8 KB holds the program and its data, as lab 9's.
// ICACHE = 0: the core fetches from it straight, as from IMEM. ICACHE = 1:
// through the cache, from an IMEM (imem.sv) whose top holds the cache's
// lines, as in eduSOC. The cache fills them from the memory over a
// soc_if that answers each word after 0 to 7 clocks, at random. Loads
// and stores go to the memory straight. A store is answered after
// STORE_LAT clocks: the core holds its fetch meanwhile (store_stall). The
// cache keeps its lines from test to test: it sees test n at n x 8 KB, a
// new tag in each set, so the lines of the test before must go (the
// memory repeats every 8 KB).
//
// fence_i (5.sim/3.blocks/fence_i.S): the program rewrites a function,
// runs fence.i, calls it again; the cache must fetch the new code.
//
// run-icache.sh compares the traces. The bench fails when a test does not
// end, or when one of its own checks fails:
//  - a line filled twice in a row: a fill too many
//  - the next line filled for a 16-bit instruction: not needed
//  - a tag still valid after a sweep
//  - a fence.i that sweeps more than once
// tests.txt: one test a line, its name and its words (as lab 10).
//==========================================================================

module tb_icache #(
    parameter bit ICACHE      = 1'b1,  // 1: the fetch goes through the cache
    parameter int ICACHE_KB   = 1,
    parameter int ICACHE_LINE = 16,
    parameter bit PLUS_RVC    = 1'b0,  // eduBOS5's, and the cache's
    parameter int SEED        = 1,
    parameter int STORE_LAT   = 0,  // a store is answered after this many clocks
    parameter int MAX_INSTR   = 20_000  // a test that runs longer has hung
);
  import soc_pkg::*;
  import edubos5_pkg::*;

  localparam logic [31:0] TOHOST = 32'h8000_0008;
  localparam int WORDS = 2048;  // 8 KB, as lab 9's memory

  logic clk = 1'b0;
  logic arst_n = 1'b0;  // the core's, low before each test
  logic cache_rst_n = 1'b0;  // the cache's, once
  int   n_tests = 0;  // the tests run so far: the next one's 8 KB
  always begin
    #4.630ns clk = ~clk;  // about 108 MHz
  end

  logic [31:0] mem[WORDS];

  // a halfword of the memory
  function automatic logic [15:0] half_at(int h);
    logic [31:0] w;
    w = mem[(h/2)%WORDS];
    return (h % 2 == 1) ? w[31:16] : w[15:0];
  endfunction

  //--- the core ---
  cpu_pc_t     imem_addr;
  logic        imem_half, imem_rdy, imem_vld;
  logic [31:0] imem_rdat;
  logic [31:0] dmem_addr, dmem_wdat, dmem_rdat;
  we_bs_t      dmem_we;
  logic        dmem_vld, dmem_rdy, halted;
  logic        ram_ready = 1'b0, load_wait = 1'b0;
  logic        store_stall;  // a store waits: as edubos5's

  logic        rvfi_valid;
  logic [31:0] rvfi_insn, rvfi_pc_rdata, rvfi_rd_wdata, rvfi_rs1_rdata, rvfi_rs2_rdata;
  logic [31:0] rvfi_mem_wdata;
  logic [ 4:0] rvfi_rd_addr;

  edubos5 #(
      .PLUS_3STG (1),
      .PLUS_RVC  (PLUS_RVC)
  ) uut (
      .clk,
      .arst_n,
      .imem_addr,
      .imem_half,
      .imem_rdat,
      .imem_rdy,
      .imem_vld,
      .dmem_addr,
      .dmem_we,
      .dmem_strobe   (),
      .dmem_wdat,
      .dmem_rdat,
      .dmem_rdy,
      .dmem_vld,
      .halt          (1'b0),
      .halted,
      .cfu_req       (),
      .rvfi_valid,
      .rvfi_order    (),
      .rvfi_insn,
      .rvfi_trap     (),
      .rvfi_halt     (),
      .rvfi_intr     (),
      .rvfi_mode     (),
      .rvfi_ixl      (),
      .rvfi_rs1_addr (),
      .rvfi_rs2_addr (),
      .rvfi_rs1_rdata,
      .rvfi_rs2_rdata,
      .rvfi_rd_addr,
      .rvfi_rd_wdata,
      .rvfi_pc_rdata,
      .rvfi_pc_wdata (),
      .rvfi_mem_addr (),
      .rvfi_mem_rmask(),
      .rvfi_mem_wmask(),
      .rvfi_mem_rdata(),
      .rvfi_mem_wdata
  );

  //--- loads and stores: straight to the memory, a load a clock later ---
  // a store is answered after STORE_LAT clocks; the core holds its fetch meanwhile
  int st_wait = 0;  // the clocks the store has waited
  always @(posedge clk) begin
    dmem_rdat <= mem[dmem_addr[12:2]];
    ram_ready <= dmem_vld;
    load_wait <= dmem_vld & (dmem_we == NOWR) & ~ram_ready;
    st_wait   <= store_stall ? st_wait + 1 : 0;
    if (arst_n & dmem_vld & (dmem_we != NOWR) & (dmem_addr < 32'(4 * WORDS))) begin
      for (int i = 0; i < 4; i++) begin
        if (dmem_we[i]) begin
          mem[dmem_addr[12:2]][8*i+:8] <= dmem_wdat[8*i+:8];
        end
      end
    end
  end
  assign dmem_rdy = (ram_ready & load_wait)
                  | (dmem_vld & (dmem_we != NOWR) & (st_wait >= STORE_LAT));
  assign store_stall = dmem_vld & (dmem_we != NOWR) & ~dmem_rdy;

  //--- the fetch ---
  int n_fill = 0, n_wait = 0;  // lines filled, clocks the core waited
  int n_span = 0;  // 32-bit instructions taken across two lines
  int n_bad = 0;  // the bench's own checks that failed (g_cache)
  int n_sweep = 0, n_fence = 0;  // sweeps fence.i started, fence.i retired

  if (ICACHE) begin : g_cache
    soc_if fill (
        .arst_n (cache_rst_n),
        .clk    (clk)
    );
    logic      fence_i;
    imem_wr_t  line_wr;  // a fill's word into IMEM
    cpu_pc_t   raddr;  // the fetch, in this test's 8 KB
    soc_data_t NC_wrdat;  // no loads from IMEM here

    assign raddr = imem_addr + cpu_pc_t'(n_tests * WORDS);

    icache #(
        .ICACHE_KB   (ICACHE_KB),
        .ICACHE_LINE (ICACHE_LINE),
        .PLUS_RVC    (PLUS_RVC)
    ) u_icache (
        .arst_n  (cache_rst_n),
        .rvld    (~halted),
        .raddr   (raddr),
        .rhalf   (imem_half),
        .rquad   (rvc_quadrant_t'(imem_rdat[1:0])),
        .rrdy    (imem_rdy),
        .need    (imem_vld),
        .flush   (fence_i),
        .line_wr (line_wr),
        .mem     (fill)
    );

    // IMEM: every fetch is the cache's (rcache), from its slots at the top;
    // they start X, as a block RAM nothing wrote
    imem #(
        .PLUS_RVC     (PLUS_RVC),
        .ICACHE_WORDS (ICACHE_KB * 1024 / 4)
    ) u_imem (
        .clk    (clk),
        .rvld   (~halted),
        .raddr  (raddr),
        .rhalf  (imem_half),
        .rcache (1'b1),
        .rdat   (imem_rdat),
        .we     (line_wr.we),
        .lvld   (1'b0),
        .waddr  (line_wr.addr),
        .wdat   (line_wr.data),
        .wrdat  (NC_wrdat)
    );

    // fence.i taken, once (as soc_cpu): the lines go
    assign fence_i = imem_vld & imem_rdy & ~store_stall & (imem_rdat[6:0] == 7'b0001111)
                   & (imem_rdat[14:12] == 3'b001);

    // the memory behind it: each request answered after 0 to 7 clocks
    logic pend = 1'b0;  // a request seen, its answer to come
    int   lat;
    always @(posedge clk) begin
      if (fill.vld & ~pend) begin
        pend <= 1'b1;
        lat  <= $urandom % 8;
      end
      else if (pend & (lat > 0)) begin
        lat <= lat - 1;
      end
      if (fill.rdy) begin
        pend <= 1'b0;
      end
    end
    assign fill.rdy  = pend & (lat == 0);
    assign fill.rdat = mem[fill.addr[12:2]];

    // the tags start at random, as a block RAM after power-up: the reset
    // sweep must clear them all
    initial begin
      foreach (u_icache.tags[i]) begin
        u_icache.tags[i] = $urandom;
      end
    end

    // the counts, and the bench's own checks (above); a sweep between two
    // fills of a line is fine
    logic [31:0] last_fill;  // the line filled last
    bit          last_vld = 1'b0;
    bit          was_sweep = 1'b0;  // SWEEP in the clock before
    always @(posedge clk) begin
      if (cache_rst_n & fence_i) begin
        n_sweep++;
      end
      if (cache_rst_n & u_icache.miss) begin
        n_fill++;
        if (last_vld && (32'(u_icache.miss_line) == last_fill)) begin
          $display("ERROR: icache: line %h filled twice", u_icache.miss_line);
          n_bad++;
        end
        if (u_icache.hit_a && (u_icache.rquad != NOT_RVC)) begin
          $display("ERROR: icache: the next line filled for a 16-bit instruction");
          n_bad++;
        end
        last_fill <= 32'(u_icache.miss_line);
        last_vld  <= 1'b1;
      end
      if (u_icache.state == u_icache.SWEEP) begin
        last_vld <= 1'b0;
      end
      was_sweep <= (u_icache.state == u_icache.SWEEP);
      if (cache_rst_n && was_sweep && (u_icache.state != u_icache.SWEEP)) begin  // it just ended
        foreach (u_icache.tags[i]) begin
          if (u_icache.tags[i][$high(u_icache.tags[i])] !== 1'b0) begin
            $display("ERROR: icache: set %0d valid after a sweep", i);
            n_bad++;
          end
        end
      end
      if (imem_vld & imem_rdy & ~store_stall & u_icache.spans & (imem_rdat[1:0] == 2'b11)) begin
        n_span++;
      end
    end
  end : g_cache
  else begin : g_straight
    always @(posedge clk) begin
      int h;
      h         = 2 * int'(imem_addr) + int'(imem_half);
      imem_rdat <= {half_at(h + 1), half_at(h)};
    end
    assign imem_rdy = 1'b1;
  end : g_straight

  always @(posedge clk) begin
    if (arst_n & imem_vld & ~imem_rdy) begin
      n_wait++;
    end
  end

  always @(posedge clk) begin
    if (arst_n & rvfi_valid & (rvfi_insn[6:0] == 7'b0001111) & (rvfi_insn[14:12] == 3'b001)) begin
      n_fence++;
    end
  end

  //--- the trace ---
  bit    running = 1'b0;  // a test runs: trace its instructions
  bit    done;  // it wrote TOHOST
  int    commits, total = 0, ft;
  string line, name;

  always @(posedge clk) begin
    if (running && arst_n && rvfi_valid && !done) begin
      logic [31:0] st_addr;
      int          st_bytes;
      line = $sformatf("%08h %08h", rvfi_pc_rdata, rvfi_insn);
      if (rvfi_rd_addr != 5'd0) begin
        line = {line, $sformatf(" x%0d=%08h", rvfi_rd_addr, rvfi_rd_wdata)};
      end
      st_bytes = 0;
      if (rvfi_insn[6:0] == 7'b010_0011) begin  // STORE
        st_addr  = rvfi_rs1_rdata + {{20{rvfi_insn[31]}}, rvfi_insn[31:25], rvfi_insn[11:7]};
        st_bytes = 1 << rvfi_insn[13:12];
      end
      else if ({rvfi_insn[15:13], rvfi_insn[1:0]} == 5'b110_00) begin  // c.sw
        st_addr  = rvfi_rs1_rdata + {rvfi_insn[5], rvfi_insn[12:10], rvfi_insn[6], 2'b00};
        st_bytes = 4;
      end
      else if ({rvfi_insn[15:13], rvfi_insn[1:0]} == 5'b110_10) begin  // c.swsp
        st_addr  = rvfi_rs1_rdata + {rvfi_insn[8:7], rvfi_insn[12:9], 2'b00};
        st_bytes = 4;
      end
      if (st_bytes != 0) begin
        if (st_addr == TOHOST) begin
          line = {line, $sformatf(" tohost=%08h", rvfi_rs2_rdata)};
          done = 1'b1;
        end
        else begin
          line = {line, $sformatf(" m%08h=", st_addr)};
          for (int i = 0; i < st_bytes; i++) begin
            line = {line, $sformatf("%02h", rvfi_mem_wdata[8*((st_addr+i)%4)+:8])};
          end
        end
      end
      $fdisplay(ft, "%s", line);
      commits++;
    end
  end

  //--- the run ---
  initial begin
    int fl, words, n_ended, dummy;
    dummy = $urandom(SEED);
    fl    = $fopen("tests.txt", "r");
    if (fl == 0) begin
      $display("FAIL: no tests.txt");
      $finish;
    end
    n_ended = 0;
    repeat (3) @(negedge clk);
    cache_rst_n = 1'b1;
    while ($fscanf(fl, "%s %d", name, words) == 2) begin
      arst_n = 1'b0;
      for (int w = 0; w < WORDS; w++) begin
        mem[w] = '0;
      end
      $readmemh({"tests/", name, ".hex"}, mem);
      ft      = $fopen({"rtl/", name, ".trace"}, "w");
      commits = 0;
      done    = 1'b0;
      repeat (3) @(negedge clk);
      arst_n  = 1'b1;
      running = 1'b1;
      while (!done && (commits < MAX_INSTR)) begin
        @(negedge clk);
      end
      running = 1'b0;
      $fclose(ft);
      total += commits;
      n_tests++;
      if (done) begin
        n_ended++;
      end
      else begin
        $display("ERROR: %s: no end after %0d instructions", name, commits);
      end
    end
    $fclose(fl);
    $display("icache: ICACHE=%0d %0d KB, %0d-byte lines, PLUS_RVC=%0d: %0d tests, %0d ended",
             ICACHE, ICACHE_KB, ICACHE_LINE, PLUS_RVC, n_tests, n_ended);
    if (ICACHE && (n_sweep != n_fence)) begin
      $display("ERROR: icache: %0d sweeps for %0d fence.i", n_sweep, n_fence);
      n_bad++;
    end
    $display("icache: %0d instructions, %0d line fills, %0d clocks waited, %0d across lines",
             total, n_fill, n_wait, n_span);
    if ((n_ended == n_tests) && (n_tests > 0) && (n_bad == 0)) begin
      $display("PASS");
    end
    else begin
      $display("FAIL");
    end
    $finish;
  end

  initial begin
    #500ms;
    $display("FAIL: time out");
    $finish;
  end
endmodule : tb_icache

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
