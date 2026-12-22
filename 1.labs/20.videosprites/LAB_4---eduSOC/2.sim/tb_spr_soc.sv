// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 20, part 4 bench: the sprites' side of the chip, from the CPU's bus
// to the pixel. spr_bridge (the CPU's clock, 108 MHz) and spr_soc (the
// engine and its control registers, on the 74.25 MHz pixel clock), on
// eduSOC's screen time base, 1280x720 CEA (video.sv's x, y counters, here
// in the bench). The tiles: a pattern of the bench, black (BGKEY) with
// red blocks and grey lines. The bench is the CPU: it writes the images,
// the palettes and the scenes through the bridge, as the firmware will.
//
//   - a model: the bench watches every write at the engine's side and
//     keeps its own copy of the sprites (registers, palettes, images,
//     BGKEY)
//   - every pixel of each checked frame against the model's pixel, found
//     front to back, as in part 3's bench
//   - the collisions of each checked frame, read back after it: the
//     model's sprite-sprite mask (every drawn sprite with a solid pixel
//     where another drawn one has one), its first pair (the top line with
//     a touch; there, in the draw's order, last sprite first, the first
//     sprite that lands on another, and the one in front of it there),
//     and its sprite-tile mask (the front sprite over a tile pixel that is
//     not BGKEY)
//   - STATUS: overflow and time over as the model's, sticky, write 1 to
//     clear
//   - the raster interrupt: for lines 0, 1, 360, 719, 720 and 749, the
//     status bit sets at the start of that line, irq follows while
//     irq_en.raster is 1 (3 clocks into the line), a write of 1 clears
//     it; never with irq_en 0
//   - the bus: every register, palette entry and image pixel read back
//     through the bridge, the control registers, beam.line
//   Scenes, a checked frame each:
//     touch      two pairs touch; a ball in a ring's hole touches nothing;
//                one over the blocks, one behind them
//     stretch    x4 and x2 sprites, mirrored, touch and cover the blocks
//     budget     7 x4 sprites on a line: the 7th is not drawn and touches
//                nothing; time over
//     limit      LINE_MAX + 1 sprites in a row: overflow
//     apart      no touch: both masks 0, no pair
//
// DUMP_FRAME >= 0: that checked frame as frame.ppm. WAVES=1: tb_spr_soc.fst.
//==========================================================================

module tb_spr_soc
  import soc_pkg::*;
  import hdmi_pkg::*;
  import spr_pkg::*;
#(
    parameter int LINE_MAX   = 16,    // the engine's per-line limit
    parameter int DUMP_FRAME = 0,     // -1: none
    parameter bit WAVES      = 1'b0
);

  localparam video_mode_e MODE = MODE_1280X720_CEA;
  localparam vmode_t T = vmode(MODE);
  localparam int HA = int'(T.h.active);
  localparam int HT = int'(T.h.total);
  localparam int VA = int'(T.v.active);
  localparam int VT = int'(T.v.total);
  localparam int BUDGET = HT - SPR_N - 8;  // the engine's draw clocks a line
  localparam int IMG_PIX = SPR_W * SPR_H;
  localparam int IMG_N = SPR_N_IMGS * IMG_PIX;
  localparam int PAL_N = SPR_N_PALS * SPR_N_COLORS;

  // the control registers, word offsets from CSR_BASE (spr.rdl)
  localparam int R_STATUS = 0;
  localparam int R_IRQ_EN = 1;
  localparam int R_RASTER = 2;
  localparam int R_BGKEY = 3;
  localparam int R_COLL_SS = 4;
  localparam int R_COLL_ST = 5;
  localparam int R_COLL_PAIR = 6;
  localparam int R_BEAM = 7;

  //--------------------------------------
  // Clocks, resets, the screen time base (video.sv's counters)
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

  //--------------------------------------
  // The tiles: black, a row of red blocks every 128 lines, a grey line
  // every 256 columns. Each is a colour of RGB444, as video.sv's CGA ones
  //--------------------------------------
  localparam int BG = 12'h000;
  localparam int BLOCK = 12'hA00;
  localparam int GRID = 12'h555;

  function automatic int tile_rgb(int px_x, int px_y);
    if ((px_x >= HA) || (px_y >= VA)) begin
      return BG;
    end
    if (((px_y % 128) >= 48) && ((px_y % 128) < 64) && ((px_x % 64) < 40)) begin
      return BLOCK;
    end
    if ((px_x % 256) == 128) begin
      return GRID;
    end
    return BG;
  endfunction

  // a colour of 4 bits to 8: c * 255 / 15
  function automatic pix_t rgb_pix(int c);
    pix_t p;
    p.r = color_t'(((c >> 8) % 16) * 17);
    p.g = color_t'(((c >> 4) % 16) * 17);
    p.b = color_t'((c % 16) * 17);
    return p;
  endfunction

  pix_t tile_pix;
  assign tile_pix = rgb_pix(tile_rgb(int'(x), int'(y)));

  //--------------------------------------
  // The DUT: the bridge and the sprites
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
      .MODE     (MODE),
      .LINE_MAX (LINE_MAX)
  ) dut (
      .clk      (clk),
      .srst_n   (srst_n),
      .x        (x),
      .y        (y),
      .tile_pix (tile_pix),
      .pix      (pix),
      .irq      (irq),
      .req      (req),
      .we       (we),
      .addr     (addr),
      .wdata    (wdata),
      .rdata    (rdata)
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

  //--------------------------------------
  // The model of the sprites, from the engine's side of the bus
  //--------------------------------------
  int spr_xr  [SPR_N];  // X, Y as written, 12 bits
  int spr_yr  [SPR_N];
  int spr_ctrl[SPR_N];  // CTRL, 6 bits
  int spr_attr[SPR_N];  // ATTR, 7 bits
  int pal_sh  [PAL_N];
  int img_sh  [IMG_N];
  int bgkey_sh = 0;
  bit ovf_model = 1'b0;
  bit tov_model = 1'b0;

  function automatic int signed12(int v);
    return (v >= 2048) ? v - 4096 : v;
  endfunction

  // a stretch code as a shift: 0 x1, 1 x2, 2 and 3 x4
  function automatic int sh_of(int code);
    return (code >= 2) ? 2 : code;
  endfunction

  task automatic sprite_write(int a, int d);
    int i;
    if (a >= int'(IMG_BASE)) begin
      img_sh[a-int'(IMG_BASE)] = d % 16;
    end
    else if ((a >= int'(PAL_BASE)) && (a < int'(PAL_BASE) + PAL_N)) begin
      pal_sh[a-int'(PAL_BASE)] = d % 4096;
    end
    else if (a == int'(CSR_BASE) + R_STATUS) begin
      if (d % 2 == 1) begin
        ovf_model = 1'b0;
      end
      if ((d >> 1) % 2 == 1) begin
        tov_model = 1'b0;
      end
    end
    else if (a == int'(CSR_BASE) + R_BGKEY) begin
      bgkey_sh = d % 4096;
    end
    else if (a < SPR_N * 4) begin
      i = a / 4;
      unique case (a % 4)
        0:       spr_xr[i] = d % 4096;
        1:       spr_yr[i] = d % 4096;
        2:       spr_ctrl[i] = d % 64;
        default: spr_attr[i] = d % 128;
      endcase
    end
  endtask

  //--------------------------------------
  // The model's line, built at the start of each checked line. Pixels
  // front to back: win, the palette entry {pal, idx} of the front pixel,
  // -1 none; who, its sprite. The touches in the draw's order: the kept
  // sprites last to first, each left to right; top, the sprite drawn
  // last at a pixel
  //--------------------------------------
  int line_win[HA];
  int line_who[HA];
  bit line_beh[HA];  // the front pixel is behind the tiles
  int line_top[HA];
  bit model_ss[SPR_N];  // this frame: touched a sprite
  bit model_st[SPR_N];  // touched a tile
  int model_a = -1;  // the first pair: a in front, b
  int model_b = -1;
  int frame_spr = 0;  // the sprites' pixels shown in this frame
  int frame_touch = 0;  // pixels written over another sprite's
  int frame_tile = 0;  // front sprite pixels over a tile that is not BGKEY
  int frame_full = 0;  // lines with more than LINE_MAX sprites
  int frame_late = 0;  // lines past the clock budget

  // sprite n's colour index at screen column px_x of line ly, its dy into
  // it; 0 off the sprite
  function automatic int spr_ci(int n, int px_x, int dy);
    int attr;
    int xsh;
    int ysh;
    int c;
    int row;
    int col;
    attr = spr_attr[n];
    xsh  = sh_of((attr >> 2) % 4);
    ysh  = sh_of((attr >> 4) % 4);
    c    = px_x - signed12(spr_xr[n]);
    if ((c < 0) || (c >= (SPR_W << xsh))) begin
      return 0;
    end
    row = dy / (1 << ysh);
    if ((attr >> 1) % 2 == 1) begin
      row = SPR_H - 1 - row;
    end
    col = c / (1 << xsh);
    if (attr % 2 == 1) begin
      col = SPR_W - 1 - col;
    end
    return img_sh[((spr_ctrl[n]>>1)%8)*IMG_PIX+row*SPR_W+col];
  endfunction

  task automatic build_line(int ly);
    int kept[$];
    int used;
    int dy;
    int ysh;
    int w;
    int sx;
    int ci;
    int n;
    bit full;
    bit late;
    for (int i = 0; i < HA; i++) begin
      line_win[i] = -1;
      line_who[i] = -1;
      line_beh[i] = 1'b0;
      line_top[i] = -1;
    end
    used = 0;
    full = 1'b0;
    late = 1'b0;
    for (int k = 0; k < SPR_N; k++) begin
      ysh = sh_of((spr_attr[k] >> 4) % 4);
      w   = SPR_W << sh_of((spr_attr[k] >> 2) % 4);
      dy  = ly - signed12(spr_yr[k]);
      if ((spr_ctrl[k] % 2 == 1) && (dy >= 0) && (dy < (SPR_H << ysh))) begin
        if (kept.size() >= LINE_MAX) begin
          ovf_model = 1'b1;  // not drawn
          full      = 1'b1;
        end
        else if (used + w + 1 > BUDGET) begin
          tov_model = 1'b1;  // not drawn
          late      = 1'b1;
        end
        else begin
          kept.push_back(k);
          used += w + 1;
        end
      end
    end
    // the pixels, front to back
    foreach (kept[i]) begin
      n  = kept[i];
      dy = ly - signed12(spr_yr[n]);
      sx = signed12(spr_xr[n]);
      for (int px_x = (sx < 0 ? 0 : sx); px_x < sx + (SPR_W << sh_of((spr_attr[n] >> 2) % 4)) &&
           px_x < HA; px_x++) begin
        ci = spr_ci(n, px_x, dy);
        if ((ci != 0) && (line_win[px_x] < 0)) begin
          line_win[px_x] = ((spr_ctrl[n] >> 4) % 4) * SPR_N_COLORS + ci;
          line_who[px_x] = n;
          line_beh[px_x] = ((spr_attr[n] >> 6) % 2 == 1);
        end
      end
    end
    // the touches, in the draw's order
    for (int i = kept.size() - 1; i >= 0; i--) begin
      n  = kept[i];
      dy = ly - signed12(spr_yr[n]);
      sx = signed12(spr_xr[n]);
      for (int px_x = (sx < 0 ? 0 : sx); px_x < sx + (SPR_W << sh_of((spr_attr[n] >> 2) % 4)) &&
           px_x < HA; px_x++) begin
        if (spr_ci(n, px_x, dy) != 0) begin
          if (line_top[px_x] >= 0) begin
            model_ss[n]              = 1'b1;
            model_ss[line_top[px_x]] = 1'b1;
            frame_touch++;
            if (model_a < 0) begin
              model_a = n;
              model_b = line_top[px_x];
            end
          end
          line_top[px_x] = n;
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
  bit start_frame = 1'b0;  // check the next frame
  int frames_done = 0;
  int pixels = 0;
  int spr_pixels = 0;
  int hidden_pixels = 0;
  int fd = 0;

  always @(posedge clk) begin
    pix_t want;
    pix_t tp;
    int   w;
    if (srst_n == 1'b1) begin
      if ((x == '0) && (y == '0) && start_frame) begin
        start_frame = 1'b0;
        checking    = 1'b1;
        frame_spr   = 0;
        frame_touch = 0;
        frame_tile  = 0;
        frame_full  = 0;
        frame_late  = 0;
        model_a     = -1;
        model_b     = -1;
        model_ss    = '{default: 1'b0};
        model_st    = '{default: 1'b0};
        if (frames_done == DUMP_FRAME) begin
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
          tp   = tile_pix;
          want = tp;
          if (w >= 0) begin
            if (tile_rgb(int'(x), int'(y)) != bgkey_sh) begin
              model_st[line_who[x]] = 1'b1;
              frame_tile++;
            end
            if (!line_beh[x] || (tp == rgb_pix(bgkey_sh))) begin
              want = rgb_pix(pal_sh[w]);
              spr_pixels++;
              frame_spr++;
            end
            else begin
              hidden_pixels++;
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
            if (fd != 0) begin
              $fclose(fd);
              fd = 0;
              $display("frame %0d written to frame.ppm", DUMP_FRAME);
            end
            frames_done++;
          end
        end
      end
      if ((req == 1'b1) && (we == 1'b1)) begin
        sprite_write(int'(addr), int'(wdata));
      end
    end
  end

  //--------------------------------------
  // The images and the palettes, written once
  //--------------------------------------
  // image m's pixel v (row), u (column): 0 a ball, 1 a ring (its hole
  // transparent), 2 a box with a mark in its top left corner, 3 a
  // triangle (the left half below the diagonal); 4..7 the same, inverted
  // colours
  function automatic int img_pixel(int m, int v, int u);
    int dx;
    int dy;
    int r2;
    int c;
    dx = 2 * u - 63;
    dy = 2 * v - 63;
    r2 = dx * dx + dy * dy;
    c  = 0;
    unique case (m % 4)
      0: c = (r2 < 60 * 60) ? ((r2 < 40 * 40) ? 2 : 1) : 0;
      1: c = ((r2 < 62 * 62) && (r2 >= 30 * 30)) ? 3 : 0;
      2: c = ((u < 16) && (v < 16)) ? 4 : (((u < 2) || (u > 61) || (v < 2) || (v > 61)) ? 1 : 2);
      default: c = (u <= v) ? 5 : 0;
    endcase
    if ((m >= 4) && (c != 0)) begin
      c = 16 - c;
    end
    return c;
  endfunction

  task automatic load_art();
    for (int m = 0; m < SPR_N_IMGS; m++) begin
      for (int v = 0; v < SPR_H; v++) begin
        for (int u = 0; u < SPR_W; u++) begin
          cpu_write(int'(img_addr(img_id_t'(m), 6'(v), 6'(u))), img_pixel(m, v, u));
        end
      end
    end
    for (int p = 0; p < SPR_N_PALS; p++) begin
      for (int i = 0; i < SPR_N_COLORS; i++) begin
        cpu_write(int'(pal_addr(pal_id_t'(p), cidx_t'(i))), (17 * i + 300 * p + 5) % 4096);
      end
    end
  endtask

  //--------------------------------------
  // Scenes
  //--------------------------------------
  function automatic int attr_of(int hf, int vf, int xs, int ys, int bh);
    return hf + 2 * vf + 4 * xs + 16 * ys + 64 * bh;
  endfunction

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
    sc_x[n]    = px_x & 12'hFFF;
    sc_y[n]    = px_y & 12'hFFF;
    sc_ctrl[n] = 1 + 2 * img + 16 * pal;
    sc_attr[n] = attr;
  endtask

  task automatic wait_vblank_start();
    wait (y < pos_t'(VA));
    wait (y >= pos_t'(VA));
  endtask

  int got_ss;
  int got_st;
  int got_pair;
  int got_status;
  int scenes = 0;

  // write the scene in a blanking, check the next frame, then its
  // collisions and STATUS
  task automatic show_scene(string name);
    int want_ss;
    int want_st;
    int want_pair;
    wait_vblank_start();
    csr_write(R_STATUS, 3);
    for (int n = 0; n < SPR_N; n++) begin
      cpu_write(int'(reg_addr(spr_id_t'(n), REG_X)), sc_x[n]);
      cpu_write(int'(reg_addr(spr_id_t'(n), REG_Y)), sc_y[n]);
      cpu_write(int'(reg_addr(spr_id_t'(n), REG_CTRL)), sc_ctrl[n]);
      cpu_write(int'(reg_addr(spr_id_t'(n), REG_ATTR)), sc_attr[n]);
    end
    check({name, ": written in the blanking"}, (y >= pos_t'(VA) && y < pos_t'(VT - 1)) ? 1 : 0, 1);
    start_frame = 1'b1;
    wait (checking);
    wait (!checking);
    wait (y >= pos_t'(VA));
    csr_read(R_COLL_SS, got_ss);
    csr_read(R_COLL_ST, got_st);
    csr_read(R_COLL_PAIR, got_pair);
    csr_read(R_STATUS, got_status);
    want_ss = 0;
    want_st = 0;
    for (int n = 0; n < SPR_N; n++) begin
      want_ss |= int'(model_ss[n]) << n;
      want_st |= int'(model_st[n]) << n;
    end
    want_pair = (model_a < 0) ? 0 : (32'h8000_0000 | (model_b << 8) | model_a);
    check({name, ": coll_ss"}, got_ss, want_ss);
    check({name, ": coll_st"}, got_st, want_st);
    check({name, ": coll_pair"}, got_pair, want_pair);
    check({name, ": STATUS overflow, time over"}, got_status % 4,
          int'(ovf_model) + 2 * int'(tov_model));
    $display("scene %s: %0d sprite pixels, %0d over another sprite, %0d over a tile;", name,
             frame_spr, frame_touch, frame_tile);
    $display("  coll_ss 0x%08h, coll_st 0x%08h, pair 0x%08h; %0d full, %0d late lines", got_ss,
             got_st, got_pair, frame_full, frame_late);
    scenes++;
  endtask

  //--------------------------------------
  // The raster interrupt
  //--------------------------------------
  int irq_rises = 0;
  int irq_x = 0;  // where the last rise came
  int irq_y = 0;
  bit irq_on = 1'b0;  // the bench has enabled it
  bit irq_q = 1'b0;

  always @(posedge clk) begin
    if ((srst_n == 1'b1) && (irq == 1'b1) && (irq_q == 1'b0)) begin
      irq_rises++;
      irq_x = int'(x);
      irq_y = int'(y);
      if (!irq_on) begin
        check("irq only while irq_en.raster is 1", 0, 1);
      end
    end
    irq_q = irq;
  end

  task automatic raster_test();
    int lines[6] = '{0, 1, 360, 719, 720, 749};
    int q;
    int n0;
    // off: the bit sets, no irq
    csr_write(R_IRQ_EN, 0);
    csr_write(R_RASTER, 100);
    wait (y == 101);
    csr_read(R_STATUS, q);
    check("raster, irq off: status.raster sets", (q >> 2) % 2, 1);
    check("raster, irq off: no irq", int'(irq), 0);
    csr_write(R_STATUS, 4);
    csr_read(R_STATUS, q);
    check("raster: write 4 clears status.raster", (q >> 2) % 2, 0);
    foreach (lines[i]) begin
      csr_write(R_RASTER, lines[i]);
      csr_read(R_RASTER, q);
      check("raster.line reads back", q, lines[i]);
      csr_write(R_STATUS, 4);
      n0 = irq_rises;
      irq_on = 1'b1;
      csr_write(R_IRQ_EN, 4);
      wait (irq_rises == n0 + 1);
      check($sformatf("raster %0d: irq at its line", lines[i]), irq_y, lines[i]);
      check($sformatf("raster %0d: irq 3 clocks into it", lines[i]), irq_x, 3);
      csr_write(R_STATUS, 4);
      @(posedge clk);
      @(posedge clk);
      check($sformatf("raster %0d: write 4 drops irq", lines[i]), int'(irq), 0);
      csr_write(R_IRQ_EN, 0);
      irq_on = 1'b0;
    end
  endtask

  //--------------------------------------
  // The bus: read back
  //--------------------------------------
  task automatic bus_test();
    int q;
    int y0;
    int y1;
    for (int n = 0; n < SPR_N; n++) begin
      cpu_read(int'(reg_addr(spr_id_t'(n), REG_X)), q);
      check($sformatf("bus: sprite %0d X", n), q, spr_xr[n]);
      cpu_read(int'(reg_addr(spr_id_t'(n), REG_Y)), q);
      check($sformatf("bus: sprite %0d Y", n), q, spr_yr[n]);
      cpu_read(int'(reg_addr(spr_id_t'(n), REG_CTRL)), q);
      check($sformatf("bus: sprite %0d CTRL", n), q, spr_ctrl[n]);
      cpu_read(int'(reg_addr(spr_id_t'(n), REG_ATTR)), q);
      check($sformatf("bus: sprite %0d ATTR", n), q, spr_attr[n]);
    end
    for (int i = 0; i < PAL_N; i++) begin
      cpu_read(int'(PAL_BASE) + i, q);
      check($sformatf("bus: palette entry %0d", i), q, pal_sh[i]);
    end
    for (int i = 0; i < IMG_N; i += 3) begin
      cpu_read(int'(IMG_BASE) + i, q);
      check($sformatf("bus: image pixel 0x%0h", i), q, img_sh[i]);
    end
    csr_read(R_BGKEY, q);
    check("bus: BGKEY", q, bgkey_sh);
    csr_read(R_COLL_PAIR + 2, q);
    check("bus: nothing after beam", q, 0);
    cpu_read(int'(CSR_BASE) + 63, q);
    check("bus: nothing at the window's end", q, 0);
    y0 = int'(y);
    csr_read(R_BEAM, q);
    y1 = int'(y);
    check("bus: beam.line is the line now", (q == y0 || q == y1) ? 1 : 0, 1);
  endtask

  initial begin
    wait (arst_n && srst_n);
    load_art();
    csr_write(R_BGKEY, BG);

    // touch: 0 over 1; 2 over 3 (mirrored x2); ball 4 inside ring 5's
    // hole (x4); 6 over the blocks, 7 behind them; 8 alone
    scene_clear();
    scene_put(0, 100, 100, 0, 0, 0);
    scene_put(1, 140, 120, 2, 1, 0);
    scene_put(2, 400, 60, 3, 2, attr_of(1, 0, 1, 1, 0));
    scene_put(3, 480, 100, 0, 3, attr_of(0, 1, 0, 0, 0));
    scene_put(4, 696, 246, 0, 1, 0);
    scene_put(5, 600, 150, 1, 2, attr_of(0, 0, 2, 2, 0));
    scene_put(6, 900, 160, 2, 0, 0);
    scene_put(7, 1000, 280, 0, 2, attr_of(0, 0, 1, 1, 1));
    scene_put(8, 200, 500, 4, 3, 0);
    show_scene("touch");
    check("touch: 0 and 1, 2 and 3", got_ss % 16, 15);
    check("touch: the ball in the ring's hole touches nothing", (got_ss >> 4) % 4, 0);
    check("touch: 6 and 7 on the blocks", (got_st >> 6) % 4, 3);

    // stretch: x4 and x2, mirrored, over each other and the blocks
    scene_clear();
    scene_put(0, 200, 30, 3, 0, attr_of(1, 0, 2, 2, 0));
    scene_put(1, 300, 150, 2, 1, attr_of(0, 1, 1, 2, 0));
    scene_put(2, 700, 40, 1, 2, attr_of(1, 1, 2, 1, 0));
    scene_put(3, 820, 100, 5, 3, attr_of(0, 0, 1, 1, 1));
    show_scene("stretch");
    check("stretch: in the budget", frame_late, 0);

    // budget: 7 x4 sprites side by side, overlapping, 257 clocks each;
    // 1610 in the budget: the 7th is not drawn
    scene_clear();
    for (int n = 0; n < 7; n++) begin
      scene_put(n, 10 + 180 * n, 300, 0, n % 4, attr_of(0, 0, 2, 0, 0));
    end
    show_scene("budget");
    check("budget: time over", got_status / 2 % 2, 1);
    check("budget: the 7th, not drawn, touches nothing", (got_ss >> 6) % 2, 0);

    // limit: LINE_MAX + 1 sprites in a row, 70 apart
    scene_clear();
    for (int n = 0; n <= LINE_MAX; n++) begin
      scene_put(n, 10 + 70 * n, 400, n % 8, n % 4, 0);
    end
    show_scene("limit");
    check("limit: overflow", got_status % 2, 1);

    // apart: no touch, no pair
    scene_clear();
    for (int n = 0; n < 4; n++) begin
      scene_put(n, 100 + 300 * n, 600, n, n, 0);
    end
    show_scene("apart");
    check("apart: no touch", got_ss, 0);
    check("apart: no pair", got_pair, 0);

    raster_test();
    bus_test();

    $display("%0d frames checked, %0d pixels: %0d of the sprites, %0d hidden by the tiles",
             frames_done, pixels, spr_pixels, hidden_pixels);
    $display("  %0d bus writes, %0d bus reads; %0d raster interrupts", bus_writes, bus_reads,
             irq_rises);
    check("scenes", scenes, 5);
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
      $dumpfile("tb_spr_soc.fst");
      $dumpvars(0, tb_spr_soc);
    end
  end

  initial begin
    #500ms;
    $display("FAIL: time limit, %0d frames checked", frames_done);
    $finish;
  end

endmodule : tb_spr_soc

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
