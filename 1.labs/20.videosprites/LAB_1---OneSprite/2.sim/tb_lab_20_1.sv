// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 20, part 1 bench: one sprite over the tiles. The frame buffer and
// line_fsm (lab 3), sprite_engine and bounce_fsm, on the screen time base
// of hdmi_backend (its x, y counters, here in the bench), 1280x720 RB2.
// It checks the picture, pixel by pixel:
//
//   - a model: the bench watches every write on both buses and keeps its
//     own copy of the tiles (map, character set) and of the sprite
//     (registers, palette, image)
//   - every pixel of FRAMES frames, from the first frame after both are
//     whole, against the model's pixel. The model finds it the slow way:
//     the sprite covers X <= x < X + 64, Y <= y < Y + 64, X and Y signed;
//     its pixel shows unless its index is 0; else the tile's pixel
//   - the bounce, frame by frame: one pixel each way; inside the screen;
//     a turn only at an edge; both axes turn at least once
//   - hide: the bench holds it for frame HIDE_AT: no sprite there; pause
//     for frame PAUSE_AT: the sprite stays
//   - the writers write only while vblank is 1
//   - BUS_TEST: then the bench takes the sprite's bus: it reads back the
//     registers, the palette and the image; then it puts the sprite half
//     off the top left corner, then half off the bottom right, and checks
//     a frame of each (the clipping)
//
// X0, Y0, LEFT0, UP0: bounce_fsm's start, near a corner, so it bounces in
// a few frames. DUMP_FRAME >= 0: that checked frame as frame.ppm.
// WAVES=1: tb_lab_20_1.fst: the first blanking (the writers paint), the
// first 2 lines of the sprite in the first checked frame.
//==========================================================================

module tb_lab_20_1
  import hdmi_pkg::*;
  import ffb_pkg::*;
  import spr_pkg::*;
#(
    parameter int FRAMES     = 4,      // frames to check, bouncing
    parameter int X0         = 1,      // bounce_fsm's start
    parameter int Y0         = 655,
    parameter bit LEFT0      = 1'b1,
    parameter bit UP0        = 1'b0,
    parameter int HIDE_AT    = 2,      // checked frame with hide held; -1: none
    parameter int PAUSE_AT   = 3,      // checked frame with pause held; -1: none
    parameter bit BUS_TEST   = 1'b1,
    parameter int DUMP_FRAME = 1,      // -1: none
    parameter bit WAVES      = 1'b0
);

  localparam video_mode_e MODE = MODE_1280X720_RB2;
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
  localparam int MAP_N = 1 << (ROW_W + COL_W);
  localparam int CS_N = 1 << (ID_W + PY_W + PX_W);
  localparam int CS_USED = N_CHARS * TILE_H * TILE_W;
  localparam int IMG_N = SPR_W * SPR_H;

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
  // The tiles and the sprite, each with its writer. The bench can take
  // the sprite's bus (tb_own)
  //--------------------------------------
  pix_t          tile_pix;
  pix_t          pix;
  logic          vblank;
  logic          ffb_req;
  logic          ffb_we;
  logic [AW-1:0] ffb_addr;
  logic [DW-1:0] ffb_wdata;

  logic          req;
  logic          we;
  spr_addr_t     addr;
  spr_data_t     wdata;
  spr_data_t     rdata;
  logic          fsm_req;
  logic          fsm_we;
  spr_addr_t     fsm_addr;
  spr_data_t     fsm_wdata;
  logic          left;
  logic          up;
  logic          hide = 1'b0;
  logic          pause = 1'b0;
  logic          tb_own = 1'b0;
  logic          tb_req = 1'b0;
  logic          tb_we = 1'b0;
  spr_addr_t     tb_addr = '0;
  spr_data_t     tb_wdata = '0;

  fake_frame_buffer #(
      .MODE (MODE)
  ) u_ffb (
      .clk    (clk),
      .srst_n (srst_n),
      .x      (x),
      .y      (y),
      .pix    (tile_pix),
      .vblank (vblank),
      .req    (ffb_req),
      .we     (ffb_we),
      .addr   (ffb_addr),
      .wdata  (ffb_wdata),
      .rdata  ()
  );

  line_fsm #(
      .STEP_FRAMES (1)
  ) u_line (
      .clk      (clk),
      .srst_n   (srst_n),
      .vblank   (vblank),
      .pause    (1'b0),
      .restart  (1'b0),
      .req      (ffb_req),
      .we       (ffb_we),
      .addr     (ffb_addr),
      .wdata    (ffb_wdata),
      .line_row ()
  );

  sprite_engine #(
      .MODE (MODE)
  ) dut (
      .clk      (clk),
      .srst_n   (srst_n),
      .x        (x),
      .y        (y),
      .tile_pix (tile_pix),
      .pix      (pix),
      .req      (req),
      .we       (we),
      .addr     (addr),
      .wdata    (wdata),
      .rdata    (rdata)
  );

  bounce_fsm #(
      .MODE  (MODE),
      .X0    (X0),
      .Y0    (Y0),
      .LEFT0 (LEFT0),
      .UP0   (UP0)
  ) u_bounce (
      .clk    (clk),
      .srst_n (srst_n),
      .vblank (vblank & ~tb_own),  // the bench's turn: the FSM waits
      .pause  (pause),
      .hide   (hide),
      .req    (fsm_req),
      .we     (fsm_we),
      .addr   (fsm_addr),
      .wdata  (fsm_wdata),
      .left   (left),
      .up     (up)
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
  // The model of the tiles, from the frame buffer's bus (as tb_ffb)
  //--------------------------------------
  logic [ID_W-1:0] map_sh  [MAP_N];
  logic [  DW-1:0] cs_sh   [ CS_N];
  bit              map_set [MAP_N];
  bit              cs_set  [ CS_N];
  int              map_sets = 0;
  int              cs_sets = 0;

  function automatic bit cs_stored(int a);
    return ((a >> PX_W) % (1 << PY_W)) < TILE_H;
  endfunction

  task automatic tiles_write(logic [AW-1:0] a, logic [DW-1:0] d);
    int i;
    if (a[AW-1] == 1'b0) begin
      i         = int'(a) % MAP_N;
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

  // a colour of 4 bits to 8: c * 255 / 15
  function automatic int up8(int c);
    return c * 17;
  endfunction

  function automatic pix_t rgb_pix(int c);
    pix_t p;
    p.r = color_t'(up8((c >> 8) % 16));
    p.g = color_t'(up8((c >> 4) % 16));
    p.b = color_t'(up8(c % 16));
    return p;
  endfunction

  function automatic pix_t tile_model(int px_x, int px_y);
    int id;
    if ((px_x >= COLS * TILE_W) || (px_y >= ROWS * TILE_H)) begin
      return '0;
    end
    id = int'(map_sh[(px_y/TILE_H)*(1<<COL_W)+px_x/TILE_W]);
    return rgb_pix(int'(cs_sh[(id*(1<<PY_W)+px_y%TILE_H)*(1<<PX_W)+px_x%TILE_W]));
  endfunction

  //--------------------------------------
  // The model of the sprite, from its bus
  //--------------------------------------
  int spr_x = 0;  // signed
  int spr_y = 0;
  bit spr_on = 1'b0;
  int pal_sh[SPR_N_COLORS];
  int img_sh[IMG_N];
  bit pal_set[SPR_N_COLORS];
  bit img_set[IMG_N];
  int pal_sets = 0;
  int img_sets = 0;

  function automatic int signed12(int v);
    return (v >= 2048) ? v - 4096 : v;
  endfunction

  task automatic sprite_write(spr_addr_t a, spr_data_t d);
    int i;
    if (a >= IMG_BASE) begin
      i         = int'(a - IMG_BASE);
      img_sh[i] = int'(d) % 16;
      if (!img_set[i]) begin
        img_set[i] = 1'b1;
        img_sets++;
      end
    end
    else if ((a >= PAL_BASE) && (a < PAL_BASE + SPR_N_COLORS)) begin
      i         = int'(a - PAL_BASE);
      pal_sh[i] = int'(d);
      if (!pal_set[i]) begin
        pal_set[i] = 1'b1;
        pal_sets++;
      end
    end
    else if (a == spr_addr_t'(0)) begin
      spr_x = signed12(int'(d));
    end
    else if (a == spr_addr_t'(1)) begin
      spr_y = signed12(int'(d));
    end
    else if (a == spr_addr_t'(2)) begin
      spr_on = d[0];
    end
  endtask

  // the sprite's colour index at a screen pixel: -1 off the sprite
  function automatic int sprite_index(int px_x, int px_y);
    if (!spr_on || (px_x < spr_x) || (px_x >= spr_x + SPR_W) || (px_y < spr_y) ||
        (px_y >= spr_y + SPR_H)) begin
      return -1;
    end
    return img_sh[(px_y-spr_y)*SPR_W+(px_x-spr_x)];
  endfunction

  //--------------------------------------
  // Every clock: the pixel, then the writes
  //--------------------------------------
  bit checking = 1'b0;
  int frames_done = 0;  // checked frames, all phases
  int bounce_frames = 0;  // of them, while bouncing
  int pixels = 0;
  int spr_pixels = 0;  // pixels the sprite showed
  int see_through = 0;  // pixels on the sprite, its index 0: the tile showed
  int frame_spr = 0;  // the sprite's pixels in this frame
  int bad_writes = 0;
  int fd = 0;
  int prev_x = 0;
  int prev_y = 0;
  int prev_dx = 0;
  int prev_dy = 0;
  int turns_x = 0;
  int turns_y = 0;
  int hidden_frames = 0;
  int paused_frames = 0;
  int bus_reads = 0;
  bit bouncing = 1'b1;  // phase 1; 0: the bench moves the sprite

  // one axis of a bounce: a pixel a frame, inside 0..max, a turn only at
  // an edge
  task automatic check_axis(string ax, int p, int prev, int max, ref int prev_d, ref int turns);
    int d;
    d = p - prev;
    check({ax, ": one pixel a frame"}, (d == 1 || d == -1) ? 1 : 0, 1);
    check({ax, ": inside the screen"}, (p >= 0 && p <= max) ? 1 : 0, 1);
    if ((prev_d != 0) && (d != prev_d)) begin
      check({ax, ": a turn only at an edge"}, (prev == 0 || prev == max) ? 1 : 0, 1);
      turns++;
    end
    prev_d = d;
  endtask

  task automatic frame_end();
    int k;
    k = frames_done;
    if (bouncing) begin
      if (k == HIDE_AT) begin
        check("hide: no sprite pixel", frame_spr, 0);
        hidden_frames++;
      end
      else begin
        check("the sprite shows", (frame_spr > 0) ? 1 : 0, 1);
      end
      if (k > 0) begin
        if (k == PAUSE_AT) begin
          check("pause: X stays", spr_x, prev_x);
          check("pause: Y stays", spr_y, prev_y);
          paused_frames++;
        end
        else begin
          check_axis("X", spr_x, prev_x, HA - SPR_W, prev_dx, turns_x);
          check_axis("Y", spr_y, prev_y, VA - SPR_H, prev_dy, turns_y);
        end
      end
      prev_x = spr_x;
      prev_y = spr_y;
      bounce_frames++;
      // the buttons for the next frame: the FSM reads them in the blanking
      hide  = (k + 1 == HIDE_AT);
      pause = (k + 1 == PAUSE_AT);
    end
    frames_done++;
    if ((fd != 0) && (frames_done - 1 == DUMP_FRAME)) begin
      $fclose(fd);
      fd = 0;
      $display("frame %0d written to frame.ppm", DUMP_FRAME);
    end
  endtask

  bit start_frames = 1'b1;  // phase 1 checks frames as soon as the model is whole

  always @(posedge clk) begin
    pix_t want;
    int   si;
    if (srst_n == 1'b1) begin
      if ((x == '0) && (y == '0) && start_frames && (map_sets == MAP_N) &&
          (cs_sets == CS_USED) && (img_sets == IMG_N) && (pal_sets == SPR_N_COLORS)) begin
        checking  = 1'b1;
        frame_spr = 0;
        if ((frames_done == DUMP_FRAME) && (DUMP_FRAME >= 0)) begin
          fd = $fopen("frame.ppm", "wb");
          $fwrite(fd, "P6\n%0d %0d\n255\n", HA, VA);
        end
      end
      if (checking) begin
        if ((x < pos_t'(HA)) && (y < pos_t'(VA))) begin
          si = sprite_index(int'(x), int'(y));
          if (si > 0) begin
            want = rgb_pix(pal_sh[si]);
            spr_pixels++;
            frame_spr++;
          end
          else begin
            want = tile_model(int'(x), int'(y));
            if (si == 0) begin
              see_through++;
            end
          end
          pixels++;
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
      if ((ffb_req == 1'b1) && (ffb_we == 1'b1)) begin
        tiles_write(ffb_addr, ffb_wdata);
      end
      if ((req == 1'b1) && (we == 1'b1)) begin
        if (vblank == 1'b0) begin
          bad_writes++;
          check("sprite writes only while vblank is 1", 0, 1);
        end
        sprite_write(addr, wdata);
      end
    end
  end

  //--------------------------------------
  // The bus test and the clipping, after the bounce
  //--------------------------------------
  task automatic bus_read(spr_addr_t a, output spr_data_t d);
    @(negedge clk);
    tb_req = 1'b1;
    tb_we  = 1'b0;
    tb_addr = a;
    @(negedge clk);
    tb_req = 1'b0;
    d      = rdata;
    bus_reads++;
  endtask

  task automatic bus_write(spr_addr_t a, spr_data_t d);
    @(negedge clk);
    tb_req   = 1'b1;
    tb_we    = 1'b1;
    tb_addr  = a;
    tb_wdata = d;
    @(negedge clk);
    tb_req = 1'b0;
  endtask

  // place the sprite in the blanking, then check one frame
  task automatic place(int px_x, int px_y);
    int n;
    wait (vblank == 1'b1);
    bus_write(reg_addr(REG_X), spr_data_t'(px_x));
    bus_write(reg_addr(REG_Y), spr_data_t'(px_y));
    bus_write(reg_addr(REG_CTRL), spr_data_t'(1));
    n = frames_done;
    start_frames = 1'b1;
    wait (frames_done == n + 1);
    start_frames = 1'b0;
  endtask

  task automatic bus_test();
    spr_data_t d;
    @(negedge clk);
    tb_own = 1'b1;
    wait (vblank == 1'b0);  // reads are fine at any time
    bus_read(reg_addr(REG_X), d);
    check("bus: X reads back", signed12(int'(d)), spr_x);
    bus_read(reg_addr(REG_Y), d);
    check("bus: Y reads back", signed12(int'(d)), spr_y);
    bus_read(reg_addr(REG_CTRL), d);
    check("bus: CTRL reads back", int'(d), int'(spr_on));
    bus_read(spr_addr_t'(3), d);
    check("bus: no register at 3", int'(d), 0);
    for (int i = 0; i < SPR_N_COLORS; i++) begin
      bus_read(pal_addr(cidx_t'(i)), d);
      check($sformatf("bus: palette %0d", i), int'(d), pal_sh[i]);
    end
    for (int i = 0; i < IMG_N; i++) begin
      bus_read(IMG_BASE | spr_addr_t'(i), d);
      check($sformatf("bus: image 0x%0h", i), int'(d), img_sh[i]);
    end
    // half off the top left corner, then half off the bottom right
    place(-10, -7);
    place(HA - 20, VA - 30);
    tb_own = 1'b0;
  endtask

  initial begin
    wait (frames_done == FRAMES);
    bouncing     = 1'b0;
    start_frames = 1'b0;
    if (BUS_TEST) begin
      bus_test();
    end
    $display("%0d frames checked (%0d bouncing), %0d pixels: %0d of the sprite, %0d seen through",
             frames_done, bounce_frames, pixels, spr_pixels, see_through);
    $display("  turns: %0d in X, %0d in Y; %0d frame(s) hidden, %0d paused", turns_x, turns_y,
             hidden_frames, paused_frames);
    $display("  %0d writes outside vblank; %0d bus reads checked", bad_writes, bus_reads);
    check("turns in X", (turns_x > 0) ? 1 : 0, 1);
    check("turns in Y", (turns_y > 0) ? 1 : 0, 1);
    check("pixels seen through the sprite", (see_through > 0) ? 1 : 0, 1);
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
      $dumpfile("tb_lab_20_1.fst");
      $dumpvars(0, tb_lab_20_1);
      $dumpoff;
      wait (vblank == 1'b1);  // 1. the first blanking: the writers paint
      $dumpon;
      wait (vblank == 1'b0);
      $dumpoff;
      wait (checking);  // 2. the first checked frame: the sprite's first 2 lines
      wait (int'(y) == spr_y);
      $dumpon;
      wait (int'(y) == spr_y + 2);
      $dumpoff;
    end
  end

  initial begin
    #((FRAMES + 8) * HT * VT * 10ns + 1ms);
    $display("FAIL: time limit, %0d frames checked", frames_done);
    $finish;
  end

endmodule : tb_lab_20_1

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
