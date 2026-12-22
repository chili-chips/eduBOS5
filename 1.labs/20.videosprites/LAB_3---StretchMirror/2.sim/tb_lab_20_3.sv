// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 20, part 3 bench: stretch, mirror, animation, over or under the
// tiles. The frame buffer and line_fsm (lab 3), sprite_engine and
// show_fsm, on the screen time base of hdmi_backend (its x, y counters,
// here in the bench), 1280x720 RB2. It checks the picture, pixel by
// pixel:
//
//   - a model: the bench watches every write on both buses and keeps its
//     own copy of the tiles and of the sprites (registers, BGKEY,
//     palettes, images, the two flags)
//   - every pixel of each checked frame against the model's pixel. The
//     model finds it its own way, front to back: per line, the sprites by
//     number that cross it, while LINE_MAX sprites and the clock budget
//     last; per pixel, the first of them with a solid pixel there, its
//     image pixel found by divide and mirror; behind the tiles, it shows
//     only on BGKEY. A line past a limit sets its flag, and the engine's
//     flags must match at each frame's end
//   - the show, frame by frame: the fixed sprites as set; Pac-Man moves 4
//     or stops at an edge, mirrored when he goes left, his image one of
//     4..7, one step at a time; the balls move their speeds; pause
//     (PAUSE_AT) keeps them; S1 (BEHIND_AT) puts all behind the tiles
//   - the writers write only while the engine's vblank is 1
//   - BUS_TEST: then the bench takes the sprite bus. It reads back every
//     register, BGKEY, STATUS, palette entry and image pixel, then sets up
//     scenes, a checked frame each:
//       mirror      boxes and Pac-Man, four ways, also stretched
//       stretch     every x1, x2, x4 pair, and code 3 (as x4)
//       time over   6 sprites x4 across on a line: the 6th does not fit;
//                   STATUS reads 2, write 2 clears it. Then 17 x1:
//                   overflow, STATUS 1
//       behind      a column behind the tiles; a sprite behind in front
//                   of one in front: the VIC-II's quirk
//       animation   one CTRL write, the next image
//       clipping    x4 sprites half off each edge and corner, and just off
//
// DUMP_FRAME >= 0: that checked frame as frame.ppm. WAVES=1:
// tb_lab_20_3.fst: the fetch of Pac-Man's first line, in the first
// checked frame.
//==========================================================================

module tb_lab_20_3
  import hdmi_pkg::*;
  import ffb_pkg::*;
  import spr_pkg::*;
#(
    parameter int FRAMES     = 6,     // frames to check, the show moving
    parameter int LINE_MAX   = 16,    // the engine's per-line limit
    parameter int PAUSE_AT   = 2,     // checked frame with pause held; -1: none
    parameter int BEHIND_AT  = 4,     // checked frame with S1 held; -1: none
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
  localparam int BUDGET = HT - SPR_N - 8;  // the engine's draw clocks a line
  localparam int X_MAX = HA - 2 * SPR_W;  // show_fsm's movers, x2
  localparam int Y_MAX = VA - 2 * SPR_H;
  localparam int PAC_Y = 360;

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
  logic          time_over;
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
  logic          behind_all = 1'b0;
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
      .clk       (clk),
      .srst_n    (srst_n),
      .x         (x),
      .y         (y),
      .tile_pix  (tile_pix),
      .pix       (pix),
      .vblank    (vblank),
      .overflow  (overflow),
      .time_over (time_over),
      .req       (req),
      .we        (we),
      .addr      (addr),
      .wdata     (wdata),
      .rdata     (rdata)
  );

  show_fsm #(
      .MODE (MODE)
  ) u_show (
      .clk        (clk),
      .srst_n     (srst_n),
      .vblank     (vblank & ~tb_own),  // the bench's turn: the FSM waits
      .pause      (pause),
      .behind_all (behind_all),
      .req        (fsm_req),
      .we         (fsm_we),
      .addr       (fsm_addr),
      .wdata      (fsm_wdata)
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
  int spr_ctrl[SPR_N];  // CTRL, 6 bits
  int spr_attr[SPR_N];  // ATTR, 7 bits
  bit reg_set [SPR_N * 4];
  int pal_sh  [PAL_N];
  int img_sh  [IMG_N];
  bit pal_set [PAL_N];
  bit img_set [IMG_N];
  int bgkey_sh = 0;
  int reg_sets = 0;
  int pal_sets = 0;
  int img_sets = 0;
  bit ovf_model = 1'b0;
  bit tov_model = 1'b0;
  int status_clears = 0;
  int tb_writes = 0;  // the bench's own writes

  function automatic int signed12(int v);
    return (v >= 2048) ? v - 4096 : v;
  endfunction

  // a stretch code as a shift: 0 x1, 1 x2, 2 and 3 x4
  function automatic int sh_of(int code);
    return (code >= 2) ? 2 : code;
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
      end
      if (d[1] == 1'b1) begin
        tov_model = 1'b0;
      end
      status_clears++;
    end
    else if (a == BGKEY_ADDR) begin
      bgkey_sh = int'(d);
    end
    else if (a < spr_addr_t'(SPR_N * 4)) begin
      i = int'(a) / 4;
      unique case (int'(a) % 4)
        0:       spr_xr[i] = int'(d);
        1:       spr_yr[i] = int'(d);
        2:       spr_ctrl[i] = int'(d) % 64;
        default: spr_attr[i] = int'(d) % 128;
      endcase
      if (!reg_set[a]) begin
        reg_set[a] = 1'b1;
        reg_sets++;
      end
    end
  endtask

  //--------------------------------------
  // The model's line: built at the start of each checked line, front to
  // back. win: palette entry {pal, idx} of the front pixel, -1 none
  //--------------------------------------
  int line_win[HA];
  bit line_beh[HA];  // the front pixel is behind the tiles
  bit line_hole[HA];  // a front sprite was transparent here
  bit line_under[HA];  // a sprite in front of the tiles lies under it
  int frame_spr = 0;  // the sprites' pixels shown in this frame
  int frame_prio = 0;  // solid pixels hidden by a lower number
  int frame_through = 0;  // pixels seen through a front sprite's hole
  int frame_hidden = 0;  // a sprite's pixels hidden by the tiles
  int frame_quirk = 0;  // of them, over a sprite in front of the tiles
  int frame_edge[4];  // sprite pixels on the screen's edges: left, right, top, bottom
  int frame_full = 0;  // lines with more than LINE_MAX sprites
  int frame_late = 0;  // lines past the clock budget

  task automatic build_line(int ly);
    int  n_kept;
    int  used;
    int  dy;
    int  sx;
    int  px_x;
    int  ci;
    int  ctrl;
    int  attr;
    int  xsh;
    int  ysh;
    int  w;
    int  row;
    int  col;
    bit  full;
    bit  late;
    for (int i = 0; i < HA; i++) begin
      line_win[i]   = -1;
      line_beh[i]   = 1'b0;
      line_hole[i]  = 1'b0;
      line_under[i] = 1'b0;
    end
    n_kept = 0;
    used   = 0;
    full   = 1'b0;
    late   = 1'b0;
    for (int n = 0; n < SPR_N; n++) begin
      ctrl = spr_ctrl[n];
      attr = spr_attr[n];
      xsh  = sh_of((attr >> 2) % 4);
      ysh  = sh_of((attr >> 4) % 4);
      w    = SPR_W << xsh;
      dy   = ly - signed12(spr_yr[n]);
      if ((ctrl % 2 == 1) && (dy >= 0) && (dy < (SPR_H << ysh))) begin
        if (n_kept >= LINE_MAX) begin
          ovf_model = 1'b1;  // not drawn
          full      = 1'b1;
        end
        else if (used + w + 1 > BUDGET) begin
          tov_model = 1'b1;  // not drawn
          late      = 1'b1;
        end
        else begin
          n_kept++;
          used += w + 1;
          sx  = signed12(spr_xr[n]);
          row = dy / (1 << ysh);
          if ((attr >> 1) % 2 == 1) begin
            row = SPR_H - 1 - row;
          end
          for (int c = 0; c < w; c++) begin
            px_x = sx + c;
            if ((px_x >= 0) && (px_x < HA)) begin
              col = c / (1 << xsh);
              if (attr % 2 == 1) begin
                col = SPR_W - 1 - col;
              end
              ci = img_sh[((ctrl>>1)%8)*IMG_PIX+row*SPR_W+col];
              if (ci == 0) begin
                if (line_win[px_x] < 0) begin
                  line_hole[px_x] = 1'b1;
                end
              end
              else if (line_win[px_x] < 0) begin
                line_win[px_x] = ((ctrl >> 4) % 4) * SPR_N_COLORS + ci;
                line_beh[px_x] = ((attr >> 6) % 2 == 1);
                if (line_hole[px_x]) begin
                  frame_through++;
                end
              end
              else begin
                frame_prio++;
                if ((attr >> 6) % 2 == 0) begin
                  line_under[px_x] = 1'b1;
                end
              end
            end
          end
        end
      end
    end
    frame_full += int'(full);
    frame_late += int'(late);
  endtask

  //--------------------------------------
  // Every clock: the pixel, then the writes
  //--------------------------------------
  bit checking = 1'b0;
  int frames_done = 0;  // checked frames, all phases
  int show_frames = 0;  // of them, while the show moves
  int pixels = 0;
  int spr_pixels = 0;
  int hidden_pixels = 0;
  int bad_writes = 0;
  int fd = 0;
  int prev_x[SPR_N];
  int prev_y[SPR_N];
  int prev_img = -1;  // Pac-Man's image, the frame before
  int img_steps = 0;  // his image changes
  int img_seen = 0;  // a bit per image he showed
  int moves = 0;  // steps checked
  int stops = 0;  // of them, at an edge
  int paused_frames = 0;
  int behind_frames = 0;
  int ovf_frames = 0;
  int tov_frames = 0;
  int bus_reads = 0;
  bit showing = 1'b1;  // phase 1; 0: the bench sets the scenes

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

  // show_fsm's fixed sprites, 0..8: X, Y, CTRL, ATTR
  task automatic check_fixed();
    int want_x[9] = '{40, 136, 232, 328, 440, 528, 680, 768, 960};
    int want_c[9] = '{7, 23, 39, 55, 1, 17, 33, 49, 3};
    int want_a[9] = '{0, 1, 2, 3, 0, 4, 16, 20, 40};
    for (int n = 0; n < 9; n++) begin
      check($sformatf("show: sprite %0d X", n), spr_xr[n], want_x[n]);
      check($sformatf("show: sprite %0d Y", n), spr_yr[n], 40);
      check($sformatf("show: sprite %0d CTRL", n), spr_ctrl[n], want_c[n]);
      check($sformatf("show: sprite %0d ATTR", n), spr_attr[n] % 64, want_a[n]);
    end
    for (int n = 12; n < SPR_N; n++) begin
      check($sformatf("show: sprite %0d off", n), spr_ctrl[n] % 2, 0);
    end
  endtask

  task automatic frame_end();
    int k;
    int im;
    k = frames_done;
    check($sformatf("frame %0d: the overflow flag", k), int'(overflow), int'(ovf_model));
    check($sformatf("frame %0d: the time over flag", k), int'(time_over), int'(tov_model));
    ovf_frames += int'(overflow);
    tov_frames += int'(time_over);
    if (showing) begin
      check_fixed();
      im = (spr_ctrl[9] >> 1) % 8;
      check("Pac-Man: an image of 4..7", (im >= 4) ? 1 : 0, 1);
      img_seen |= 1 << im;
      if (prev_img >= 0) begin
        check("Pac-Man: one image step a time", (im - prev_img <= 1 && prev_img - im <= 1) ? 1 : 0,
              1);
        img_steps += int'(im != prev_img);
      end
      prev_img = im;
      for (int b = 0; b < 12; b++) begin
        check($sformatf("show: sprite %0d behind", b), (spr_attr[b] >> 6) % 2,
              int'((b == 11) || (k == BEHIND_AT)));
      end
      if (k == PAUSE_AT) begin
        for (int n = 9; n < 12; n++) begin
          check($sformatf("pause: sprite %0d, X stays", n), spr_xr[n], prev_x[n]);
          check($sformatf("pause: sprite %0d, Y stays", n), spr_yr[n], prev_y[n]);
        end
        paused_frames++;
      end
      else if (k > 0) begin
        check_axis("Pac-Man X", spr_xr[9], prev_x[9], X_MAX, 4);
        check("Pac-Man Y", spr_yr[9], PAC_Y);
        if ((spr_xr[9] < prev_x[9]) && (spr_xr[9] != 0)) begin
          check("Pac-Man going left: mirrored", spr_attr[9] % 2, 1);
        end
        else if (spr_xr[9] != X_MAX) begin
          check("Pac-Man going right: not mirrored", spr_attr[9] % 2, 0);
        end
        check_axis("ball 10 X", spr_xr[10], prev_x[10], X_MAX, 3);
        check_axis("ball 10 Y", spr_yr[10], prev_y[10], Y_MAX, 2);
        check_axis("ball 11 X", spr_xr[11], prev_x[11], X_MAX, 2);
        check_axis("ball 11 Y", spr_yr[11], prev_y[11], Y_MAX, 3);
        moves++;
      end
      if (k == BEHIND_AT) begin
        behind_frames++;
        check("S1: sprite pixels hidden by the tiles", (frame_hidden > 0) ? 1 : 0, 1);
      end
      for (int n = 0; n < SPR_N; n++) begin
        prev_x[n] = spr_xr[n];
        prev_y[n] = spr_yr[n];
      end
      show_frames++;
      // the buttons for the next frame: the FSM reads them in the blanking
      pause      = (k + 1 == PAUSE_AT);
      behind_all = (k + 1 == BEHIND_AT);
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
        (pal_sets == PAL_N) && (reg_sets == SPR_N * 4);
  endfunction

  bit start_frames = 1'b1;  // phase 1 checks frames as soon as the model is whole

  always @(posedge clk) begin
    pix_t want;
    pix_t tp;
    int   w;
    if (srst_n == 1'b1) begin
      if ((x == '0) && (y == '0) && start_frames && model_whole()) begin
        checking      = 1'b1;
        frame_spr     = 0;
        frame_prio    = 0;
        frame_through = 0;
        frame_hidden  = 0;
        frame_quirk   = 0;
        frame_edge    = '{default: 0};
        frame_full    = 0;
        frame_late    = 0;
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
          w    = line_win[x];
          tp   = tile_model(int'(x), int'(y));
          want = tp;
          if (w >= 0) begin
            if (!line_beh[x] || (tp == rgb_pix(bgkey_sh))) begin
              want = rgb_pix(pal_sh[w]);
              spr_pixels++;
              frame_spr++;
              frame_edge[0] += int'(x == '0);
              frame_edge[1] += int'(x == pos_t'(HA - 1));
              frame_edge[2] += int'(y == '0);
              frame_edge[3] += int'(y == pos_t'(VA - 1));
            end
            else begin
              hidden_pixels++;
              frame_hidden++;
              frame_quirk += int'(line_under[x]);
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
        tb_writes += int'(tb_own);
      end
    end
  end

  //--------------------------------------
  // The bus test and the scenes, after the show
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

  // ATTR from its fields
  function automatic int attr_of(int hf, int vf, int xs, int ys, int bh);
    return hf + 2 * vf + 4 * xs + 16 * ys + 64 * bh;
  endfunction

  // the scene: each sprite's X, Y, CTRL, ATTR; off when unused
  int sc_x[SPR_N];
  int sc_y[SPR_N];
  int sc_ctrl[SPR_N];
  int sc_attr[SPR_N];

  task automatic scene_clear();
    for (int n = 0; n < SPR_N; n++) begin
      sc_x[n]    = 0;
      sc_y[n]    = 0;
      sc_ctrl[n] = 0;
      sc_attr[n] = 0;
    end
  endtask

  task automatic scene_put(int n, int px_x, int px_y, int img, int pal, int attr);
    sc_x[n]    = px_x;
    sc_y[n]    = px_y;
    sc_ctrl[n] = 1 + 2 * img + 16 * pal;
    sc_attr[n] = attr;
  endtask

  // check one frame from now on. Stats of it
  int sc_spr = 0;
  int sc_prio = 0;
  int sc_through = 0;
  int sc_hidden = 0;
  int sc_quirk = 0;
  int sc_edge[4];
  int sc_full = 0;
  int sc_late = 0;

  task automatic check_frame(string name);
    int n0;
    n0 = frames_done;
    start_frames = 1'b1;
    wait (frames_done == n0 + 1);
    start_frames = 1'b0;
    sc_spr     = frame_spr;
    sc_prio    = frame_prio;
    sc_through = frame_through;
    sc_hidden  = frame_hidden;
    sc_quirk   = frame_quirk;
    sc_edge    = frame_edge;
    sc_full    = frame_full;
    sc_late    = frame_late;
    $display("scene %s: %0d sprite pixels, %0d hidden by a lower number, %0d through a hole,",
             name, sc_spr, sc_prio, sc_through);
    $display("  %0d hidden by the tiles (%0d the quirk); edges %0d %0d %0d %0d;", sc_hidden,
             sc_quirk, sc_edge[0], sc_edge[1], sc_edge[2], sc_edge[3]);
    $display("  %0d full lines, %0d late lines; overflow %0d, time over %0d", sc_full, sc_late,
             overflow, time_over);
  endtask

  // write the scene in a blanking, then check one frame
  task automatic show_scene(string name);
    wait (vblank == 1'b0);
    wait (vblank == 1'b1);
    bus_write(STATUS_ADDR, spr_data_t'(3));
    for (int n = 0; n < SPR_N; n++) begin
      bus_write(reg_addr(spr_id_t'(n), REG_X), spr_data_t'(sc_x[n]));
      bus_write(reg_addr(spr_id_t'(n), REG_Y), spr_data_t'(sc_y[n]));
      bus_write(reg_addr(spr_id_t'(n), REG_CTRL), spr_data_t'(sc_ctrl[n]));
      bus_write(reg_addr(spr_id_t'(n), REG_ATTR), spr_data_t'(sc_attr[n]));
    end
    check_frame(name);
  endtask

  task automatic bus_test();
    spr_data_t d;
    int        w0;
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
      bus_read(reg_addr(spr_id_t'(n), REG_ATTR), d);
      check($sformatf("bus: sprite %0d ATTR", n), int'(d), spr_attr[n]);
    end
    bus_read(STATUS_ADDR, d);
    check("bus: STATUS", int'(d), int'(ovf_model) + 2 * int'(tov_model));
    bus_read(BGKEY_ADDR, d);
    check("bus: BGKEY", int'(d), bgkey_sh);
    bus_read(spr_addr_t'(16'h0082), d);
    check("bus: nothing at 0x0082", int'(d), 0);
    for (int i = 0; i < PAL_N; i++) begin
      bus_read(PAL_BASE | spr_addr_t'(i), d);
      check($sformatf("bus: palette entry %0d", i), int'(d), pal_sh[i]);
    end
    for (int i = 0; i < IMG_N; i++) begin
      bus_read(IMG_BASE | spr_addr_t'(i), d);
      check($sformatf("bus: image pixel 0x%0h", i), int'(d), img_sh[i]);
    end

    // mirror: a box four ways, Pac-Man four ways, a box x2 mirrored
    scene_clear();
    for (int f = 0; f < 4; f++) begin
      scene_put(f, 100 + 100 * f, 100, 3, f, attr_of(f % 2, f / 2, 0, 0, 0));
      scene_put(4 + f, 100 + 100 * f, 220, 7, 1, attr_of(f % 2, f / 2, 0, 0, 0));
      scene_put(8 + f, 560 + 150 * f, 100, 3, f, attr_of(f % 2, f / 2, 1, 1, 0));
    end
    show_scene("mirror");

    // stretch: every pair of x1, x2, x4; code 3 is x4
    scene_clear();
    for (int i = 0; i < 9; i++) begin
      scene_put(i, 20 + (i % 3 == 0 ? 0 : (i % 3 == 1 ? 90 : 240)),
                10 + (i / 3 == 0 ? 0 : (i / 3 == 1 ? 90 : 240)), 1, i % 4,
                attr_of(0, 0, i % 3, i / 3, 0));
      scene_put(9 + i, 540 + (i % 3 == 0 ? 0 : (i % 3 == 1 ? 90 : 240)),
                10 + (i / 3 == 0 ? 0 : (i / 3 == 1 ? 90 : 240)), 3, (i + 1) % 4,
                attr_of(i % 2, 0, i % 3, i / 3, 0));
    end
    scene_put(18, 1010, 400, 0, 2, attr_of(0, 1, 3, 3, 0));
    show_scene("stretch");
    check("stretch: in budget", sc_late, 0);

    // time over: 6 sprites x4 across, 257 clocks each, 1320 in the budget
    scene_clear();
    for (int n = 0; n < 6; n++) begin
      scene_put(n, 10 + 210 * n, 100, 3, n % 4, attr_of(0, 0, 2, 0, 0));
    end
    show_scene("time over");
    check("time over: late lines", sc_late, (LINE_MAX >= 6) ? 64 : 0);
    check("time over: no overflow", int'(overflow), (LINE_MAX >= 6) ? 0 : 1);
    wait (vblank == 1'b1);
    bus_read(STATUS_ADDR, d);
    check("time over: STATUS reads 2", int'(d), (LINE_MAX >= 6) ? 2 : 1);
    bus_write(STATUS_ADDR, spr_data_t'(2));
    bus_read(STATUS_ADDR, d);
    check("STATUS: write 2 clears time over", int'(d) / 2, 0);

    // limit 17: 17 sprites x1, 65 clocks each: overflow, in the budget
    scene_clear();
    for (int n = 0; n <= LINE_MAX; n++) begin
      scene_put(n, 10 + 70 * (n % 18), 300 + 4 * (n / 18), 0, n % 4, 0);
    end
    show_scene("limit 17");
    check("limit 17: overflow", int'(overflow), 1);
    check("limit 17: full lines", (sc_full > 0) ? 1 : 0, 1);
    wait (vblank == 1'b1);
    bus_read(STATUS_ADDR, d);
    check("limit 17: STATUS reads 1", int'(d), 1);
    bus_write(STATUS_ADDR, spr_data_t'(1));
    bus_read(STATUS_ADDR, d);
    check("STATUS: write 1 clears overflow", int'(d), 0);

    // behind: a column behind the tiles, top to bottom; sprite 3 behind,
    // over sprite 4 in front: where a tile covers 3, it hides 4 too
    scene_clear();
    scene_put(0, 100, 0, 3, 0, attr_of(0, 0, 1, 2, 1));
    scene_put(1, 100, 256, 1, 1, attr_of(0, 0, 1, 2, 1));
    scene_put(2, 100, 512, 0, 2, attr_of(0, 0, 1, 2, 1));
    scene_put(3, 500, 300, 1, 0, attr_of(0, 0, 1, 1, 1));
    scene_put(4, 540, 330, 3, 1, attr_of(0, 0, 1, 1, 0));
    scene_put(5, 900, 300, 0, 3, attr_of(0, 0, 1, 1, 0));
    show_scene("behind");
    check("behind: pixels hidden by the tiles", (sc_hidden > 0) ? 1 : 0, 1);
    check("behind: the quirk", (sc_quirk > 0) ? 1 : 0, 1);

    // animation: Pac-Man, then one CTRL write gives the next image
    scene_clear();
    scene_put(0, 600, 300, 4, 1, attr_of(0, 0, 2, 2, 0));
    show_scene("animation, image 4");
    w0 = tb_writes;
    wait (vblank == 1'b0);
    wait (vblank == 1'b1);
    bus_write(reg_addr(spr_id_t'(0), REG_CTRL), spr_data_t'(1 + 2 * 7 + 16 * 1));
    check_frame("animation, image 7");
    check("animation: one write", tb_writes - w0, 1);

    // clipping: x4 sprites over each edge and corner; just off: not drawn
    scene_clear();
    scene_put(0, -200, 200, 3, 0, attr_of(0, 0, 2, 0, 0));  // left
    scene_put(1, -256, 300, 3, 1, attr_of(0, 0, 2, 0, 0));  // just off
    scene_put(2, HA - 30, 200, 3, 2, attr_of(1, 0, 2, 0, 0));  // right
    scene_put(3, 400, -200, 3, 3, attr_of(0, 1, 0, 2, 0));  // top
    scene_put(4, 500, -256, 3, 0, attr_of(0, 0, 0, 2, 0));  // just off
    scene_put(5, 600, VA - 30, 3, 1, attr_of(0, 0, 0, 2, 0));  // bottom
    scene_put(6, -250, -250, 1, 2, attr_of(1, 1, 2, 2, 0));  // corners
    scene_put(7, HA - 10, VA - 10, 1, 3, attr_of(0, 0, 2, 2, 0));
    scene_put(8, 1900, 500, 3, 0, attr_of(0, 0, 2, 2, 0));  // far off the right
    show_scene("clipping");
    for (int e = 0; e < 4; e++) begin
      check($sformatf("clipping: pixels on edge %0d", e), (sc_edge[e] > 0) ? 1 : 0, 1);
    end
    tb_own = 1'b0;
  endtask

  initial begin
    wait (frames_done == FRAMES);
    showing      = 1'b0;
    start_frames = 1'b0;
    if (BUS_TEST) begin
      bus_test();
    end
    $display("%0d frames checked (%0d of the show), %0d pixels: %0d of the sprites",
             frames_done, show_frames, pixels, spr_pixels);
    $display("  %0d hidden by the tiles; %0d steps checked, %0d stopped at an edge;",
             hidden_pixels, moves, stops);
    $display("  Pac-Man: %0d image steps, images seen 0x%0h; %0d frame(s) paused, %0d behind",
             img_steps, img_seen, paused_frames, behind_frames);
    $display("  %0d frame(s) with overflow, %0d with time over; %0d writes outside vblank;",
             ovf_frames, tov_frames, bad_writes);
    $display("  %0d bus reads checked", bus_reads);
    check("steps checked", (moves > 0) ? 1 : 0, 1);
    if (moves >= 4) begin  // a step every 4 frames
      check("Pac-Man chomps", (img_steps > 0) ? 1 : 0, 1);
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
      $dumpfile("tb_lab_20_3.fst");
      $dumpvars(0, tb_lab_20_3);
      $dumpoff;
      wait (checking);  // the first checked frame: the fetch of Pac-Man's row
      wait (int'(y) == PAC_Y - 1);
      $dumpon;
      wait (int'(y) == PAC_Y + 1);
      $dumpoff;
    end
  end

  initial begin
    #((FRAMES + 20) * HT * VT * 10ns + 1ms);
    $display("FAIL: time limit, %0d frames checked", frames_done);
    $finish;
  end

endmodule : tb_lab_20_3

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
