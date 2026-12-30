// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 1: one sprite. Its size, its registers and its bus map,
//   for the sprite engine and for every writer (a HW FSM now, the CPU
//   later).
//
//   A sprite is a 64x64 picture. Each pixel is a colour index, 4 bits:
//   0 is transparent, 1..15 pick a colour of the sprite's palette, in
//   RGB444. The registers follow the C64's VIC-II: a position, an on/off.
//
//   The bus is one 12-bit word per access, word addresses:
//
//     address          what                  word
//     0x0000           X                     left edge, 12 bits
//     0x0001           Y                     top edge, 12 bits
//     0x0002           CTRL                  bit 0: on
//     0x0010..0x001F   palette 0..15         RGB444; entry 0 is unused
//     0x1000..0x1FFF   image {py, px}        colour index, low 4 bits
//
//   X and Y are two's complement: -10 puts the sprite 10 pixels off the
//   left edge, and only its right part shows.
//==========================================================================

package spr_pkg;

  import hdmi_pkg::*;

  //--------------------------------------
  // The sprite
  //--------------------------------------
  localparam int SPR_W        = 64;             // pixels across: a power of 2
  localparam int SPR_H        = 64;             // lines: a power of 2
  localparam int SPR_PX_W     = $clog2(SPR_W);
  localparam int SPR_PY_W     = $clog2(SPR_H);
  localparam int SPR_N_COLORS = 16;             // index 0 is transparent

  typedef logic [3:0] cidx_t;  // a colour index

  typedef logic [11:0] rgb444_t;  // a palette colour: R, G, B, 4 bits each

  localparam cidx_t TRANSPARENT = 4'd0;

  // the registers
  typedef struct packed {
    pos_t x;   // [24:13] left edge, two's complement
    pos_t y;   // [12:1] top edge, two's complement
    logic on;  // [0]    1: shown
  } spr_regs_t;

  //--------------------------------------
  // The bus
  //--------------------------------------
  localparam int SPR_AW = 13;  // word address bits
  localparam int SPR_DW = 12;  // word bits: a position or a colour

  typedef logic [SPR_AW-1:0] spr_addr_t;

  typedef logic [SPR_DW-1:0] spr_data_t;

  typedef enum logic [1:0] {
    REG_X    = 2'd0,
    REG_Y    = 2'd1,
    REG_CTRL = 2'd2
  } spr_reg_e;

  localparam spr_addr_t PAL_BASE = 13'h0010;
  localparam spr_addr_t IMG_BASE = 13'h1000;

  function automatic spr_addr_t reg_addr(spr_reg_e r);
    return spr_addr_t'(r);
  endfunction : reg_addr

  function automatic spr_addr_t pal_addr(cidx_t i);
    return PAL_BASE | spr_addr_t'(i);
  endfunction : pal_addr

  function automatic spr_addr_t img_addr(logic [SPR_PY_W-1:0] py, logic [SPR_PX_W-1:0] px);
    return IMG_BASE | spr_addr_t'({py, px});
  endfunction : img_addr

  //--------------------------------------
  // RGB444 to the backend's 8 bits a colour: the 4 bits twice, so
  // 4'hF is 8'hFF
  //--------------------------------------
  function automatic pix_t to_pix(rgb444_t c);
    pix_t p;
    p.r = {c[11:8], c[11:8]};
    p.g = {c[7:4], c[7:4]};
    p.b = {c[3:0], c[3:0]};
    return p;
  endfunction : to_pix

endpackage : spr_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
