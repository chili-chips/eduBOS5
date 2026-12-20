// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 20, part 2 bench: 32 sprites through a line buffer, over the
// tiles. The frame buffer and line_fsm (lab 3), sprite_engine and
// swarm_fsm, on the screen time base of hdmi_backend (its x, y counters,
// here in the bench), 1280x720 RB2. It checks the picture, pixel by
// pixel:
//
//   - a model: the bench watches every write on both buses and keeps its
//     own copy of the tiles and of the sprites (registers, palettes,
//     images, the overflow flag)
//   - every pixel of each checked frame against the model's pixel. The
//     model finds it its own way, front to back: per line, the first
//     LINE_MAX sprites by number that cross it; per pixel, the first of
//     them with a solid pixel there; else the tile. A line with more sets
//     the flag, and the engine's flag must match at each frame's end
//   - the swarm, frame by frame: each sprite moves its speed or stops at
//     an edge, inside the screen; pause (PAUSE_AT) keeps them; restart
//     (RESTART_AT) lines them up again and clears the flag
//   - the writers write only while the engine's vblank is 1
//   - BUS_TEST: then the bench takes the sprite bus. It reads back every
//     register, palette entry and image pixel, then sets up scenes, a
//     checked frame each:
//       limit 16    16 sprites on a line: no overflow
//       limit 17    17: overflow; sprite 16 vanishes where it is the
//                   17th; STATUS reads 1, write 1 clears it
//       priority    stacked sprites: the lower number in front, a ring's
//                   hole shows the sprite behind it
//       clipping    boxes half and all but one pixel off each edge and
//                   corner, and just off
//
// DUMP_FRAME >= 0: that checked frame as frame.ppm. WAVES=1:
// tb_lab_20_2.fst: the fetch of the first line of the lined-up row, in
// the first checked frame.
//==========================================================================

module tb_lab_20_2
  import hdmi_pkg::*;
  import ffb_pkg::*;
  import spr_pkg::*;
#(
    parameter int FRAMES     = 4,     // frames to check, the swarm moving
    parameter int LINE_MAX   = 16,    // the engine's per-line limit
    parameter int PAUSE_AT   = 2,     // checked frame with pause held; -1: none
    parameter int RESTART_AT = 3,     // checked frame with restart held; -1: none
    parameter bit BUS_TEST   = 1'b1,
    parameter int DUMP_FRAME = 0,     // -1: none
    parameter bit WAVES      = 1'b0
);

  localparam video_mode_e MODE = MODE_1280X720_RB2;
  localparam vmode_t T = vmode(MODE);
  localparam int HA = int'(T.h.active);
  localparam int HT = int'(T.h.total);
  localparam int VA = int'(T.v.active);
  localparam int VT = int'(T.v.total);
  localparam int Y_LINE = 328;  // swarm_fsm's line-up row
  localparam int X_GAP = 38;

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
  localparam int IMG_PIX = SPR_W * SPR_H;
  localparam int IMG_N = SPR_N_IMGS * IMG_PIX;
  localparam int PAL_N = SPR_N_PALS * SPR_N_COLORS;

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
  // The tiles and the sprites, each with its writer. The bench can take
  // the sprite bus (tb_own)
  //--------------------------------------
  pix_t          tile_pix;
  pix_t          pix;
  logic          ffb_vblank;
  logic          ffb_req;
  logic          ffb_we;
  logic [AW-1:0] ffb_addr;
  logic [DW-1:0] ffb_wdata;

  logic          vblank;
  logic          overflow;
  logic          req;
  logic          we;
  spr_addr_t     addr;
  spr_data_t     wdata;
  spr_data_t     rdata;
  logic          fsm_req;
  logic          fsm_we;
  spr_addr_t     fsm_addr;
  spr_data_t     fsm_wdata;
  logic          pause = 1'b0;
  logic          restart = 1'b0;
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
      .vblank (ffb_vblank),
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
      .vblank   (ffb_vblank),
      .pause    (1'b0),
      .restart  (1'b0),
      .req      (ffb_req),
      .we       (ffb_we),
      .addr     (ffb_addr),
      .wdata    (ffb_wdata),
      .line_row ()
  );

  sprite_engine #(
      .MODE     (MODE),
      .LINE_MAX (LINE_MAX)
  ) dut (
      .clk      (clk),
      .srst_n   (srst_n),
      .x        (x),
      .y        (y),
      .tile_pix (tile_pix),
      .pix      (pix),
      .vblank   (vblank),
      .overflow (overflow),
      .req      (req),
      .we       (we),
      .addr     (addr),
      .wdata    (wdata),
      .rdata    (rdata)
  );

  swarm_fsm #(
      .MODE   (MODE),
      .Y_LINE (Y_LINE)
  ) u_swarm (
      .clk     (clk),
      .srst_n  (srst_n),
      .vblank  (vblank & ~tb_own),  // the bench's turn: the FSM waits
      .pause   (pause),
      .restart (restart),
      .req     (fsm_req),
      .we      (fsm_we),
      .addr    (fsm_addr),
      .wdata   (fsm_wdata)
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
  // The model of the sprites, from their bus
  //--------------------------------------
  int spr_xr  [SPR_N];  // X, Y as written, 12 bits
  int spr_yr  [SPR_N];
  int spr_ctrl[SPR_N];  // CTRL, 5 bits
  bit reg_set [SPR_N * 4];
  int pal_sh  [PAL_N];
  int img_sh  [IMG_N];
  bit pal_set [PAL_N];
  bit img_set [IMG_N];
  int reg_sets = 0;
  int pal_sets = 0;
  int img_sets = 0;
  bit ovf_model = 1'b0;
  int status_clears = 0;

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
    else if ((a >= PAL_BASE) && (a < PAL_BASE + PAL_N)) begin
      i         = int'(a - PAL_BASE);
      pal_sh[i] = int'(d);
      if (!pal_set[i]) begin
        pal_set[i] = 1'b1;
        pal_sets++;
      end
    end
    else if (a == STATUS_ADDR) begin
      if (d[0] == 1'b1) begin
        ovf_model = 1'b0;
        status_clears++;
      end
    end
    else if ((a < spr_addr_t'(SPR_N * 4)) && (a % 4 != 3)) begin
      i = int'(a) / 4;
      unique case (int'(a) % 4)
        0:       spr_xr[i] = int'(d);
        1:       spr_yr[i] = int'(d);
        default: spr_ctrl[i] = int'(d) % 32;
      endcase
      if (!reg_set[a]) begin
        reg_set[a] = 1'b1;
        reg_sets++;
      end
    end
  endtask

  //--------------------------------------
  // The model's line: built at the start of each checked line, front to
  // back. win: palette entry {pal, idx} of the pixel shown, -1 the tile
  //--------------------------------------
  int line_win[HA];
  bit line_hole[HA];  // a front sprite was transparent here
  int frame_spr = 0;  // the sprites' pixels in this frame
  int frame_prio = 0;  // solid pixels hidden by a lower number
  int frame_through = 0;  // pixels seen through a front sprite's hole
  int frame_edge[4];  // sprite pixels on the screen's edges: left, right, top, bottom
  int frame_full = 0;  // lines with more than LINE_MAX sprites

  task automatic build_line(int ly);
    int n_found;
    int dy;
    int sx;
    int px_x;
    int ci;
    int ctrl;
    for (int i = 0; i < HA; i++) begin
      line_win[i]  = -1;
      line_hole[i] = 1'b0;
    end
    n_found = 0;
    for (int n = 0; n < SPR_N; n++) begin
      ctrl = spr_ctrl[n];
      dy   = ly - signed12(spr_yr[n]);
      if ((ctrl % 2 == 1) && (dy >= 0) && (dy < SPR_H)) begin
        n_found++;
        if (n_found > LINE_MAX) begin
          ovf_model = 1'b1;  // not drawn
        end
        else begin
          sx = signed12(spr_xr[n]);
          for (int c = 0; c < SPR_W; c++) begin
            px_x = sx + c;
            if ((px_x >= 0) && (px_x < HA)) begin
              ci = img_sh[((ctrl>>1)%4)*IMG_PIX+dy*SPR_W+c];
              if (ci == 0) begin
                if (line_win[px_x] < 0) begin
                  line_hole[px_x] = 1'b1;
                end
              end
              else if (line_win[px_x] < 0) begin
                line_win[px_x] = ((ctrl >> 3) % 4) * SPR_N_COLORS + ci;
                if (line_hole[px_x]) begin
                  frame_through++;
                end
              end
              else begin
                frame_prio++;
              end
            end
          end
        end
      end
    end
    if (n_found > LINE_MAX) begin
      frame_full++;
    end
  endtask

  //--------------------------------------
  // Every clock: the pixel, then the writes
  //--------------------------------------
  bit checking = 1'b0;
  int frames_done = 0;  // checked frames, all phases
  int swarm_frames = 0;  // of them, while the swarm moves
  int pixels = 0;
  int spr_pixels = 0;
  int bad_writes = 0;
  int fd = 0;
  int prev_x[SPR_N];
  int prev_y[SPR_N];
  int moves = 0;  // sprite steps checked
  int stops = 0;  // of them, at an edge
  int paused_frames = 0;
  int restart_frames = 0;
  int ovf_frames = 0;
  int bus_reads = 0;
  bit swarming = 1'b1;  // phase 1; 0: the bench sets the scenes

  // one axis: v pixels a frame, or stopped at an edge; inside 0..max
  task automatic check_axis(string ax, int p, int prev, int max, int v);
    int d;
    d = (p > prev) ? p - prev : prev - p;
    check({ax, ": inside the screen"}, (p >= 0 && p <= max) ? 1 : 0, 1);
    if (d != v) begin
      check({ax, ": its speed, or stopped at an edge"}, (p == 0 || p == max) ? 1 : 0, 1);
      stops++;
    end
  endtask

  task automatic frame_end();
    int k;
    k = frames_done;
    check($sformatf("frame %0d: the overflow flag", k), int'(overflow), int'(ovf_model));
    if (overflow == 1'b1) begin
      ovf_frames++;
    end
    if (swarming) begin
      for (int n = 0; n < SPR_N; n++) begin
        if (k == RESTART_AT) begin
          check($sformatf("restart: sprite %0d lined up, X", n), spr_xr[n], n * X_GAP);
          check($sformatf("restart: sprite %0d lined up, Y", n), spr_yr[n], Y_LINE);
        end
        else if (k == PAUSE_AT) begin
          check($sformatf("pause: sprite %0d, X stays", n), spr_xr[n], prev_x[n]);
          check($sformatf("pause: sprite %0d, Y stays", n), spr_yr[n], prev_y[n]);
        end
        else if (k > 0) begin
          check_axis($sformatf("sprite %0d X", n), spr_xr[n], prev_x[n], HA - SPR_W, n / 4 % 4 + 1);
          check_axis($sformatf("sprite %0d Y", n), spr_yr[n], prev_y[n], VA - SPR_H, n % 4 + 1);
          moves++;
        end
        else begin
          check($sformatf("start: sprite %0d lined up, Y", n), spr_yr[n], Y_LINE);
        end
        prev_x[n] = spr_xr[n];
        prev_y[n] = spr_yr[n];
      end
      if ((k == 0) || (k == RESTART_AT)) begin
        check("lined up: a line too full", (frame_full > 0) ? 1 : 0, 1);
      end
      if (k == PAUSE_AT) begin
        paused_frames++;
      end
      if (k == RESTART_AT) begin
        restart_frames++;
      end
      swarm_frames++;
      // the buttons for the next frame: the FSM reads them in the blanking
      pause   = (k + 1 == PAUSE_AT);
      restart = (k + 1 == RESTART_AT);
    end
    frames_done++;
    if ((fd != 0) && (frames_done - 1 == DUMP_FRAME)) begin
      $fclose(fd);
      fd = 0;
      $display("frame %0d written to frame.ppm", DUMP_FRAME);
    end
  endtask

  function automatic bit model_whole();
    return (map_sets == MAP_N) && (cs_sets == CS_USED) && (img_sets == IMG_N) &&
        (pal_sets == PAL_N) && (reg_sets == SPR_N * 3);
  endfunction

  bit start_frames = 1'b1;  // phase 1 checks frames as soon as the model is whole

  always @(posedge clk) begin
    pix_t want;
    int   w;
    if (srst_n == 1'b1) begin
      if ((x == '0) && (y == '0) && start_frames && model_whole()) begin
        checking      = 1'b1;
        frame_spr     = 0;
        frame_prio    = 0;
        frame_through = 0;
        frame_edge    = '{default: 0};
        frame_full    = 0;
        if ((frames_done == DUMP_FRAME) && (DUMP_FRAME >= 0)) begin
          fd = $fopen("frame.ppm", "wb");
          $fwrite(fd, "P6\n%0d %0d\n255\n", HA, VA);
        end
      end
      if (checking) begin
        if ((x == '0) && (y < pos_t'(VA))) begin
          build_line(int'(y));
        end
        if ((x < pos_t'(HA)) && (y < pos_t'(VA))) begin
          w = line_win[x];
          if (w >= 0) begin
            want = rgb_pix(pal_sh[w]);
            spr_pixels++;
            frame_spr++;
            frame_edge[0] += int'(x == '0);
            frame_edge[1] += int'(x == pos_t'(HA - 1));
            frame_edge[2] += int'(y == '0);
            frame_edge[3] += int'(y == pos_t'(VA - 1));
          end
          else begin
            want = tile_model(int'(x), int'(y));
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
  // The bus test and the scenes, after the swarm
  //--------------------------------------
  task automatic bus_read(spr_addr_t a, output spr_data_t d);
    @(negedge clk);
    tb_req  = 1'b1;
    tb_we   = 1'b0;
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

  // the scene: each sprite's X, Y, image, palette; on when used
  int sc_x[SPR_N];
  int sc_y[SPR_N];
  int sc_img[SPR_N];
  int sc_pal[SPR_N];
  bit sc_on[SPR_N];

  task automatic scene_clear();
    for (int n = 0; n < SPR_N; n++) begin
      sc_on[n] = 1'b0;
    end
  endtask

  task automatic scene_put(int n, int px_x, int px_y, int img, int pal);
    sc_x[n]   = px_x;
    sc_y[n]   = px_y;
    sc_img[n] = img;
    sc_pal[n] = pal;
    sc_on[n]  = 1'b1;
  endtask

  // write the scene in a blanking, then check one frame. Stats of it
  int sc_prio = 0;
  int sc_through = 0;
  int sc_edge[4];
  int sc_full = 0;

  task automatic show_scene(string name);
    int n0;
    wait (vblank == 1'b0);
    wait (vblank == 1'b1);
    bus_write(STATUS_ADDR, spr_data_t'(1));
    for (int n = 0; n < SPR_N; n++) begin
      bus_write(reg_addr(spr_id_t'(n), REG_X), spr_data_t'(sc_x[n]));
      bus_write(reg_addr(spr_id_t'(n), REG_Y), spr_data_t'(sc_y[n]));
      bus_write(reg_addr(spr_id_t'(n), REG_CTRL),
                spr_data_t'({sc_pal[n][1:0], sc_img[n][1:0], sc_on[n]}));
    end
    n0 = frames_done;
    start_frames = 1'b1;
    wait (frames_done == n0 + 1);
    start_frames = 1'b0;
    sc_prio    = frame_prio;
    sc_through = frame_through;
    sc_edge    = frame_edge;
    sc_full    = frame_full;
    $display("scene %s: %0d sprite pixels, %0d hidden by a lower number, %0d through a hole,",
             name, frame_spr, sc_prio, sc_through);
    $display("  edge pixels %0d left, %0d right, %0d top, %0d bottom; %0d full lines, overflow %0d",
             sc_edge[0], sc_edge[1], sc_edge[2], sc_edge[3], sc_full, overflow);
  endtask

  task automatic bus_test();
    spr_data_t d;
    @(negedge clk);
    tb_own = 1'b1;
    wait (vblank == 1'b0);  // reads are fine at any time
    for (int n = 0; n < SPR_N; n++) begin
      bus_read(reg_addr(spr_id_t'(n), REG_X), d);
      check($sformatf("bus: sprite %0d X", n), int'(d), spr_xr[n]);
      bus_read(reg_addr(spr_id_t'(n), REG_Y), d);
      check($sformatf("bus: sprite %0d Y", n), int'(d), spr_yr[n]);
      bus_read(reg_addr(spr_id_t'(n), REG_CTRL), d);
      check($sformatf("bus: sprite %0d CTRL", n), int'(d), spr_ctrl[n]);
    end
    bus_read(spr_addr_t'(3), d);
    check("bus: no register at 3", int'(d), 0);
    bus_read(STATUS_ADDR, d);
    check("bus: STATUS", int'(d), int'(ovf_model));
    for (int i = 0; i < PAL_N; i++) begin
      bus_read(PAL_BASE | spr_addr_t'(i), d);
      check($sformatf("bus: palette entry %0d", i), int'(d), pal_sh[i]);
    end
    for (int i = 0; i < IMG_N; i++) begin
      bus_read(IMG_BASE | spr_addr_t'(i), d);
      check($sformatf("bus: image pixel 0x%0h", i), int'(d), img_sh[i]);
    end

    // limit 16: a row of 16 boxes, no overflow
    scene_clear();
    for (int n = 0; n < LINE_MAX; n++) begin
      scene_put(n, n * 70, 100, 3, n % 4);
    end
    show_scene("limit 16");
    check("limit 16: full lines", sc_full, 0);
    check("limit 16: no overflow", int'(overflow), 0);

    // limit 17: one more, lower: on lines 132..163 it is the 17th
    scene_put(LINE_MAX, 1150, 132, 0, 1);
    show_scene("limit 17");
    check("limit 17: full lines", sc_full, 32);
    check("limit 17: overflow", int'(overflow), 1);
    wait (vblank == 1'b1);
    bus_read(STATUS_ADDR, d);
    check("limit 17: STATUS reads 1", int'(d), 1);
    bus_write(STATUS_ADDR, spr_data_t'(1));
    bus_read(STATUS_ADDR, d);
    check("STATUS: write 1 clears it", int'(d), 0);

    // priority: a stack of four, a ring over a box, two at one place
    scene_clear();
    scene_put(0, 400, 300, 1, 0);  // ring in front ...
    scene_put(1, 420, 310, 3, 1);  // ... of a box: seen through the hole
    scene_put(2, 380, 290, 0, 2);
    scene_put(3, 440, 280, 2, 3);
    scene_put(30, 800, 400, 1, 3);  // the same place: 30 in front
    scene_put(31, 800, 400, 3, 0);
    scene_put(9, 900, 420, 0, 1);  // a ball beside them
    show_scene("priority");
    check("priority: pixels decided", (sc_prio > 0) ? 1 : 0, 1);
    check("priority: seen through a hole", (sc_through > 0) ? 1 : 0, 1);

    // clipping: boxes over each edge and corner; just off: not drawn
    scene_clear();
    scene_put(0, -10, 200, 3, 0);  // left
    scene_put(1, -63, 300, 3, 1);
    scene_put(2, -64, 400, 3, 2);  // just off
    scene_put(3, HA - 10, 200, 3, 3);  // right
    scene_put(4, HA - 1, 300, 3, 0);
    scene_put(5, HA, 400, 3, 1);  // just off
    scene_put(6, 300, -7, 3, 2);  // top
    scene_put(7, 400, -63, 3, 3);
    scene_put(8, 500, -64, 3, 0);  // just off
    scene_put(9, 300, VA - 10, 3, 1);  // bottom
    scene_put(10, 400, VA - 1, 3, 2);
    scene_put(11, 500, VA, 3, 3);  // just off
    scene_put(12, -20, -20, 3, 0);  // corners
    scene_put(13, HA - 44, -20, 3, 1);
    scene_put(14, -20, VA - 44, 3, 2);
    scene_put(15, HA - 44, VA - 44, 3, 3);
    scene_put(16, 2000, 500, 3, 0);  // far off the right
    show_scene("clipping");
    for (int e = 0; e < 4; e++) begin
      check($sformatf("clipping: pixels on edge %0d", e), (sc_edge[e] > 0) ? 1 : 0, 1);
    end
    tb_own = 1'b0;
  endtask

  initial begin
    wait (frames_done == FRAMES);
    swarming     = 1'b0;
    start_frames = 1'b0;
    if (BUS_TEST) begin
      bus_test();
    end
    $display("%0d frames checked (%0d of the swarm), %0d pixels: %0d of the sprites",
             frames_done, swarm_frames, pixels, spr_pixels);
    $display("  %0d steps checked, %0d stopped at an edge; %0d frame(s) paused, %0d restart",
             moves, stops, paused_frames, restart_frames);
    $display("  %0d frame(s) with overflow; %0d flag clears; %0d writes outside vblank;",
             ovf_frames, status_clears, bad_writes);
    $display("  %0d bus reads checked", bus_reads);
    check("steps checked", (moves > 0) ? 1 : 0, 1);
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
      $dumpfile("tb_lab_20_2.fst");
      $dumpvars(0, tb_lab_20_2);
      $dumpoff;
      wait (checking);  // the first checked frame: the fetch of the row
      wait (int'(y) == Y_LINE - 1);
      $dumpon;
      wait (int'(y) == Y_LINE + 1);
      $dumpoff;
    end
  end

  initial begin
    #((FRAMES + 16) * HT * VT * 10ns + 1ms);
    $display("FAIL: time limit, %0d frames checked", frames_done);
    $finish;
  end

endmodule : tb_lab_20_2

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
