// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Frame buffer bench: fake_frame_buffer and its writer line_fsm, on the
// screen time base of hdmi_backend (the same x, y counters, here in the
// bench), in video mode MODE_SEL. It checks the picture, pixel by pixel:
//
//   - a model of the RAMs: the bench watches every bus write and keeps
//     its own copy of the map and the character set
//   - every pixel of FRAMES frames, from the first frame after the FSM has
//     written every map entry and every character pixel: pix for x, y in
//     the same clock, as hdmi_backend takes it, against the model's pixel
//     for x, y. The model finds it the slow, obvious way: tile = x / 32,
//     y / 24; pixel in the tile = x % 32, y % 24. The RTL counts instead.
//     Character 0 has a grid line on its first column and line, every
//     other character a border: a picture shifted by one pixel fails
//   - black off the tiles
//   - the FSM writes only while vblank is 1
//   - the line: one row of non-zero tiles; one row down every STEP_FRAMES
//     frames, back to the top after the last row
//   - BUS_TEST: then the bench takes the bus and reads every map entry and
//     every character pixel back (read data one clock later); a write to a
//     line below TILE_H does nothing, a write to a real pixel reads back
//
// DUMP_FRAME >= 0: that checked frame as frame.ppm (open it with an image
// viewer; convert it with ImageMagick: convert frame.ppm frame.png).
// WAVES=1: tb_ffb.fst of three windows: the first blanking (the FSM paints,
// clears, draws), the first 3 lines of the first checked frame (the pixel
// pipeline), the first 2 lines of its blanking (the line one row down).
//==========================================================================

module tb_ffb
  import hdmi_pkg::*;
  import ffb_pkg::*;
#(
    parameter int MODE_SEL    = 1,     // hdmi_pkg::video_mode_e
    parameter int FRAMES      = 34,    // frames to check
    parameter int STEP_FRAMES = 1,     // line_fsm: frames per step
    parameter bit BUS_TEST    = 1'b1,
    parameter int DUMP_FRAME  = 2,     // -1: none
    parameter bit WAVES       = 1'b0
);

  localparam video_mode_e MODE = video_mode_e'(MODE_SEL);
  localparam vmode_t T = vmode(MODE);
  localparam int HA = int'(T.h.active);
  localparam int HT = int'(T.h.total);
  localparam int VA = int'(T.v.active);
  localparam int VT = int'(T.v.total);

  localparam int COLS = FFB_COLS;
  localparam int ROWS = FFB_ROWS;
  localparam int TILE_W = FFB_TILE_W;
  localparam int TILE_H = FFB_TILE_H;
  localparam int N_CHARS = FFB_N_CHARS;
  localparam int COLOR_W = FFB_COLOR_W;
  localparam int AW = ffb_aw(COLS, ROWS, N_CHARS, TILE_W, TILE_H);
  localparam int DW = 3 * COLOR_W;
  localparam int COL_W = ffb_bits(COLS);
  localparam int ROW_W = ffb_bits(ROWS);
  localparam int PX_W = ffb_bits(TILE_W);
  localparam int PY_W = ffb_bits(TILE_H);
  localparam int ID_W = ffb_bits(N_CHARS);
  localparam int MAP_N = 1 << (ROW_W + COL_W);  // map entries on the bus
  localparam int CS_N = 1 << (ID_W + PY_W + PX_W);  // charset words on the bus
  localparam int CS_USED = N_CHARS * TILE_H * TILE_W;  // of them, stored

  //--------------------------------------
  // Clock, reset, the screen time base (hdmi_backend's counters)
  //--------------------------------------
  logic clk = 1'b0;
  logic srst_n = 1'b0;
  pos_t x;
  pos_t y;

  initial begin
    forever begin
      #5ns clk = ~clk;
    end
  end

  initial begin
    repeat (4) @(posedge clk);
    srst_n <= 1'b1;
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

  //--------------------------------------
  // The frame buffer and its writer. The bench can take the bus (tb_own)
  //--------------------------------------
  pix_t             pix;
  logic             vblank;
  logic             req;
  logic             we;
  logic [   AW-1:0] addr;
  logic [   DW-1:0] wdata;
  logic [   DW-1:0] rdata;
  logic             fsm_req;
  logic             fsm_we;
  logic [   AW-1:0] fsm_addr;
  logic [   DW-1:0] fsm_wdata;
  logic [ROW_W-1:0] line_row;
  logic             tb_own = 1'b0;
  logic             tb_req = 1'b0;
  logic             tb_we = 1'b0;
  logic [   AW-1:0] tb_addr = '0;
  logic [   DW-1:0] tb_wdata = '0;

  fake_frame_buffer #(
      .MODE (MODE)
  ) dut (
      .clk    (clk),
      .srst_n (srst_n),
      .x      (x),
      .y      (y),
      .pix    (pix),
      .vblank (vblank),
      .req    (req),
      .we     (we),
      .addr   (addr),
      .wdata  (wdata),
      .rdata  (rdata)
  );

  line_fsm #(
      .STEP_FRAMES (STEP_FRAMES)
  ) u_fsm (
      .clk      (clk),
      .srst_n   (srst_n),
      .vblank   (vblank & ~tb_own),  // the bench's turn: the FSM waits
      .pause    (1'b0),
      .restart  (1'b0),
      .req      (fsm_req),
      .we       (fsm_we),
      .addr     (fsm_addr),
      .wdata    (fsm_wdata),
      .line_row (line_row)
  );

  assign req   = tb_own ? tb_req : fsm_req;
  assign we    = tb_own ? tb_we : fsm_we;
  assign addr  = tb_own ? tb_addr : fsm_addr;
  assign wdata = tb_own ? tb_wdata : fsm_wdata;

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
  // The model: the bench's copy of the RAMs, from the bus writes
  //--------------------------------------
  logic [ID_W-1:0] map_sh   [  MAP_N];
  logic [  DW-1:0] cs_sh    [   CS_N];
  bit              map_set  [  MAP_N];
  bit              cs_set   [   CS_N];
  int              map_sets = 0;  // map entries written at least once
  int              cs_sets = 0;  // charset pixels written at least once

  function automatic bit cs_stored(int a);  // a charset bus address: py < TILE_H
    return ((a >> PX_W) % (1 << PY_W)) < TILE_H;
  endfunction

  task automatic model_write(logic [AW-1:0] a, logic [DW-1:0] d);
    int i;
    if (a[AW-1] == 1'b0) begin
      i = int'(a) % MAP_N;
      map_sh[i] = d[ID_W-1:0];
      if (!map_set[i]) begin
        map_set[i] = 1'b1;
        map_sets++;
      end
    end
    else begin
      i = int'(a) % CS_N;
      if (cs_stored(i)) begin
        cs_sh[i] = d;
        if (!cs_set[i]) begin
          cs_set[i] = 1'b1;
          cs_sets++;
        end
      end
    end
  endtask

  // 4 bits to 8: c * 255 / 15; in general the bits again and again
  function automatic int up8(int c);
    int v;
    v = 0;
    for (int i = 0; i < 8; i++) begin
      v = v * 2 + ((c >> (COLOR_W - 1 - (i % COLOR_W))) & 1);
    end
    return v;
  endfunction

  function automatic pix_t model_pix(int px_x, int px_y);
    int   id;
    int   c;
    pix_t p;
    if ((px_x >= COLS * TILE_W) || (px_y >= ROWS * TILE_H)) begin
      return '0;
    end
    id  = int'(map_sh[(px_y / TILE_H) * (1 << COL_W) + px_x / TILE_W]);
    c   = int'(cs_sh[(id * (1 << PY_W) + px_y % TILE_H) * (1 << PX_W) + px_x % TILE_W]);
    p.r = color_t'(up8((c >> (2 * COLOR_W)) % (1 << COLOR_W)));
    p.g = color_t'(up8((c >> COLOR_W) % (1 << COLOR_W)));
    p.b = color_t'(up8(c % (1 << COLOR_W)));
    return p;
  endfunction

  //--------------------------------------
  // Every clock: the pixel, then the writes. pix belongs to this x, y; a
  // write lands at this edge, so it is the model's after the pixel check
  //--------------------------------------
  bit checking = 1'b0;  // in a checked frame
  int frames_done = 0;  // frames checked
  int pixels = 0;  // pixels checked
  int tile_starts = 0;  // of them, the first pixel of a tile
  int bad_writes = 0;
  int fd = 0;  // frame.ppm
  int line_prev = -1;  // the line's row in the last frame
  int line_same = 0;  // frames with the line in that row
  int moves = 0;
  int wraps = 0;
  int bus_reads = 0;

  task automatic frame_end();  // after the last visible pixel: no write yet
    int rows_on;
    int r_on;
    int on;
    rows_on = 0;
    r_on    = -1;
    for (int r = 0; r < ROWS; r++) begin
      on = 0;
      for (int c = 0; c < COLS; c++) begin
        if (map_sh[r*(1<<COL_W)+c] != '0) begin
          on++;
        end
      end
      if (on > 0) begin
        rows_on++;
        r_on = r;
        check("the line: every tile of its row", on, COLS);
      end
    end
    check("the line: rows with characters", rows_on, 1);
    if (line_prev >= 0) begin
      if (r_on == line_prev) begin
        line_same++;
      end
      else begin
        check("the line: one row down", r_on, (line_prev + 1) % ROWS);
        if (moves > 0) begin  // the first row may have shown fewer frames
          check("the line: frames per row", line_same, STEP_FRAMES);
        end
        moves++;
        if (r_on == 0) begin
          wraps++;
        end
        line_same = 1;
      end
    end
    else begin
      check("the line: starts at the top", r_on, 0);
      line_same = 1;
    end
    line_prev = r_on;
    frames_done++;
    if ((fd != 0) && (frames_done - 1 == DUMP_FRAME)) begin
      $fclose(fd);
      fd = 0;
      $display("frame %0d written to frame.ppm", DUMP_FRAME);
    end
  endtask

  always @(posedge clk) begin
    pix_t want;
    if (srst_n == 1'b1) begin
      // a checked frame starts at x, y = 0, 0, once the model is whole
      if ((x == '0) && (y == '0) && (map_sets == MAP_N) && (cs_sets == CS_USED) &&
          (frames_done < FRAMES)) begin
        checking = 1'b1;
        if ((frames_done == DUMP_FRAME) && (DUMP_FRAME >= 0)) begin
          fd = $fopen("frame.ppm", "wb");
          $fwrite(fd, "P6\n%0d %0d\n255\n", HA, VA);
        end
      end
      if (checking) begin
        if ((x < pos_t'(HA)) && (y < pos_t'(VA))) begin
          want = model_pix(int'(x), int'(y));
          pixels++;
          if (((int'(x) % TILE_W) == 0) && ((int'(y) % TILE_H) == 0)) begin
            tile_starts++;
          end
          if (pix != want) begin
            check($sformatf("pixel x %0d, y %0d (RGB)", x, y), int'(pix), int'(want));
          end
          if (fd != 0) begin
            $fwrite(fd, "%c%c%c", pix.r, pix.g, pix.b);
          end
          if ((x == pos_t'(HA - 1)) && (y == pos_t'(VA - 1))) begin
            checking = 1'b0;
            frame_end();
          end
        end
        else if (pix != '0) begin
          check("black in the blanking", int'(pix), 0);
        end
      end
      if ((req == 1'b1) && (we == 1'b1)) begin
        if ((tb_own == 1'b0) && (vblank == 1'b0)) begin
          bad_writes++;
          check("the FSM writes only while vblank is 1", 0, 1);
        end
        model_write(addr, wdata);
      end
    end
  end

  //--------------------------------------
  // The bus test, after the frames
  //--------------------------------------
  task automatic bus_read(logic [AW-1:0] a, output logic [DW-1:0] d);
    @(negedge clk);
    tb_req  = 1'b1;
    tb_we   = 1'b0;
    tb_addr = a;
    @(negedge clk);  // a posedge later: the read data
    tb_req  = 1'b0;
    d       = rdata;
    bus_reads++;
  endtask

  task automatic bus_write(logic [AW-1:0] a, logic [DW-1:0] d);
    @(negedge clk);
    tb_req   = 1'b1;
    tb_we    = 1'b1;
    tb_addr  = a;
    tb_wdata = d;
    @(negedge clk);
    tb_req = 1'b0;
  endtask

  task automatic bus_test();
    logic [DW-1:0] d;
    logic [AW-1:0] a;
    @(negedge clk);
    tb_own = 1'b1;
    for (int i = 0; i < MAP_N; i++) begin
      a = AW'(i);
      bus_read(a, d);
      check($sformatf("bus: map read 0x%0h", i), int'(d), int'(map_sh[i]));
    end
    for (int i = 0; i < CS_N; i++) begin
      a          = AW'(i);
      a[AW-1]    = 1'b1;
      bus_read(a, d);
      check($sformatf("bus: charset read 0x%0h", i), int'(d),
            cs_stored(i) ? int'(cs_sh[i]) : 0);
    end
    // a line below TILE_H is not stored; a real pixel is
    a       = AW'(TILE_H << PX_W);  // character 0, py = TILE_H, px = 0
    a[AW-1] = 1'b1;
    bus_write(a, DW'(12'hABC));
    bus_read(a, d);
    check("bus: a pixel below TILE_H reads 0", int'(d), 0);
    a       = AW'(((N_CHARS - 1) << (PY_W + PX_W)) + 3);  // the last character, px = 3
    a[AW-1] = 1'b1;
    bus_write(a, DW'(12'h5A3));
    bus_read(a, d);
    check("bus: a charset write reads back", int'(d), int'(DW'(12'h5A3)));
    a = AW'(COLS + 1);  // the map, row 0, col 41: kept, off the screen
    bus_write(a, DW'(7));
    bus_read(a, d);
    check("bus: a map write reads back", int'(d), 7);
    tb_own = 1'b0;
  endtask

  initial begin
    wait (frames_done == FRAMES);
    if (BUS_TEST) begin
      bus_test();
    end
    $display("mode %s: %0d frames checked, %0d pixels (%0d first pixels of a tile)", MODE.name(),
             frames_done, pixels, tile_starts);
    $display("  the line: %0d moves, %0d back to the top; %0d writes outside vblank;", moves,
             wraps, bad_writes);
    $display("  %0d bus reads checked", bus_reads);
    if (frames_done < 2) begin
      check("frames checked", frames_done, 2);
    end
    if (moves == 0) begin
      check("the line moved", 0, 1);
    end
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  end

  //--------------------------------------
  // Waves, a time limit
  //--------------------------------------
  initial begin
    if (WAVES) begin
      $dumpfile("tb_ffb.fst");
      $dumpvars(0, tb_ffb);
      $dumpoff;
      wait (vblank == 1'b1);  // 1. the first blanking: paint, clear, draw
      $dumpon;
      wait (vblank == 1'b0);
      $dumpoff;
      wait (checking);  // 2. the first checked frame: its first 3 lines
      $dumpon;
      wait (y == 3);
      $dumpoff;
      wait (vblank == 1'b1);  // 3. its blanking: the line one row down
      $dumpon;
      repeat (2 * HT) @(posedge clk);
      $dumpoff;
    end
  end

  initial begin
    #((FRAMES + 3) * HT * VT * 10ns + 1ms);
    $display("FAIL: time limit, %0d frames checked", frames_done);
    $finish;
  end

endmodule : tb_ffb

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: fake frame buffer: a tile frame buffer for HDMI
// -----------------------------------------------------------------------------
