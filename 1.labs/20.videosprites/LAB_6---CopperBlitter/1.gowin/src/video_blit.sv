// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 6: eduSOC's video (2.rtl/1.lib/video/video.sv), with one
//   change: the glyph RAM's port B, the screen's, is shared with the
//   blitter (blitter.sv). The screen reads it while it shows a pixel; the
//   blitter has it in the blanking (blt_free), to read and to write. The
//   rest is video.sv as it is.
//
//   eduSOC video: a text and tile frame buffer on the fabric (0x3000_0000),
//   shown on HDMI 1280x720p60 or on the 5" RGB LCD 800x480, one per build
//   (VIDEO_OUT, soc_pkg). The screen is a grid of cells of 8x16 pixels
//   (160x45 or 100x30, csr.video.info); a cell names one of 256 glyphs and
//   two of 16 colours (video_pkg). The glyphs start as a font (ASCII,
//   6.build/sw_build/font.INIT.vh) and some tiles; the firmware may redraw
//   any of them.
//
//   Two clock domains:
//    - clk (bus.clk, 108 MHz): the fabric's reads and writes, the CSR
//    - clk_pix (74.25 or 33.75 MHz, fpga_hdmi_pll or fpga_pll): the screen
//   They meet only here, in the CDC points:
//    - the frame buffer: dual-clock block RAMs (cells: two 8192 x 8, the
//      glyph and the colours; glyphs: 4096 x 8). The fabric writes and
//      reads port A on clk, the screen reads port B on clk_pix. A word the
//      screen reads while it is written shows old or new: a pixel, for a
//      frame
//    - csr.video.ctrl.enable into clk_pix: two flops (a level the firmware
//      sets and leaves)
//    - the frame counter: clk_pix toggles a flop each frame; three flops
//      bring it to clk, where its edges count (csr.video.frame)
//    - HDMI hot plug detect (pin 26), into clk: two flops
//   No other signal crosses.
//
//   The fabric side (soc_if, one access at a time): byte address bit 16
//   picks the glyphs (1) or the cells (0); a cell is a word, bytes 0 (the
//   glyph) and 1 (colours) written by their byte enables. A write is ready
//   at once, a read a clock later.
//
//   The screen side, a pipeline of 3 pixel clocks after the timing counters:
//   the cell (RAM read), its glyph row (RAM read), the pixel's colour. The
//   syncs and the data enable go along with it.
//
//   Sprites (lab 21) go over the tiles outside this block: the pixel clock,
//   the position and its tile colour go out, and the colour to show comes
//   back in the same clock. Without sprites: pix = tile.
//
//   HDMI reuses the core of the HDMI labs (1.labs/02.HDMI123/0.hdmi-core):
//   hdmi_pkg (the mode MODE_1280X720_CEA, the types), fpga_hdmi_pll,
//   hdmi_tmds_enc, fpga_oser10, fpga_olvds. The LCD has its own PLL
//   (fpga_pll, 27 MHz x 5 / 4 = 33.75 MHz).
//
//   Pins. HDMI: 4 TMDS pairs (clock, blue, green, red) out of OSER10
//   serializers and emulated LVDS buffers, on pins 33-40; pins 25 and 26
//   (HDMI CEC, HPD) are inputs. LCD: RGB565, the syncs, DE, the clock (an
//   ODDR) and the backlight enable; R5-R7 and G2-G6 on the same pins 33-40
//   (vid_p, vid_n), so a build has one or the other. Each LCD data pin
//   comes from its own flop.
//==========================================================================

module video_blit
  import soc_pkg::*;
  import csr_pkg::*;
  import hdmi_pkg::*;
  import video_pkg::*;
  import cb_pkg::*;
#(
    parameter int VIDEO_OUT = VIDEO_HDMI  // VIDEO_HDMI or VIDEO_LCD (soc_pkg)
) (
    input  logic                   clk_27,     // the oscillator, for the video PLL
    soc_if.SLV                     bus,        // the frame buffer, on clk

    input  csr__out_t              from_csr,
    output csr__video__in_t        to_csr,

    // pins 33-40: HDMI {red, green, blue, clock} pairs, or LCD (vid_p,
    // vid_n) = ({R6, G2, G4, G6}, {R5, R7, G3, G5})
    output logic            [3:0]  vid_p,
    output logic            [3:0]  vid_n,
    // LCD only
    output logic            [1:0]  lcd_r_lo,   // R4, R3
    output logic                   lcd_g7,
    output logic            [4:0]  lcd_b,      // B7 to B3
    output logic                   lcd_de,
    output logic                   lcd_clk,
    output logic                   lcd_bl,     // the backlight's enable
    inout  wire                    lcd_hs,     // HDMI: CEC, an input
    inout  wire                    lcd_vs,     // HDMI: hot plug detect, an input

    // sprites, on clk_pix
    output logic                   clk_pix,
    output logic                   rst_pix_n,
    output logic            [10:0] pix_x,      // the pixel, blanking too
    output logic            [ 9:0] pix_y,
    output rgb_t                   tile,       // its tile's colour
    input  rgb_t                   pix,        // the colour to show

    // the blitter, on clk_pix: the glyph RAM's port B in the blanking
    input  glyph_acc_t             blt_acc,
    output logic                   blt_free,   // the port is the blitter's
    output glyph_row_t             blt_rdata   // the clock after a read
);

  localparam bit HDMI = (VIDEO_OUT == VIDEO_HDMI);

  if ((VIDEO_OUT != VIDEO_HDMI) && (VIDEO_OUT != VIDEO_LCD)) begin : g_bad_out
    $error("video: VIDEO_OUT = %0d; VIDEO_HDMI or VIDEO_LCD", VIDEO_OUT);
  end

  // HDMI: 1280x720p60 (CEA-861), the timing of hdmi_pkg
  localparam video_mode_e HDMI_MODE = MODE_1280X720_CEA;
  localparam vmode_t T = vmode(HDMI_MODE);

  localparam int HACT = HDMI ? int'(T.h.active) : LCD_HACT;
  localparam int HFP = HDMI ? int'(T.h.front) : LCD_HFP;
  localparam int HSYNC = HDMI ? int'(T.h.sync) : LCD_HSYNC;
  localparam int HTOT = HDMI ? int'(T.h.total) : LCD_HACT + LCD_HFP + LCD_HSYNC + LCD_HBP;
  localparam int VACT = HDMI ? int'(T.v.active) : LCD_VACT;
  localparam int VFP = HDMI ? int'(T.v.front) : LCD_VFP;
  localparam int VSYNC = HDMI ? int'(T.v.sync) : LCD_VSYNC;
  localparam int VTOT = HDMI ? int'(T.v.total) : LCD_VACT + LCD_VFP + LCD_VSYNC + LCD_VBP;
  localparam bit HPOL = HDMI ? T.h.pol : LCD_SYNC_POL;  // 1: a sync pulse is high
  localparam bit VPOL = HDMI ? T.v.pol : LCD_SYNC_POL;
  localparam int COLS = HACT / CELL_W;
  localparam int ROWS = VACT / CELL_H;

  typedef logic [10:0] hcnt_t;
  typedef logic [9:0] vcnt_t;

  //--------------------------------------------------------
  // the frame buffer, port A: the fabric, on clk
  //--------------------------------------------------------
  logic              is_glyph;
  cell_addr_t        cell_a;
  glyph_addr_t       glyph_a;
  logic              wr;
  logic        [1:0] cell_we;  // byte 0: the glyph; byte 1: the colours
  logic              glyph_we;
  logic              rd_q;  // a read: its data now
  logic              rd_glyph;  // ... from the glyph RAM

  assign is_glyph = bus.addr[16];
  assign cell_a   = bus.addr[CELL_AW+1:2];
  assign glyph_a  = bus.addr[GLYPH_AW+1:2];
  assign wr       = bus.vld & (|bus.we);
  assign cell_we  = (wr & ~is_glyph) ? bus.we[1:0] : 2'b00;
  assign glyph_we = wr & is_glyph & bus.we[0];

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _bus
    if (bus.arst_n == 1'b0) begin
      rd_q     <= 1'b0;
      rd_glyph <= 1'b0;
    end
    else begin
      rd_q     <= bus.vld & ~wr & ~bus.rdy;
      rd_glyph <= is_glyph;
    end
  end : _bus

  logic [7:0] cell_qa  [2];  // port A read data: the glyph, the colours
  logic [7:0] glyph_qa;

  assign bus.rdy  = wr | rd_q;
  assign bus.rdat = rd_glyph ? {24'd0, glyph_qa} : {16'd0, cell_qa[1], cell_qa[0]};

  //--------------------------------------------------------
  // the screen: timing, on clk_pix
  //--------------------------------------------------------
  hcnt_t      hcnt;
  vcnt_t      vcnt;
  cell_addr_t row_base;  // the first cell of the text row
  logic       frame_tgl;  // toggles at each frame's vertical blank

  always_ff @(negedge rst_pix_n or posedge clk_pix) begin : _timing
    if (rst_pix_n == 1'b0) begin
      hcnt      <= '0;
      vcnt      <= '0;
      row_base  <= '0;
      frame_tgl <= 1'b0;
    end
    else begin
      if (hcnt == hcnt_t'(HTOT - 1)) begin
        hcnt <= '0;
        if (vcnt == vcnt_t'(VTOT - 1)) begin
          vcnt     <= '0;
          row_base <= '0;
        end
        else begin
          vcnt <= vcnt + vcnt_t'(1);
          if (vcnt[3:0] == 4'd15) begin
            row_base <= row_base + cell_addr_t'(COLS);
          end
        end
      end
      else begin
        hcnt <= hcnt + hcnt_t'(1);
      end
      if ((hcnt == '0) && (vcnt == vcnt_t'(VACT))) begin
        frame_tgl <= ~frame_tgl;
      end
    end
  end : _timing

  // stage 0: what this pixel needs
  logic act0, hs0, vs0;
  cell_addr_t cell_b;

  assign act0   = (hcnt < hcnt_t'(HACT)) & (vcnt < vcnt_t'(VACT));
  assign hs0    = (hcnt >= hcnt_t'(HACT + HFP)) & (hcnt < hcnt_t'(HACT + HFP + HSYNC));
  assign vs0    = (vcnt >= vcnt_t'(VACT + VFP)) & (vcnt < vcnt_t'(VACT + VFP + VSYNC));
  assign cell_b = row_base + cell_addr_t'(hcnt[10:3]);

  //--------------------------------------------------------
  // the frame buffer RAMs. Port A: clk, the fabric (a write, else a
  // read). Port B: clk_pix, the screen's reads; the glyph RAM's also the
  // blitter's, in the blanking (a write, else a read). Plain always blocks
  // for the glyph RAM: its initial block (the font) writes it too
  //--------------------------------------------------------
  cell_t             cell_qb;  // stage 1: the cell
  glyph_addr_t       glyph_b;
  logic              blt_wr;  // the blitter writes port B
  (* checkrtl_data *)
  logic        [7:0] glyph_qb;  // stage 2: its glyph row

  for (genvar i = 0; i < 2; i++) begin : g_cell_ram
    logic [7:0] mem[2**CELL_AW];
    logic [7:0] qa, qb;

    always_ff @(posedge bus.clk) begin : _port_a
      if (cell_we[i] == 1'b1) begin
        mem[cell_a] <= bus.wdat[i*8+:8];
      end
      else begin
        qa <= mem[cell_a];
      end
    end : _port_a

    always_ff @(posedge clk_pix) begin : _port_b
      qb <= mem[cell_b];
    end : _port_b

    assign cell_qa[i] = qa;
  end : g_cell_ram

  assign cell_qb = {g_cell_ram[1].qb, g_cell_ram[0].qb};

  logic [7:0] glyph_mem[2**GLYPH_AW];

  initial begin
    `include "font.INIT.vh"
  end

  always @(posedge bus.clk) begin : _glyph_a
    if (glyph_we == 1'b1) begin
      glyph_mem[glyph_a] <= bus.wdat[7:0];
    end
    else begin
      glyph_qa <= glyph_mem[glyph_a];
    end
  end : _glyph_a

  always @(posedge clk_pix) begin : _glyph_b
    if (blt_wr == 1'b1) begin
      glyph_mem[glyph_b] <= blt_acc.wdata;
    end
    else begin
      glyph_qb <= glyph_mem[glyph_b];
    end
  end : _glyph_b

  //--------------------------------------------------------
  // the pixel pipeline, on clk_pix
  //--------------------------------------------------------
  logic [1:0] en_s;  // csr.video.ctrl.enable, synchronized
  logic act1, hs1, vs1, act2, hs2, vs2;
  logic [3:0] line1;  // the glyph row
  logic [2:0] px1, px2;  // the pixel in the glyph row
  logic [3:0] fg2, bg2;
  hcnt_t x1;
  vcnt_t y1;
  rgb_t  rgb3;
  logic de3, hs3, vs3;
  rgb_t colour;

  // the glyph RAM's port B: the screen's while stage 1 holds a pixel of
  // the picture, else the blitter's
  assign blt_free  = ~act1;
  assign blt_wr    = blt_free & blt_acc.req & blt_acc.we;
  assign glyph_b   = (blt_free == 1'b1) ? blt_acc.addr : {cell_qb.glyph, line1};
  assign blt_rdata = glyph_qb;
  assign colour    = PALETTE[glyph_qb[3'd7-px2] ? fg2 : bg2];
  assign tile      = colour;

  always_ff @(negedge rst_pix_n or posedge clk_pix) begin : _pipe
    if (rst_pix_n == 1'b0) begin
      en_s  <= '0;
      act1  <= 1'b0;
      hs1   <= 1'b0;
      vs1   <= 1'b0;
      line1 <= '0;
      px1   <= '0;
      x1    <= '0;
      y1    <= '0;
      pix_x <= '0;
      pix_y <= '0;
      act2  <= 1'b0;
      hs2   <= 1'b0;
      vs2   <= 1'b0;
      px2   <= '0;
      fg2   <= '0;
      bg2   <= '0;
      rgb3  <= '0;
      de3   <= 1'b0;
      hs3   <= 1'b0;
      vs3   <= 1'b0;
    end
    else begin
      en_s  <= {en_s[0], from_csr.video.ctrl.enable.value};
      // stage 1: the cell comes from its RAM
      act1  <= act0;
      hs1   <= hs0;
      vs1   <= vs0;
      line1 <= vcnt[3:0];
      px1   <= hcnt[2:0];
      x1    <= hcnt;
      y1    <= vcnt;
      // stage 2: the glyph row comes from its RAM
      act2  <= act1;
      hs2   <= hs1;
      vs2   <= vs1;
      px2   <= px1;
      pix_x <= x1;
      pix_y <= y1;
      fg2   <= cell_qb.fg;
      bg2   <= cell_qb.bg;
      // stage 3: the pixel's colour
      rgb3  <= (act2 & en_s[1]) ? pix : '0;
      de3   <= act2;
      hs3   <= hs2;
      vs3   <= vs2;
    end
  end : _pipe

  //--------------------------------------------------------
  // the outputs
  //--------------------------------------------------------
  logic cec_pad, hpd_pad;  // pins 25, 26 as inputs (HDMI CEC, HPD)

  if (HDMI == 1'b1) begin : g_hdmi
    logic clk_ser;  // 5x clk_pix, for the serializers
    color_t col[3];  // blue, green, red
    logic [1:0] ctl[3];  // the control bits in the blanking: the syncs on blue
    tmds_t enc[3];

    // the clocks and the reset of the pixel domain (the HDMI labs' PLL)
    fpga_hdmi_pll #(
        .MODE (HDMI_MODE)
    ) u_pll (
        .clk_27  (clk_27),
        .srst_n  (rst_pix_n),
        .clk_ser (clk_ser),
        .clk_pix (clk_pix)
    );

    assign col[0] = rgb3.b;
    assign col[1] = rgb3.g;
    assign col[2] = rgb3.r;
    assign ctl[0] = {vs3 ^ ~VPOL, hs3 ^ ~HPOL};
    assign ctl[1] = 2'b00;
    assign ctl[2] = 2'b00;

    logic blank3;  // the blanking: no data enable

    assign blank3 = ~de3;

    for (genvar i = 0; i < 3; i++) begin : g_ch
      logic sdat;

      hdmi_tmds_enc u_tmds (
          .clk    (clk_pix),
          .srst_n (rst_pix_n),
          .blank  (blank3),
          .ctl    (ctl[i]),
          .dat    (col[i]),
          .tmds   (enc[i])
      );

      fpga_oser10 u_oser (
          .srst_n  (rst_pix_n),
          .clk_pix (clk_pix),
          .clk_ser (clk_ser),
          .d       (enc[i]),
          .q       (sdat)
      );

      fpga_olvds u_olvds (
          .i  (sdat),
          .o  (vid_p[i+1]),
          .ob (vid_n[i+1])
      );
    end : g_ch

    // the TMDS clock: five ones, five zeros a pixel
    logic sclk;

    fpga_oser10 u_oser_clk (
        .srst_n  (rst_pix_n),
        .clk_pix (clk_pix),
        .clk_ser (clk_ser),
        .d       (10'b00000_11111),
        .q       (sclk)
    );

    fpga_olvds u_olvds_clk (
        .i  (sclk),
        .o  (vid_p[0]),
        .ob (vid_n[0])
    );

    // the LCD pins: idle; pins 25, 26 inputs (CEC, HPD)
    assign lcd_r_lo = '0;
    assign lcd_g7   = 1'b0;
    assign lcd_b    = '0;
    assign lcd_de   = 1'b0;
    assign lcd_bl   = 1'b0;

    fpga_iobuf u_cec (
        .i   (1'b0),
        .o   (cec_pad),
        .hiz (1'b1),
        .pad (lcd_hs)
    );

    fpga_iobuf u_hpd (
        .i   (1'b0),
        .o   (hpd_pad),
        .hiz (1'b1),
        .pad (lcd_vs)
    );

    fpga_oddr u_lcd_clk (
        .clk (clk_pix),
        .d   (2'b00),
        .q   (lcd_clk)
    );
  end : g_hdmi

  else begin : g_lcd
    // the pixel clock and the reset of its domain
    logic pll_rst;  // the system reset, active high

    assign pll_rst = ~bus.arst_n;

    fpga_pll #(
        .MULT (5),
        .DIV  (4)
    ) u_pll (
        .clk_27    (clk_27),
        .force_rst (pll_rst),
        .srst_n    (rst_pix_n),
        .clk       (clk_pix)
    );

    // RGB565 from the top bits, each pin from its own flop
    logic hs_pin, vs_pin;  // the syncs, to their IOBUFs

    always_ff @(negedge rst_pix_n or posedge clk_pix) begin : _pins
      if (rst_pix_n == 1'b0) begin
        vid_p    <= '0;
        vid_n    <= '0;
        lcd_r_lo <= '0;
        lcd_g7   <= 1'b0;
        lcd_b    <= '0;
        lcd_de   <= 1'b0;
        hs_pin   <= ~HPOL;
        vs_pin   <= ~VPOL;
      end
      else begin
        vid_p    <= {rgb3.r[6], rgb3.g[2], rgb3.g[4], rgb3.g[6]};
        vid_n    <= {rgb3.r[5], rgb3.r[7], rgb3.g[3], rgb3.g[5]};
        lcd_r_lo <= rgb3.r[4:3];
        lcd_g7   <= rgb3.g[7];
        lcd_b    <= rgb3.b[7:3];
        lcd_de   <= de3;
        hs_pin   <= hs3 ^ ~HPOL;
        vs_pin   <= vs3 ^ ~VPOL;
      end
    end : _pins

    fpga_iobuf u_hs (
        .i   (hs_pin),
        .o   (cec_pad),
        .hiz (1'b0),
        .pad (lcd_hs)
    );

    fpga_iobuf u_vs (
        .i   (vs_pin),
        .o   (hpd_pad),
        .hiz (1'b0),
        .pad (lcd_vs)
    );

    // not used: the low colour bits (RGB565)
    logic [7:0] NC_rgb_lo;

    assign NC_rgb_lo = {rgb3.r[2:0], rgb3.g[1:0], rgb3.b[2:0]};

    // the panel takes the data on the clock's falling edge
    fpga_oddr u_lcd_clk (
        .clk (clk_pix),
        .d   (2'b01),
        .q   (lcd_clk)
    );

    always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _bl
      if (bus.arst_n == 1'b0) begin
        lcd_bl <= 1'b0;
      end
      else begin
        lcd_bl <= from_csr.video.ctrl.backlight.value;
      end
    end : _bl
  end : g_lcd

  //--------------------------------------------------------
  // the CSR, on clk: the frame counter and HPD come over from clk_pix
  // and the pin
  //--------------------------------------------------------
  logic [ 2:0] frame_s;  // frame_tgl: two flops, and one for its edge
  logic [31:0] frame_cnt;
  logic [ 1:0] hpd_s;

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _csr
    if (bus.arst_n == 1'b0) begin
      frame_s   <= '0;
      frame_cnt <= '0;
      hpd_s     <= '0;
    end
    else begin
      frame_s <= {frame_s[1:0], frame_tgl};
      if (frame_s[2] != frame_s[1]) begin
        frame_cnt <= frame_cnt + 32'd1;
      end
      hpd_s <= {hpd_s[0], hpd_pad & HDMI};
    end
  end : _csr

  logic NC_cec;  // HDMI CEC: not used

  assign NC_cec = cec_pad;

  always_comb begin : _to_csr
    to_csr.info.cols.next   = 8'(COLS);
    to_csr.info.rows.next   = 8'(ROWS);
    to_csr.info.hdmi.next   = HDMI;
    to_csr.frame.count.next = frame_cnt;
    to_csr.status.hpd.next  = hpd_s[1];
  end : _to_csr

endmodule : video_blit

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// Based on:    TetriSaraj hdmi_wrapper.sv (Chili.CHIPS, 2022)
// -----------------------------------------------------------------------------
