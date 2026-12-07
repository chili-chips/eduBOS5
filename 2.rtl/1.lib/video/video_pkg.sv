// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Video declarations of eduSOC (video.sv): the LCD's timing, the text
//   grid, the 16 colours. HDMI's timing and types are the HDMI labs'
//   (1.labs/02.HDMI123/0.hdmi-core/hdmi_pkg.sv: MODE_1280X720_CEA, 74.25 MHz
//   pixels; 1080p is beyond the GW2AR-18).
//   LCD 800x480, the Tang Nano 20K's 5" RGB565 panel, data-enable mode:
//   33.75 MHz pixels (27 MHz x 5 / 4), 60.9 Hz frames.
//
//   Text and tiles: cells of 8x16 pixels, 160x45 on HDMI, 100x30 on the
//   LCD. A cell names a glyph (256 of them, the glyph RAM) and two of the
//   16 colours (CGA's): its pixels and its background.
//==========================================================================

package video_pkg;

  //--------------------------------------
  // 800x480, the RGB LCD
  //--------------------------------------
  localparam int LCD_HACT     = 800;
  localparam int LCD_HFP      = 40;
  localparam int LCD_HSYNC    = 128;
  localparam int LCD_HBP      = 88;    // 1056
  localparam int LCD_VACT     = 480;
  localparam int LCD_VFP      = 10;
  localparam int LCD_VSYNC    = 2;
  localparam int LCD_VBP      = 33;    // 525
  localparam bit LCD_SYNC_POL = 1'b0;  // sync pulses low

  //--------------------------------------
  // the text grid, the frame buffer
  //--------------------------------------
  localparam int CELL_W       = 8;
  localparam int CELL_H       = 16;
  localparam int CELL_AW      = 13;    // 8192 cells: 160 x 45 fit
  localparam int GLYPH_AW     = 12;    // 256 glyphs x 16 rows

  typedef logic [CELL_AW-1:0] cell_addr_t;
  typedef logic [GLYPH_AW-1:0] glyph_addr_t;

  typedef struct packed {
    logic [3:0] bg;     // [15:12] background colour
    logic [3:0] fg;     // [11:8] the glyph's colour
    logic [7:0] glyph;  // [7:0]
  } cell_t;

  typedef struct packed {
    logic [7:0] r;  // [23:16]
    logic [7:0] g;  // [15:8]
    logic [7:0] b;  // [7:0]
  } rgb_t;

  // the 16 colours of CGA
  localparam rgb_t PALETTE[16] = '{
      24'h000000,  // 0 black
      24'h0000AA,  // 1 blue
      24'h00AA00,  // 2 green
      24'h00AAAA,  // 3 cyan
      24'hAA0000,  // 4 red
      24'hAA00AA,  // 5 magenta
      24'hAA5500,  // 6 brown
      24'hAAAAAA,  // 7 light grey
      24'h555555,  // 8 dark grey
      24'h5555FF,  // 9 light blue
      24'h55FF55,  // 10 light green
      24'h55FFFF,  // 11 light cyan
      24'hFF5555,  // 12 light red
      24'hFF55FF,  // 13 light magenta
      24'hFFFF55,  // 14 yellow
      24'hFFFFFF  // 15 white
  };

endpackage : video_pkg

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
