// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 12 bench: eduSOC's SDRAM controller, sdram_ctrl, alone, against
// the SDRAM model (5.sim/0.models/sdram_model.sv), which checks every
// command against the datasheets: power-up, tRCD, tRAS, tRP, tRC, tRFC,
// tWR, tMRD, the CAS latency, setup and hold, the refresh, the data that
// fades without it. The bench is the bus master, with a reference memory.
//
// The tests, in order:
//   1. power-up: the first request waits for the init (200 us)
//   2. every bank, the first and last row and column: write, read back
//   3. byte masks: all 16, each over a known word
//   4. row changes in one bank, back and forth
//   5. N_RANDOM random reads and writes, random byte masks, random gaps,
//      over few rows (so words come back) and anywhere
//   6. speed: back to back, the SDRAM clocks a word takes: N_SPEED words
//      in a row (sequential), anywhere (random), and two streams taking
//      turns (a read stream at 0 and a write stream 64 KB + 1 KB on, as
//      code and data); then bursts of 32 reads after a pause, the mean
//      clocks from vld to rdy; then CPU-like: 4 x N_SPEED accesses in
//      bursts of 1 to 8 (instruction fetches in a row, data reads and
//      writes in 4 KB), random gaps between; the clocks from vld to rdy:
//      min, mean, 99th percentile, max
//   7. nothing but refresh for longer than tREF, then every word written
//      read back: the data must still be there
//   8. TRAFFIC=1 only (and test 1 before it, none else): standard traffic
//      for the address maps, N_TRAFFIC accesses a pattern: sequential
//      read, write; memcpy, two and three streams 4 KB, 64 KB, 1 MB apart
//      (memcpy also 1 KB more); strides of 1, 4, 16 KB; random; a CPU's
//      data alone (stack, globals, heap); a frame buffer read with CPU
//      writes between; test 6's CPU-like. Each: the SDRAM clocks an
//      access, the ACTIVATE an access, the clocks from vld to rdy (mean,
//      99th percentile, max)
// And all along:
//   - the model sees no violation; no row fades
//   - no bus fight: the controller drives DQ only while the model does not
//   - the controller drives DQ exactly in the SDRAM clocks of a WRITE
//   - rdy only while vld
//   - each word written is in the chip where the address map puts it
//     (the model's memory, by bank, row, column)
//   - a REFRESH at least every REFI_NS (and a few clocks), and as many
//     as the time asks; LAZY_REFRESH: at least every 7 x REFI_NS (6 with
//     OPEN_PAGE), and at most that many fewer
//
// OPEN_PAGE, LAZY_REFRESH, BANK_INTERLEAVE, BANK_XOR: sdram_ctrl's, lab 12
// part 2.
//
// The refresh is 16 times faster than on the chip (REFI_NS), and the model
// forgets 16 times sooner (tREF 4 ms): the bench sees 4096 refreshes in a
// few ms. Test 8 wants the chip's rate: -GREFI_NS=15625 (run-sim.sh's
// TRAFFIC=1 sets it).
//
// TRACE=1: the pins of one write and one read (test 2's first two) to
// access.csv, for the drawings (0.doc/draw-lab12.py).
//==========================================================================

module tb_sdram_ctrl
  import sdram_pkg::*;
#(
    parameter int SEED     = 1,
    parameter int INIT_US  = T_INIT_US,  // as on the chip
    parameter int REFI_NS  = 977,        // 1/16 of the chip's 15625
    parameter int N_RANDOM = 4000,
    parameter int N_SPEED  = 1024,
    parameter bit TRACE    = 1'b0,
    parameter bit TRAFFIC  = 1'b0,  // 1: test 1, then test 8 only
    parameter int N_TRAFFIC = 2048,  // test 8: the accesses of each pattern
    // sdram_ctrl's (lab 12, part 2)
    parameter bit OPEN_PAGE       = 1'b0,
    parameter bit LAZY_REFRESH    = 1'b0,
    parameter bit BANK_INTERLEAVE = 1'b0,
    parameter bit BANK_XOR        = 1'b0
);

  localparam realtime T_CLK = 9.259ns;  // 108 MHz
  localparam int T_REF_US = REFI_NS * REF_ROWS / 1000;  // the model forgets after it

  //--------------------------------------
  // The controller and the SDRAM
  //--------------------------------------
  logic        clk = 1'b0;
  logic        ce;
  logic        arst_n = 1'b0;
  logic        vld = 1'b0;
  core_addr_t  addr = '0;
  sdram_dqm_t  we = '0;
  sdram_data_t wdat = '0;
  logic        rdy;
  sdram_data_t rdat;
  wire  [31:0] dq;

  initial begin
    forever begin
      #(T_CLK / 2) clk = ~clk;
    end
  end

  // ce: every second clock, as eduSOC's strobe_54
  always_ff @(negedge arst_n or posedge clk) begin
    if (arst_n == 1'b0) begin
      ce <= 1'b0;
    end
    else begin
      ce <= ~ce;
    end
  end

  sdram_if pad ();

  sdram_ctrl #(
      .CLK_MHZ (108),
      .INIT_US (INIT_US),
      .REFI_NS         (REFI_NS),
      .OPEN_PAGE       (OPEN_PAGE),
      .LAZY_REFRESH    (LAZY_REFRESH),
      .BANK_INTERLEAVE (BANK_INTERLEAVE),
      .BANK_XOR        (BANK_XOR)
  ) dut (
      .arst_n   (arst_n),
      .clk      (clk),
      .ce       (ce),
      .vld      (vld),
      .addr     (addr),
      .we       (we),
      .wdat     (wdat),
      .rdy      (rdy),
      .rdat     (rdat),
      .pad      (pad),
      .sdram_dq (dq)
  );

  sdram_model #(
      .T_INIT_US (INIT_US),
      .T_REF_US  (T_REF_US)
  ) u_sdram (
      .clk   (pad.clk),
      .cke   (pad.cke),
      .cs_n  (pad.cs_n),
      .ras_n (pad.ras_n),
      .cas_n (pad.cas_n),
      .we_n  (pad.wen_n),
      .ba    (pad.ba),
      .addr  (pad.addr),
      .dqm   (pad.dqm),
      .dq    (dq)
  );

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      if (errors <= 20) begin
        $display("ERROR %t: %s", $realtime, what);
      end
    end
  endtask

  // the controller's DQ enables, one flop a pin: 1 lets the pin go
  logic [31:0] dq_hiz;
  for (genvar i = 0; i < 32; i++) begin : g_hiz
    assign dq_hiz[i] = dut.g_dq[i].hiz;
  end

  // no bus fight: the model drives DQ, and so does a pin of ours
  int fights = 0;
  always @(dq_hiz or u_sdram.driving) begin
    if (u_sdram.driving && (dq_hiz != '1)) begin
      fights++;
      check(0, "bus fight: the controller and the SDRAM both drive DQ");
    end
  end

  // at each rising edge of the SDRAM clock: DQ ours exactly with a WRITE
  logic [2:0] cmd;
  assign cmd = {pad.ras_n, pad.cas_n, pad.wen_n};
  always @(posedge pad.clk) begin
    if (cmd == CMD_WRITE) begin
      check(dq_hiz == '0, "a WRITE without its word on DQ");
    end
    else begin
      check(dq_hiz == '1, $sformatf("DQ driven with command %b, not a WRITE", cmd));
    end
  end

  // rdy only while vld
  always @(posedge clk) begin
    if (arst_n) begin
      check(!(rdy && !vld), "rdy without vld");
    end
  end

  // the refresh: the time between two, the longest
  realtime t_ref_last = 0;
  realtime ref_gap_max = 0;
  int      n_ref = 0;
  always @(posedge pad.clk) begin
    if (cmd == CMD_REFRESH) begin
      if ((n_ref >= 2) && ($realtime - t_ref_last > ref_gap_max)) begin
        ref_gap_max = $realtime - t_ref_last;
      end
      t_ref_last = $realtime;
      n_ref++;
    end
  end

  //--------------------------------------
  // Random numbers: xorshift32, the same in every simulator
  //--------------------------------------
  logic [31:0] rnd_state = 32'd1;

  function automatic logic [31:0] rnd();
    rnd_state ^= rnd_state << 13;
    rnd_state ^= rnd_state >> 17;
    rnd_state ^= rnd_state << 5;
    return rnd_state;
  endfunction

  // lo to hi, both included
  function automatic int rnd_range(input int lo, input int hi);
    return lo + int'(rnd() % 32'(hi - lo + 1));
  endfunction

  //--------------------------------------
  // The bus master, and the reference memory
  //--------------------------------------
  sdram_data_t ref_mem   [int];
  logic [ 3:0] ref_known [int];  // the bytes written
  int          n_wr = 0;
  int          n_rd = 0;
  int          n_bad = 0;
  int          lat_wr_min = 1000;
  int          lat_wr_max = 0;
  int          lat_rd_min = 1000;
  int          lat_rd_max = 0;
  int          lat_sum = 0;  // all the clocks from vld to rdy, and the accesses
  int          lat_n = 0;
  int          lat_last;  // of the last access
  int          lat_max = 0;
  int          lat_hist      [64];  // how many accesses took each number of clocks
  int          n_misplaced = 0;  // words written elsewhere than the address map says

  // the clocks from vld to rdy since lat_reset
  function automatic void lat_reset();
    lat_hist = '{default: 0};
    lat_sum  = 0;
    lat_n    = 0;
    lat_max  = 0;
  endfunction

  function automatic void lat_note(input int c);
    lat_last = c;
    lat_sum += c;
    lat_n++;
    lat_hist[(c < 63) ? c : 63]++;
    lat_max = (c > lat_max) ? c : lat_max;
  endfunction

  function automatic int lat_p99();
    int n = 0;
    for (int c = 0; c < 64; c++) begin
      n += lat_hist[c];
      if (n * 100 >= lat_n * 99) begin
        return c;
      end
    end
    return 64;
  endfunction

  // what the map XORs into the bus's bank (BANK_INTERLEAVE): nothing, or
  // with BANK_XOR the row's bits, 2 at a time
  function automatic sdram_ba_t bank_hash(input sdram_row_t r);
    if (!BANK_XOR) begin
      return '0;
    end
    return r[1:0] ^ r[3:2] ^ r[5:4] ^ r[7:6] ^ r[9:8] ^ {1'b0, r[10]};
  endfunction

  // where a bus address sits in the chip: bank, row, column
  function automatic core_addr_t chip_of(input core_addr_t a);
    logic [ADDR_WIDTH-1:0] x;
    core_addr_t            p;
    if (!BANK_INTERLEAVE) begin
      return a;
    end
    x     = a;
    p.row = x[COL_WIDTH+BANK_WIDTH+:ROW_WIDTH];
    p.ba  = x[COL_WIDTH+:BANK_WIDTH] ^ bank_hash(p.row);
    p.col = x[0+:COL_WIDTH];
    return p;
  endfunction

  function automatic int cpu_min(input int hist[64]);
    for (int c = 0; c < 64; c++) begin
      if (hist[c] != 0) begin
        return c;
      end
    end
    return 64;
  endfunction

  // one request, from a clock edge to its rdy; another may follow at once
  task automatic access(input bit write, input core_addr_t a, input sdram_dqm_t be,
                        input sdram_data_t d, output sdram_data_t q, output int clks);
    vld  <= 1'b1;
    addr <= a;
    we   <= write ? be : '0;
    wdat <= d;
    clks = 0;
    do begin
      @(posedge clk);
      clks++;
      if (clks > 50_000) begin  // no rdy in 0.46 ms, the 200 us init included: a hang
        $display("FAIL: tb_sdram_ctrl, no rdy for a request");
        $finish;
      end
    end while (rdy !== 1'b1);
    q = rdat;
    vld <= 1'b0;
    we  <= '0;
  endtask

  task automatic write_word(input core_addr_t a, input sdram_dqm_t be, input sdram_data_t d);
    sdram_data_t q;
    int          c;
    access(1'b1, a, be, d, q, c);
    lat_note(c);
    n_wr++;
    lat_wr_min = (c < lat_wr_min) ? c : lat_wr_min;
    lat_wr_max = (c > lat_wr_max) ? c : lat_wr_max;
    if (!ref_mem.exists(int'(a))) begin
      ref_mem[int'(a)]   = '0;
      ref_known[int'(a)] = '0;
    end
    for (int b = 0; b < 4; b++) begin
      if (be[b]) begin
        ref_mem[int'(a)][b*8+:8] = d[b*8+:8];
      end
    end
    ref_known[int'(a)] |= be;
    // the word is in the chip where the address map puts it
    for (int b = 0; b < 4; b++) begin
      if (be[b] && (u_sdram.mem[int'(chip_of(a))][b*8+:8] !== d[b*8+:8])) begin
        n_misplaced++;
        check(0, $sformatf("address %h: the word is not at bank %0d row %0d col %0d", a,
                           chip_of(a).ba, chip_of(a).row, chip_of(a).col));
        break;
      end
    end
  endtask

  task automatic read_word(input core_addr_t a, input string test);
    sdram_data_t q;
    int          c;
    logic [ 3:0] k;
    access(1'b0, a, '0, '0, q, c);
    lat_note(c);
    n_rd++;
    lat_rd_min = (c < lat_rd_min) ? c : lat_rd_min;
    lat_rd_max = (c > lat_rd_max) ? c : lat_rd_max;
    k = ref_known.exists(int'(a)) ? ref_known[int'(a)] : 4'h0;
    for (int b = 0; b < 4; b++) begin
      if (k[b] && (q[b*8+:8] !== ref_mem[int'(a)][b*8+:8])) begin
        n_bad++;
        check(0, $sformatf("%s: bank %0d row %0d col %0d: read %h, want %h (bytes %b)", test,
                           a.ba, a.row, a.col, q, ref_mem[int'(a)], k));
        break;
      end
    end
  endtask

  // the bus address of bank b, row r, column c (BANK_INTERLEAVE: the bus
  // has the bank between the row and the column; BANK_XOR: XORed with
  // the row's bits)
  function automatic core_addr_t at(input int b, input int r, input int c);
    core_addr_t x;
    x.ba  = sdram_ba_t'(b);
    x.row = sdram_row_t'(r);
    x.col = sdram_col_t'(c);
    if (BANK_INTERLEAVE) begin
      x = {x.row, x.ba ^ bank_hash(x.row), x.col};
    end
    return x;
  endfunction

  // back to back, n words from the list: the SDRAM clocks a word takes
  function automatic real per_word(input realtime t, input int n);
    return t / (2 * T_CLK) / n;
  endfunction

  // CPU-like: n accesses in bursts of 1 to 8, random gaps between;
  // instruction fetches in a row (a jump now and then) in 16 KB at
  // 256 KB, data reads and writes in 4 KB at 512 KB
  task automatic cpu_like(input int n_acc, input string test);
    int pc = 21'h01_0000;
    int n;
    int done = 0;
    while (done < n_acc) begin
      repeat ((rnd_range(0, 3) == 0) ? rnd_range(20, 200) : rnd_range(1, 10)) @(posedge clk);
      n = rnd_range(1, 8);
      for (int i = 0; i < n; i++) begin
        unique case (rnd_range(0, 19))
          0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11: begin  // fetch the next instruction
            pc = (rnd_range(0, 15) == 0) ? 21'h01_0000 + rnd_range(0, 4095) : pc + 1;
            read_word(core_addr_t'(pc), test);
          end
          12, 13, 14, 15: read_word(core_addr_t'(21'h02_0000 + rnd_range(0, 1023)), test);
          default: write_word(core_addr_t'(21'h02_0000 + rnd_range(0, 1023)), 4'hf, rnd());
        endcase
        done++;
      end
    end
  endtask

  //--------------------------------------
  // Test 8 (TRAFFIC=1): standard traffic, for the address maps. Each
  // pattern N_TRAFFIC accesses; its numbers: the SDRAM clocks an access,
  // the ACTIVATE an access (the row misses), and the clocks from vld to
  // rdy. Word addresses: KB_W words a KB
  //--------------------------------------
  localparam int KB_W = 256;
  localparam int TOP = 2 ** ADDR_WIDTH;  // the words in the chip
  realtime tr_t0;
  int      tr_act;

  function automatic void tr_begin();
    lat_reset();
    tr_act = u_sdram.n_activate;
    tr_t0  = $realtime;
  endfunction

  function automatic void tr_end(input string name);
    $write("%t 8. %s: %0.2f SDRAM clocks an access, %0.2f ACTIVATE an access; ", $realtime, name,
           per_word($realtime - tr_t0, lat_n), real'(u_sdram.n_activate - tr_act) / lat_n);
    $display("vld to rdy: mean %0.2f, 99 %% %0d, max %0d", real'(lat_sum) / lat_n, lat_p99(),
             lat_max);
  endfunction

  function automatic core_addr_t word(input int w);
    return core_addr_t'(w % TOP);
  endfunction

  task automatic traffic();
    int apart  [3] = '{4 * KB_W, 64 * KB_W, 1024 * KB_W};  // 4 KB, 64 KB, 1 MB
    int stride[3] = '{1 * KB_W, 4 * KB_W, 16 * KB_W};
    int n = N_TRAFFIC;
    int x;
    int sp;
    int hp;
    int fb;
    int k;
    int done;

    // one area, in a row: a read, then a write (memset)
    tr_begin();
    for (int i = 0; i < n; i++) begin
      read_word(word(i), "8. sequential");
    end
    tr_end("sequential read");
    tr_begin();
    for (int i = 0; i < n; i++) begin
      write_word(word(i), 4'hf, rnd());
    end
    tr_end("sequential write");

    // memcpy: a read at 0, a write some distance on, in turn; and 1 KB more
    foreach (apart[j]) begin
      for (int e = 0; e < 2; e++) begin
        x = apart[j] + e * KB_W;
        tr_begin();
        for (int i = 0; i < n / 2; i++) begin
          read_word(word(i), "8. memcpy");
          write_word(word(x + i), 4'hf, rnd());
        end
        tr_end($sformatf("memcpy %0d KB", x / KB_W));
      end
    end

    // two streams read in turn (a dot product)
    foreach (apart[j]) begin
      tr_begin();
      for (int i = 0; i < n / 2; i++) begin
        read_word(word(i), "8. two streams");
        read_word(word(apart[j] + i), "8. two streams");
      end
      tr_end($sformatf("two streams %0d KB", apart[j] / KB_W));
    end

    // three streams (a vector add c = a + b): a at 0, b one distance on, c two
    foreach (apart[j]) begin
      tr_begin();
      for (int i = 0; i < n / 3; i++) begin
        read_word(word(i), "8. three streams");
        read_word(word(apart[j] + i), "8. three streams");
        write_word(word(2 * apart[j] + i), 4'hf, rnd());
      end
      tr_end($sformatf("three streams %0d KB", apart[j] / KB_W));
    end

    // strided reads (a column of a matrix)
    foreach (stride[j]) begin
      tr_begin();
      for (int i = 0; i < n; i++) begin
        read_word(word(i * stride[j]), "8. stride");
      end
      tr_end($sformatf("stride %0d KB", stride[j] / KB_W));
    end

    // random: anywhere, a third writes
    tr_begin();
    for (int i = 0; i < n; i++) begin
      if (rnd_range(0, 2) == 0) begin
        write_word(word(int'(rnd())), 4'hf, rnd());
      end
      else begin
        read_word(word(int'(rnd())), "8. random");
      end
    end
    tr_end("random");

    // a CPU's data only (code in block RAM): bursts of 1 to 8, random gaps;
    // the stack near the top (8 KB), globals low (2 KB at 1 KB), the heap
    // (256 KB at 256 KB) in short runs
    sp   = TOP - 512;
    hp   = 64 * KB_W;
    done = 0;
    tr_begin();
    while (done < n) begin
      repeat ((rnd_range(0, 3) == 0) ? rnd_range(20, 200) : rnd_range(1, 10)) @(posedge clk);
      k = rnd_range(1, 8);
      for (int i = 0; i < k; i++) begin
        unique case (rnd_range(0, 9))
          0, 1, 2, 3: begin  // the stack: around sp, which moves now and then
            if (rnd_range(0, 7) == 0) begin
              sp += rnd_range(-32, 32);
              sp = (sp < TOP - 8 * KB_W) ? TOP - 8 * KB_W : (sp > TOP - 16) ? TOP - 16 : sp;
            end
            if (rnd_range(0, 1) == 0) begin
              write_word(word(sp + rnd_range(0, 15)), 4'hf, rnd());
            end
            else begin
              read_word(word(sp + rnd_range(0, 15)), "8. CPU data");
            end
          end
          4, 5, 6: begin  // globals: 3 reads in 4
            if (rnd_range(0, 3) == 0) begin
              write_word(word(KB_W + rnd_range(0, 2 * KB_W - 1)), 4'hf, rnd());
            end
            else begin
              read_word(word(KB_W + rnd_range(0, 2 * KB_W - 1)), "8. CPU data");
            end
          end
          default: begin  // the heap: an object now and then, its words in a run
            hp = (rnd_range(0, 7) == 0) ? 64 * KB_W + rnd_range(0, 256 * KB_W - 1) : hp + 1;
            if (rnd_range(0, 2) == 0) begin
              write_word(word(hp), 4'hf, rnd());
            end
            else begin
              read_word(word(hp), "8. CPU data");
            end
          end
        endcase
        done++;
      end
    end
    tr_end("CPU data");

    // a frame buffer at 4 MB read in a row (the scan-out), the CPU's
    // writes in 64 KB at 256 KB: one in 4
    fb = 4096 * KB_W;
    tr_begin();
    for (int i = 0; i < n; i++) begin
      if (i % 4 == 3) begin
        write_word(word(64 * KB_W + rnd_range(0, 64 * KB_W - 1)), 4'hf, rnd());
      end
      else begin
        read_word(word(fb), "8. frame buffer");
        fb++;
      end
    end
    tr_end("frame buffer and CPU");

    // test 6's CPU-like traffic: code and data
    tr_begin();
    cpu_like(n, "8. CPU-like");
    tr_end("CPU-like");
  endtask

  //--------------------------------------
  // The end: the refresh, the model, the totals
  //--------------------------------------
  task automatic finish(input realtime t0_init);
    int      n_refresh;
    realtime refi;
    int      refi_clks;
    int      owed_max;

    // the refresh: often enough, and as many as the time asks. The
    // controller's timer, in whole SDRAM clocks; LAZY_REFRESH: 7 may be
    // owed (6 with OPEN_PAGE: tRAS max), and the timer runs that many more
    // times in tREF
    refi_clks = REFI_NS * 1000 / 18_518;
    owed_max  = 0;
    if (LAZY_REFRESH) begin
      owed_max  = OPEN_PAGE ? min2(REF_GAP_MAX - 1, T_RAS_MAX_NS / REFI_NS) : REF_GAP_MAX - 1;
      refi_clks = refi_clks * REF_ROWS / (REF_ROWS + owed_max);
    end
    refi      = refi_clks * 2 * T_CLK;
    n_refresh = int'(($realtime - t0_init - INIT_US * 1us) / refi) - owed_max;
    check(n_ref >= n_refresh, $sformatf("%0d REFRESH in %0.1f us, want %0d", n_ref,
                                        ($realtime - t0_init) / 1us, n_refresh));
    check(ref_gap_max <= ((owed_max > 0) ? owed_max : 1) * refi + 8 * 2 * T_CLK, $sformatf(
          "the longest time without REFRESH %0.1f ns, the timer's %0.1f ns", ref_gap_max / 1ns,
          refi / 1ns));
    check(u_sdram.errors == 0, $sformatf("the SDRAM model: %0d violation(s); the first:\n%s",
                                         u_sdram.errors, u_sdram.first_error));
    check(u_sdram.faded == 0, $sformatf("%0d row(s) faded", u_sdram.faded));
    check(n_misplaced == 0, $sformatf("%0d word(s) not where the address map puts them", n_misplaced));

    $write("tb_sdram_ctrl: %0d writes, %0d reads, %0d wrong, %0d out of place; ", n_wr, n_rd, n_bad,
           n_misplaced);
    $display("%0d REFRESH, the longest gap %0.0f ns", n_ref, ref_gap_max / 1ns);
    $display("tb_sdram_ctrl: clocks from vld to rdy: write %0d-%0d, read %0d-%0d", lat_wr_min,
             lat_wr_max, lat_rd_min, lat_rd_max);
    $display("tb_sdram_ctrl: model: %0d ACTIVATE, %0d PRECHARGE, %0d violations, %0d bus fights",
             u_sdram.n_activate, u_sdram.n_precharge, u_sdram.errors, fights);
    $display("%s: tb_sdram_ctrl", errors == 0 ? "PASS" : "FAIL");
    $finish;
  endtask

  //--------------------------------------
  // TRACE=1: the pins of one write and one read
  //--------------------------------------
  int  csv;
  bit  tracing = 1'b0;

  function automatic string hex_or_z(input logic [31:0] v);
    if (v === 'z) begin
      return "z";
    end
    if ($isunknown(v)) begin
      return "x";
    end
    return $sformatf("%h", v);
  endfunction

  // a line at every change: the last line of a time has the settled values
  always_comb begin
    if (tracing) begin
      $fdisplay(csv, "%0.3f,%0d,%0d,%0d,%b,%0d,%h,%b,%s,%0d,%0d,%0d,%0d", $realtime, clk, ce,
                pad.clk, cmd, pad.ba, pad.addr, pad.dqm, hex_or_z(dq), (dq_hiz == '0),
                u_sdram.driving, vld, rdy);
    end
  end

  //--------------------------------------
  // The tests
  //--------------------------------------
  initial begin : tests
    int          c;
    sdram_data_t q;
    core_addr_t  a;
    realtime     t0;
    realtime     t0_init;
    int          rows      [6];
    core_addr_t  list      [N_SPEED];
    realtime     t_wr;
    realtime     t_rd;

    rnd_state = (SEED == 0) ? 1 : SEED;
    rows = '{0, 1, 2, 1023, 1024, 2047};

    #(5 * T_CLK);
    arst_n = 1'b1;
    @(posedge clk);

    // 1. power-up: the first write waits for the init
    t0      = $realtime;
    t0_init = t0;
    if (TRACE) begin
      csv = $fopen("access.csv", "w");
      $fdisplay(csv, "t_ns,clk,ce,sdram_clk,cmd,ba,a,dqm,dq,ctrl_drives,sdram_drives,vld,rdy");
    end
    write_word(at(0, 0, 0), 4'hf, 32'h0000_0000);
    check($realtime - t0 >= INIT_US * 1us, $sformatf(
          "power-up: the first write done after %0.1f us, before the %0d us init",
          ($realtime - t0) / 1us, INIT_US));
    $display("%t 1. power-up: the first write after %0.1f us", $realtime, ($realtime - t0) / 1us);
    lat_wr_min = 1000;  // the latencies from here on
    lat_wr_max = 0;
    if (TRAFFIC) begin
      traffic();
      finish(t0_init);
    end

    // 2. every bank, the first and last rows and columns; the first write
    //    and read traced
    repeat (20) @(posedge clk);
    tracing = TRACE;
    write_word(at(1, 5, 9), 4'hf, 32'hcafe_f00d);
    repeat (3) @(posedge clk);
    read_word(at(1, 5, 9), "2. traced");
    repeat (6) @(posedge clk);
    tracing = 1'b0;
    if (TRACE) begin
      $fclose(csv);
    end
    for (int b = 0; b < 4; b++) begin
      foreach (rows[r]) begin
        write_word(at(b, rows[r], 0), 4'hf, {8'(b), 8'(r), 16'h0000});
        write_word(at(b, rows[r], 255), 4'hf, {8'(b), 8'(r), 16'hffff});
      end
    end
    for (int b = 0; b < 4; b++) begin
      foreach (rows[r]) begin
        read_word(at(b, rows[r], 0), "2. banks, rows");
        read_word(at(b, rows[r], 255), "2. banks, rows");
      end
    end
    $display("%t 2. banks, rows, columns: %0d words", $realtime, 2 + 4 * 6 * 2);

    // 3. byte masks: each of the 16 over a word written whole
    for (int m = 0; m < 16; m++) begin
      a = at(m % 4, 100 + m, 7 * m);
      write_word(a, 4'hf, 32'h1122_3344);
      write_word(a, 4'(m), 32'haabb_ccdd);
      read_word(a, $sformatf("3. byte mask %b", 4'(m)));
    end
    $display("%t 3. byte masks: all 16", $realtime);

    // 4. one bank, rows back and forth: each needs a new ACTIVATE
    for (int i = 0; i < 8; i++) begin
      write_word(at(2, 300 + (i % 2), i), 4'hf, rnd());
    end
    for (int i = 0; i < 8; i++) begin
      read_word(at(2, 300 + ((i + 1) % 2), i ^ 1), "4. row changes");
    end
    $display("%t 4. row changes", $realtime);

    // 5. random: reads and writes, byte masks, gaps
    for (int i = 0; i < N_RANDOM; i++) begin
      if (rnd_range(0, 3) == 0) begin
        a = core_addr_t'(rnd());  // anywhere
      end
      else begin
        a = at(rnd_range(0, 3), rows[rnd_range(0, 5)], rnd_range(0, 15));  // a few rows
      end
      if (rnd_range(0, 1) == 0) begin
        write_word(a, (rnd_range(0, 3) == 0) ? 4'(rnd()) : 4'hf, rnd());
      end
      else begin
        read_word(a, "5. random");
      end
      unique case (rnd_range(0, 9))
        0, 1, 2, 3: begin  // back to back
        end
        4, 5, 6, 7: repeat (rnd_range(1, 4)) @(posedge clk);
        8:       repeat (rnd_range(5, 40)) @(posedge clk);
        default: repeat (rnd_range(200, 2000)) @(posedge clk);  // refreshes meanwhile
      endcase
    end
    $display("%t 5. random: %0d reads, %0d writes so far", $realtime, n_rd, n_wr);

    // 6. speed: back to back; sequential, random, two streams in turn
    for (int k = 0; k < 5; k++) begin
      for (int i = 0; i < N_SPEED; i++) begin
        list[i] = (k == 0) ? core_addr_t'(21'h04_0000 + i) : core_addr_t'(rnd());
      end
      if (k < 2) begin  // all written, then all read
        t0 = $realtime;
        for (int i = 0; i < N_SPEED; i++) begin
          write_word(list[i], 4'hf, rnd());
        end
        t_wr = $realtime - t0;
        t0   = $realtime;
        for (int i = 0; i < N_SPEED; i++) begin
          read_word(list[i], "6. speed");
        end
        t_rd = $realtime - t0;
        $display("%t 6. %s: write %0.2f, read %0.2f SDRAM clocks a word", $realtime,
                 (k == 0) ? "sequential" : "random", per_word(t_wr, N_SPEED),
                 per_word(t_rd, N_SPEED));
      end
      else if (k == 3) begin  // bursts of 32 reads, each after a pause (idle bus)
        lat_sum = 0;
        lat_n   = 0;
        for (int j = 0; j < N_SPEED / 32; j++) begin
          repeat (200) @(posedge clk);
          for (int i = 0; i < 32; i++) begin
            read_word(core_addr_t'(21'h08_0000 + 32 * j + i), "6. bursts");
          end
        end
        $display("%t 6. bursts after a pause: %0.2f clocks (108 MHz) from vld to rdy", $realtime,
                 real'(lat_sum) / lat_n);
      end
      else if (k == 4) begin  // CPU-like: bursts of accesses, gaps between
        lat_reset();
        cpu_like(4 * N_SPEED, "6. CPU");
        $write("%t 6. CPU-like: %0d accesses, clocks (108 MHz) from vld to rdy: ", $realtime, lat_n);
        $display("min %0d, mean %0.2f, 99 %% %0d, max %0d", cpu_min(lat_hist),
                 real'(lat_sum) / lat_n, lat_p99(), lat_max);
      end
      else begin  // a read at 0 (code), a write 64 KB + 1 KB on (data), in turn
        t0 = $realtime;
        for (int i = 0; i < N_SPEED / 2; i++) begin
          read_word(core_addr_t'(21'h00_0000 + i), "6. streams");
          write_word(core_addr_t'(21'h00_4100 + i), 4'hf, rnd());
        end
        $display("%t 6. two streams: %0.2f SDRAM clocks a word", $realtime,
                 per_word($realtime - t0, N_SPEED));
      end
    end

    // 7. nothing but refresh for longer than tREF, then all back
    #((T_REF_US + 100) * 1us);
    foreach (ref_mem[k]) begin
      read_word(core_addr_t'(k), "7. after tREF");
    end
    $display("%t 7. %0d words read back after %0d us of refresh only", $realtime, ref_mem.size(),
             T_REF_US + 100);

    finish(t0_init);
  end

endmodule : tb_sdram_ctrl

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 12: SDRAM
// -----------------------------------------------------------------------------
