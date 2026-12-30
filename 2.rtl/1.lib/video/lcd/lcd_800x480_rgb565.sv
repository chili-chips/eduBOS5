// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The Tang Nano 20K's 5" RGB LCD, 800x480, RGB565, data-enable mode:
//   its pixel clock and its pins. eduSOC's video (video.sv) makes the
//   picture, the syncs and DE on clk_pix; this block takes them to the
//   panel. The timing is video_pkg's (LCD_*).
//
//   Clocks:
//    - clk_pix: fpga_pll, 27 MHz x 5 / 4 = 33.75 MHz, 60.9 Hz frames
//    - clk: the system clock, for the backlight enable only
//
//   Pins:
//    - RGB565: the top bits of each colour. R5-R7 and G2-G6 go out on
//      pins 33-40 (vid_p, vid_n), the HDMI pins, so a build has one or
//      the other
//    - the syncs (low in the pulse) through IOBUFs: the HDMI build has
//      CEC and hot plug detect on the same pins
//    - DE, and the clock through an ODDR: the panel samples on its
//      falling edge
//    - the backlight enable, from csr.video.ctrl.backlight
//   Each data pin comes from its own flop.
//==========================================================================

module lcd_800x480_rgb565
  import video_pkg::*;
(
    input  logic        clk_27,     // the oscillator, for the PLL
    input  logic        clk,        // the system clock
    input  logic        arst_n,     // the system reset
    input  logic        backlight,  // the backlight's enable, on clk

    output logic        clk_pix,    // the pixel clock, 33.75 MHz
    output logic        rst_pix_n,  // its reset

    // the pixel, on clk_pix
    input  rgb_t        rgb,
    input  logic        de,
    input  logic        hs,         // the syncs: 1 in the pulse
    input  logic        vs,

    // the pins: (vid_p, vid_n) = ({R6, G2, G4, G6}, {R5, R7, G3, G5})
    output logic  [3:0] vid_p,
    output logic  [3:0] vid_n,
    output logic  [1:0] lcd_r_lo,   // R4, R3
    output logic        lcd_g7,
    output logic  [4:0] lcd_b,      // B7 to B3
    output logic        lcd_de,
    output logic        lcd_clk,
    output logic        lcd_bl,     // the backlight's enable
    inout  wire         lcd_hs,
    inout  wire         lcd_vs
);

  //--------------------------------------------------------
  // the pixel clock and the reset of its domain
  //--------------------------------------------------------
  logic pll_rst;  // the system reset, active high

  assign pll_rst = ~arst_n;

  fpga_pll #(
      .MULT (5),
      .DIV  (4)
  ) u_pll (
      .clk_27    (clk_27),
      .force_rst (pll_rst),
      .srst_n    (rst_pix_n),
      .clk       (clk_pix)
  );

  //--------------------------------------------------------
  // RGB565 from the top bits, each pin from its own flop
  //--------------------------------------------------------
  logic hs_pin, vs_pin;  // the syncs, to their IOBUFs

  always_ff @(negedge rst_pix_n or posedge clk_pix) begin : _pins
    if (rst_pix_n == 1'b0) begin
      vid_p    <= '0;
      vid_n    <= '0;
      lcd_r_lo <= '0;
      lcd_g7   <= 1'b0;
      lcd_b    <= '0;
      lcd_de   <= 1'b0;
      hs_pin   <= ~LCD_SYNC_POL;
      vs_pin   <= ~LCD_SYNC_POL;
    end
    else begin
      vid_p    <= {rgb.r[6], rgb.g[2], rgb.g[4], rgb.g[6]};
      vid_n    <= {rgb.r[5], rgb.r[7], rgb.g[3], rgb.g[5]};
      lcd_r_lo <= rgb.r[4:3];
      lcd_g7   <= rgb.g[7];
      lcd_b    <= rgb.b[7:3];
      lcd_de   <= de;
      hs_pin   <= hs ^ ~LCD_SYNC_POL;
      vs_pin   <= vs ^ ~LCD_SYNC_POL;
    end
  end : _pins

  // not used: the low colour bits (RGB565), the sync pads read back
  logic [7:0] NC_rgb_lo;
  logic       NC_hs_pad, NC_vs_pad;

  assign NC_rgb_lo = {rgb.r[2:0], rgb.g[1:0], rgb.b[2:0]};

  fpga_iobuf u_hs (
      .i   (hs_pin),
      .o   (NC_hs_pad),
      .hiz (1'b0),
      .pad (lcd_hs)
  );

  fpga_iobuf u_vs (
      .i   (vs_pin),
      .o   (NC_vs_pad),
      .hiz (1'b0),
      .pad (lcd_vs)
  );

  // the panel takes the data on the clock's falling edge
  fpga_oddr u_lcd_clk (
      .clk (clk_pix),
      .d   (2'b01),
      .q   (lcd_clk)
  );

  //--------------------------------------------------------
  // the backlight, on clk
  //--------------------------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _bl
    if (arst_n == 1'b0) begin
      lcd_bl <= 1'b0;
    end
    else begin
      lcd_bl <= backlight;
    end
  end : _bl

endmodule : lcd_800x480_rgb565

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
