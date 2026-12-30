// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 2: 32 sprites and a line buffer. Their sizes, their
//   registers and the bus map, for the sprite engine and for every writer
//   (a HW FSM now, the CPU later).
//
//   A sprite is a 64x64 picture, a colour index per pixel, 4 bits: 0 is
//   transparent, 1..15 pick a colour of a palette, in RGB444. The sprites
//   share 4 images and 4 palettes: each sprite picks one of each.
//
//   The bus is one 12-bit word per access, word addresses:
//
//     address          what                  word
//     0x0000..0x007F   sprite n, {n, r}      r = 0 X, 1 Y, 2 CTRL
//     0x0080           STATUS                bit 0: overflow
//     0x0100..0x013F   palettes {p, i}       RGB444; entry 0 is unused
//     0x4000..0x7FFF   images {m, py, px}    colour index, low 4 bits
//
//   X and Y are two's complement: -10 puts the sprite 10 pixels off the
//   left edge, and only its right part shows. CTRL: bit 0 on, bits 2:1
//   the image, bits 4:3 the palette.
//
//   STATUS.overflow is sticky: 1 once a line had more sprites than the
//   engine draws. Write 1 to clear it.
//==========================================================================

package spr_pkg;

  import hdmi_pkg::*;

  //--------------------------------------
  // The sprites
  //--------------------------------------
  localparam int SPR_N        = 32;             // sprites: the map has room for 32
  localparam int SPR_W        = 64;             // pixels across: a power of 2
  localparam int SPR_H        = 64;             // lines: a power of 2
  localparam int SPR_PX_W     = $clog2(SPR_W);
  localparam int SPR_PY_W     = $clog2(SPR_H);
  localparam int SPR_N_W      = $clog2(SPR_N);
  localparam int SPR_N_COLORS = 16;             // per palette; index 0 is transparent
  localparam int SPR_N_IMGS   = 4;              // images, shared
  localparam int SPR_N_PALS   = 4;              // palettes, shared

  typedef logic [SPR_N_W-1:0] spr_id_t;  // a sprite's number

  typedef logic [3:0] cidx_t;  // a colour index

  typedef logic [1:0] img_id_t;  // an image's number

  typedef logic [1:0] pal_id_t;  // a palette's number

  typedef logic [11:0] rgb444_t;  // a palette colour: R, G, B, 4 bits each

  localparam cidx_t TRANSPARENT = 4'd0;

  // CTRL, one per sprite
  typedef struct packed {
    pal_id_t pal;  // [4:3] its palette
    img_id_t img;  // [2:1] its image
    logic    on;   // [0]   1: shown
  } spr_ctrl_t;

  // a sprite's look: CTRL without on
  typedef struct packed {
    pal_id_t pal;  // [3:2]
    img_id_t img;  // [1:0]
  } look_t;

  // a line buffer entry: a palette and a colour index; index 0 is a hole
  typedef struct packed {
    pal_id_t pal;  // [5:4]
    cidx_t   idx;  // [3:0]
  } lb_pix_t;

  //--------------------------------------
  // The bus
  //--------------------------------------
  localparam int SPR_AW = 15;  // word address bits
  localparam int SPR_DW = 12;  // word bits: a position or a colour

  typedef logic [SPR_AW-1:0] spr_addr_t;

  typedef logic [SPR_DW-1:0] spr_data_t;

  typedef enum logic [1:0] {
    REG_X    = 2'd0,
    REG_Y    = 2'd1,
    REG_CTRL = 2'd2
  } spr_reg_e;

  localparam spr_addr_t STATUS_ADDR = 15'h0080;
  localparam spr_addr_t PAL_BASE    = 15'h0100;
  localparam spr_addr_t IMG_BASE    = 15'h4000;

  function automatic spr_addr_t reg_addr(spr_id_t n, spr_reg_e r);
    return spr_addr_t'({n, r});
  endfunction : reg_addr

  function automatic spr_addr_t pal_addr(pal_id_t p, cidx_t i);
    return PAL_BASE | spr_addr_t'({p, i});
  endfunction : pal_addr

  function automatic spr_addr_t img_addr(
      img_id_t                m,
      logic    [SPR_PY_W-1:0] py,
      logic    [SPR_PX_W-1:0] px
  );
    return IMG_BASE | spr_addr_t'({m, py, px});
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
