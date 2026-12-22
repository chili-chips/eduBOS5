// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 20, part 6 bench: the Copper and the blitter, from the CPU's bus.
// spr_bridge (108 MHz) and spr_soc (part 4's engine, the Copper, the
// blitter, on the 74.25 MHz pixel clock), on the screen's time base, as
// part 4's bench. The bench is the CPU.
//
// The Copper:
//   - timing: a list of 211 writes on 9 lines, one line of them 200 long.
//     Each frame, at the engine's port: every entry once, in order, never
//     before its line; the first of each line within 6 clocks of the
//     blanking before it; the long line runs over into the picture, in
//     order
//   - beside the CPU: a frame of CPU writes and reads to the engine while
//     the Copper runs: every CPU read right, every Copper write there
//   - its place: cop_stat.pc at two points of the frame
//   - off: no write the frame after
//   - on the screen: a palette write at line 300 shows from line 300, a
//     sprite's X from line 301
// The blitter: the glyph RAM's second port is the bench's, with the
// screen's reads in the clocks it is not free. 200 blits with random
// glyphs (D on A or B too), shift, rows, minterms; free in the blanking
// only, then at random. After each, the whole RAM against the model,
// which blits row by row as the hardware does. A start while busy is
// ignored.
//
// WAVES=1: tb_copper_blit.fst.
//==========================================================================

module tb_copper_blit
  import soc_pkg::*;
  import hdmi_pkg::*;
  import spr_pkg::*;
  import cb_pkg::*;
#(
    parameter bit WAVES = 1'b0
);

  localparam video_mode_e MODE = MODE_1280X720_CEA;
  localparam vmode_t T = vmode(MODE);
  localparam int HA = int'(T.h.active);
  localparam int HT = int'(T.h.total);
  localparam int VA = int'(T.v.active);
  localparam int VT = int'(T.v.total);
  localparam int N_BLITS = 200;

  // the control registers, word offsets from CSR_BASE (spr6.rdl)
  localparam int R_COP_CTRL = 8;
  localparam int R_COP_STAT = 9;
  localparam int R_BLT_GLYPHS = 10;
  localparam int R_BLT_CTRL = 11;
  localparam int R_BLT_STAT = 12;

  //--------------------------------------
  // Clocks, resets, the screen time base
  //--------------------------------------
  logic clk = 1'b0;  // the pixel clock, 74.25 MHz
  logic clk_cpu = 1'b0;  // the CPU's, 108 MHz
  logic srst_n = 1'b0;
  logic arst_n = 1'b0;
  pos_t x;
  pos_t y;

  initial begin
    forever begin
      #6.734ns clk = ~clk;
    end
  end

  initial begin
    forever begin
      #4.630ns clk_cpu = ~clk_cpu;
    end
  end

  initial begin
    repeat (4) @(posedge clk);
    srst_n <= 1'b1;
  end

  initial begin
    repeat (4) @(posedge clk_cpu);
    arst_n <= 1'b1;
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      x <= '0;
      y <= '0;
    end
    else if (x == pos_t'(HT - 1)) begin
      x <= '0;
      y <= (y == pos_t'(VT - 1)) ? '0 : y + 1'b1;
    end
    else begin
      x <= x + 1'b1;
    end
  end

  initial begin
    if (WAVES) begin
      $dumpfile("tb_copper_blit.fst");
      $dumpvars(0, tb_copper_blit);
    end
  end

  //--------------------------------------
  // The glyph RAM's second port, as video_blit has it: the blitter's when
  // free, else the screen's (here a random read)
  //--------------------------------------
  logic       [7:0] gmem     [4096];
  logic       [7:0] gref     [4096];  // the model
  bit               free_rand = 1'b0;  // 0: free in the blanking; 1: at random
  logic             rnd_bit;
  logic             free;
  glyph_acc_t       acc;
  glyph_row_t       g_rdata;

  always @(posedge clk) begin
    rnd_bit <= 1'($urandom);
  end

  assign free = (free_rand == 1'b1) ? rnd_bit : ((x >= pos_t'(HA)) || (y >= pos_t'(VA)));

  always @(posedge clk) begin
    if ((free == 1'b1) && (acc.req == 1'b1) && (acc.we == 1'b1)) begin
      gmem[acc.addr] <= acc.wdata;
    end
    else if (free == 1'b1) begin
      g_rdata <= gmem[acc.addr];
    end
    else begin
      g_rdata <= gmem[12'($urandom)];
    end
  end

  //--------------------------------------
  // The DUT: the bridge and the sprites' side
  //--------------------------------------
  soc_if bus (
      .arst_n (arst_n),
      .clk    (clk_cpu)
  );

  logic      req;
  logic      we;
  spr_addr_t addr;
  soc_data_t wdata;
  soc_data_t rdata;
  pix_t      pix;
  logic      irq;

  spr_bridge u_bridge (
      .bus       (bus),
      .clk_pix   (clk),
      .rst_pix_n (srst_n),
      .req       (req),
      .we        (we),
      .addr      (addr),
      .wdata     (wdata),
      .rdata     (rdata)
  );

  spr_soc #(
      .MODE (MODE)
  ) dut (
      .clk       (clk),
      .srst_n    (srst_n),
      .x         (x),
      .y         (y),
      .tile_pix  ('0),
      .pix       (pix),
      .irq       (irq),
      .blt_acc   (acc),
      .blt_free  (free),
      .blt_rdata (g_rdata),
      .req       (req),
      .we        (we),
      .addr      (addr),
      .wdata     (wdata),
      .rdata     (rdata)
  );

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;

  task automatic check(string what, int got, int want);
    if (got != want) begin
      errors++;
      if (errors <= 20) begin
        $display("ERROR %0t: %s: %0d (0x%0h), want %0d (0x%0h)", $time, what, got, got, want,
                 want);
      end
    end
  endtask

  //--------------------------------------
  // The CPU: one access at a time, held until rdy, as soc_if
  //--------------------------------------
  int bus_reads = 0;
  int bus_writes = 0;

  initial begin
    bus.vld  = 1'b0;
    bus.addr = '0;
    bus.we   = '0;
    bus.wdat = '0;
  end

  task automatic cpu_access(bit wr, int word, int d, output int q);
    @(negedge clk_cpu);
    bus.vld  = 1'b1;
    bus.addr = soc_addr_t'((32'h6000_0000 >> 2) + word);
    bus.we   = wr ? 4'hF : 4'h0;
    bus.wdat = soc_data_t'(d);
    do begin
      @(negedge clk_cpu);
    end while (bus.rdy == 1'b0);
    q       = int'(bus.rdat);
    bus.vld = 1'b0;
  endtask

  task automatic cpu_write(int word, int d);
    int q;
    cpu_access(1'b1, word, d, q);
    bus_writes++;
  endtask

  task automatic cpu_read(int word, output int q);
    cpu_access(1'b0, word, 0, q);
    bus_reads++;
  endtask

  task automatic csr_write(int r, int d);
    cpu_write(int'(CSR_BASE) + r, d);
  endtask

  task automatic csr_read(int r, output int q);
    cpu_read(int'(CSR_BASE) + r, q);
  endtask

  task automatic wait_at(int px_x, int px_y);
    do begin
      @(posedge clk);
    end while ((int'(x) != px_x) || (int'(y) != px_y));
  endtask

  //--------------------------------------
  // The Copper's list, as the bench wrote it
  //--------------------------------------
  int lst_n = 0;  // entries up to the end
  int lst_line[COP_N];
  int lst_dest[COP_N];
  int lst_val[COP_N];

  function automatic int entry_word(int line, int dest, int val);
    return (line << 21) | (dest << 12) | val;
  endfunction

  task automatic list_add(int line, int dest, int val);
    cpu_write(int'(LIST_BASE) + lst_n, entry_word(line, dest, val));
    lst_line[lst_n] = line;
    lst_dest[lst_n] = dest;
    lst_val[lst_n]  = val;
    lst_n++;
  endtask

  task automatic list_end();
    cpu_write(int'(LIST_BASE) + lst_n, entry_word(1023, 0, 0));
  endtask

  //--------------------------------------
  // The Copper's writes at the engine's port, frame by frame. A frame
  // starts in the blanking before line 0, as the Copper's
  //--------------------------------------
  int cw_n = 0;  // this frame's writes so far
  int cw_dest[COP_N];
  int cw_val[COP_N];
  int cw_x[COP_N];
  int cw_y[COP_N];
  int cw_beam[COP_N];
  int done_n = -1;  // the last whole frame's writes
  int done_dest[COP_N];
  int done_val[COP_N];
  int done_x[COP_N];
  int done_y[COP_N];
  int done_beam[COP_N];
  int frames = 0;

  function automatic int beam_of(int px_x, int px_y);
    if (px_x < HA) begin
      return px_y;
    end
    return (px_y == VT - 1) ? 0 : px_y + 1;
  endfunction

  always @(posedge clk) begin
    if ((srst_n == 1'b1) && (dut.cop_take == 1'b1)) begin
      if (cw_n < COP_N) begin
        cw_dest[cw_n] = int'(dut.eng_addr);
        cw_val[cw_n]  = int'(dut.eng_wdata);
        cw_x[cw_n]    = int'(x);
        cw_y[cw_n]    = int'(y);
        cw_beam[cw_n] = beam_of(int'(x), int'(y));
      end
      cw_n++;
    end
    if ((srst_n == 1'b1) && (int'(x) == HA) && (int'(y) == VT - 1)) begin
      done_n    = cw_n;
      done_dest = cw_dest;
      done_val  = cw_val;
      done_x    = cw_x;
      done_y    = cw_y;
      done_beam = cw_beam;
      cw_n      = 0;
      frames++;
    end
  end

  task automatic next_frame();
    int f;
    f = frames;
    wait (frames > f);
  endtask

  // the last whole frame against the list
  task automatic check_frame(string name, bit prompt);
    int late = 0;
    check({name, ": Copper writes a frame"}, done_n, lst_n);
    for (int k = 0; (k < lst_n) && (k < done_n); k++) begin
      int hb_y;  // the line of the blanking before entry k's
      check($sformatf("%s: entry %0d, its word", name, k), done_dest[k], lst_dest[k]);
      check($sformatf("%s: entry %0d, its value", name, k), done_val[k], lst_val[k]);
      if (done_beam[k] < lst_line[k]) begin
        check($sformatf("%s: entry %0d before its line %0d, at", name, k, lst_line[k]),
              done_beam[k], lst_line[k]);
      end
      hb_y = (lst_line[k] == 0) ? VT - 1 : lst_line[k] - 1;
      if (prompt && ((k == 0) || (lst_line[k] != lst_line[k-1]))) begin
        // the first of its line: in the blanking before it, at once
        check($sformatf("%s: entry %0d (line %0d), its line", name, k, lst_line[k]), done_y[k],
              hb_y);
        late += int'((done_x[k] < HA) || (done_x[k] > HA + 6));
      end
    end
    check({name, ": first writes of a line later than 6 clocks"}, late, 0);
  endtask

  //--------------------------------------
  // The Copper's tests
  //--------------------------------------
  int pix_299_old;  // sampled pixels of the screen test
  int pix_300_old;
  int pix_300_new;
  int pix_301_old;
  int pix_301_new;

  localparam int X0 = 200;  // sprite 0, before and after line 300
  localparam int X1 = 600;
  localparam int RED = 12'hF00;
  localparam int GREEN = 12'h0F0;

  always @(posedge clk) begin
    if (int'(x) == X0 + 5) begin
      if (int'(y) == 299) pix_299_old = int'(pix);
      if (int'(y) == 300) pix_300_old = int'(pix);
      if (int'(y) == 301) pix_301_old = int'(pix);
    end
    if (int'(x) == X1 + 5) begin
      if (int'(y) == 300) pix_300_new = int'(pix);
      if (int'(y) == 301) pix_301_new = int'(pix);
    end
  end

  task automatic copper_test();
    int q;
    int f0;
    int bad = 0;

    // timing: groups of writes on 9 lines; line 400 has 200, more than
    // a blanking holds
    lst_n = 0;
    list_add(0, int'(reg_addr(0, REG_X)), 100);
    list_add(0, int'(reg_addr(0, REG_Y)), 50);
    list_add(0, int'(reg_addr(0, REG_ATTR)), 0);
    list_add(1, int'(pal_addr(0, 1)), 12'h123);
    list_add(10, int'(reg_addr(1, REG_X)), 11);
    list_add(10, int'(reg_addr(1, REG_Y)), 12);
    list_add(300, int'(pal_addr(1, 2)), 12'h456);
    list_add(300, int'(reg_addr(2, REG_X)), 700);
    for (int k = 0; k < 200; k++) begin
      list_add(400, int'(pal_addr(2'(k / 14), 4'(1 + k % 14))), k);
    end
    list_add(719, int'(reg_addr(3, REG_X)), 719);
    list_add(720, int'(reg_addr(3, REG_Y)), 720);
    list_add(749, int'(reg_addr(4, REG_X)), 749);
    list_end();
    csr_write(R_COP_CTRL, 1);
    next_frame();  // it starts at the next frame
    next_frame();
    check_frame("timing", 1'b1);

    // where it is: waiting on line 719's entry, then on the end
    wait_at(0, 500);
    csr_read(R_COP_STAT, q);
    check("cop_stat.pc at line 500", q, 208);
    wait_at(0, 749);
    csr_read(R_COP_STAT, q);
    check("cop_stat.pc at line 749", q, lst_n);

    // beside the CPU: a frame of CPU writes and reads to the engine
    next_frame();
    f0 = frames;
    for (int i = 0; frames == f0; i++) begin
      cpu_write(int'(reg_addr(31, REG_X)), i % 4096);
      cpu_read(int'(reg_addr(31, REG_X)), q);
      bad += int'(q != i % 4096);
      cpu_write(int'(pal_addr(3, 15)), (i * 7) % 4096);
      cpu_read(int'(pal_addr(3, 15)), q);
      bad += int'(q != (i * 7) % 4096);
    end
    check("busy: CPU reads wrong beside the Copper", bad, 0);
    check_frame("busy", 1'b0);

    // off: no writes the frame after
    csr_write(R_COP_CTRL, 0);
    next_frame();
    next_frame();
    check("off: Copper writes a frame", done_n, 0);

    // on the screen: sprite 0, 16 pixels wide, solid; at line 300 its
    // colour goes green and it moves to X1
    for (int py = 0; py < SPR_H; py++) begin
      for (int px = 0; px < 16; px++) begin
        cpu_write(int'(img_addr(0, 6'(py), 6'(px))), 2);
      end
    end
    lst_n = 0;
    list_add(0, int'(reg_addr(0, REG_X)), X0);
    list_add(0, int'(reg_addr(0, REG_Y)), 270);
    list_add(0, int'(reg_addr(0, REG_ATTR)), 0);
    list_add(0, int'(reg_addr(0, REG_CTRL)), 1);
    list_add(0, int'(pal_addr(0, 2)), RED);
    list_add(300, int'(pal_addr(0, 2)), GREEN);
    list_add(300, int'(reg_addr(0, REG_X)), X1);
    list_end();
    csr_write(R_COP_CTRL, 1);
    next_frame();
    next_frame();
    next_frame();
    check_frame("screen", 1'b1);
    check("screen: line 299 at X0, red", pix_299_old, int'(to_pix(RED)));
    check("screen: line 300 at X0, green", pix_300_old, int'(to_pix(GREEN)));
    check("screen: line 300 at X1, nothing yet", pix_300_new, 0);
    check("screen: line 301 at X0, gone", pix_301_old, 0);
    check("screen: line 301 at X1, green", pix_301_new, int'(to_pix(GREEN)));
    csr_write(R_COP_CTRL, 0);
    cpu_write(int'(reg_addr(0, REG_CTRL)), 0);
  endtask

  //--------------------------------------
  // The blitter's tests
  //--------------------------------------
  int blt_clocks = 0;  // all the blits' clocks, start to done
  int blt_rows = 0;

  // the model, row by row, as the blitter: each row reads what the rows
  // before it wrote
  task automatic blit_model(blt_job_t j);
    for (int r = 0; r < 16; r++) begin
      int sr;
      glyph_row_t a, ap, b, shape;
      sr = r - int'($signed(j.vofs));
      a  = '0;
      ap = '0;
      if ((sr >= 0) && (sr < 16)) begin
        if (j.a_on) a = gref[{j.a, 4'(sr)}];
        if (j.ap_on) ap = gref[{j.ap, 4'(sr)}];
      end
      b = gref[{j.b, 4'(r)}];
      shape = glyph_row_t'({ap, a} >> j.shift);
      gref[{j.d, 4'(r)}] = minterm(j.lf, shape, b);
    end
  endtask

  task automatic blit(blt_job_t j, bit twice);
    int      q;
    realtime t0;
    csr_write(R_BLT_GLYPHS, {j.d, j.b, j.ap, j.a});
    csr_write(R_BLT_CTRL, (1 << 31) | (int'(j.lf) << 16) | (int'(j.ap_on) << 13) |
              (int'(j.a_on) << 12) | ((int'(j.vofs) & 31) << 4) | int'(j.shift));
    t0 = $realtime;
    if (twice) begin  // a second start while busy: ignored
      csr_write(R_BLT_GLYPHS, ~{j.d, j.b, j.ap, j.a});
      csr_write(R_BLT_CTRL, (1 << 31) | (int'(~j.lf) << 16) | int'(~j.shift));
      csr_write(R_BLT_GLYPHS, {j.d, j.b, j.ap, j.a});
    end
    csr_read(R_BLT_STAT, q);
    check("blt_stat.busy after start", q, 1);
    do begin
      csr_read(R_BLT_STAT, q);
    end while (q != 0);
    blt_clocks += int'(($realtime - t0) / 13.468ns);
    blit_model(j);
  endtask

  task automatic blitter_test();
    int diff;
    for (int i = 0; i < 4096; i++) begin
      gmem[i] = 8'($urandom);
    end
    gref = gmem;
    for (int i = 0; i < N_BLITS; i++) begin
      blt_job_t j;
      j.a     = 8'($urandom);
      j.ap    = 8'($urandom);
      j.b     = 8'($urandom);
      j.d     = (i % 5 == 1) ? j.b : ((i % 5 == 2) ? j.a : 8'($urandom));  // in place, over A
      j.shift = 3'($urandom);
      j.vofs  = vofs_t'(5'($urandom));
      j.a_on  = (i % 7) != 3;
      j.ap_on = (i % 7) != 4;
      j.lf    = (i < 8) ? lf_t'(i * 2) : lf_t'($urandom);
      free_rand = (i >= N_BLITS / 2);
      blit(j, i == 10);
      diff = 0;
      for (int k = 0; k < 4096; k++) begin
        diff += int'(gmem[k] != gref[k]);
      end
      check($sformatf("blit %0d: glyph RAM bytes not as the model", i), diff, 0);
      gref = gmem;  // one error is reported once
      blt_rows += 16;
    end
  endtask

  //--------------------------------------
  // The run
  //--------------------------------------
  initial begin : _main
    wait ((srst_n == 1'b1) && (arst_n == 1'b1));
    repeat (10) @(posedge clk);
    copper_test();
    blitter_test();
    $display("tb_copper_blit: Copper: %0d frames, every write at its line, in order", frames);
    $display("tb_copper_blit: blitter: %0d blits, %0d rows, %0d pixel clocks a blit on average",
             N_BLITS, blt_rows, blt_clocks / N_BLITS);
    $display("tb_copper_blit: %0d bus writes, %0d bus reads; %0d errors", bus_writes, bus_reads,
             errors);
    $display("%s: tb_copper_blit", (errors == 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin
    #(200ms);
    $display("ERROR: timeout");
    $display("FAIL: tb_copper_blit");
    $finish;
  end

endmodule : tb_copper_blit

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
