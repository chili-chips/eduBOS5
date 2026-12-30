// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 4: the sprites on eduSOC. Part 3's sizes, registers and
//   bus map; STATUS and BGKEY move into the control registers (spr.rdl),
//   and a line buffer entry also holds its sprite's number, for the
//   collisions.
//
//   A sprite is a 64x64 image, a colour index per pixel, 4 bits: 0 is
//   transparent, 1..15 pick a colour of a palette, in RGB444. The sprites
//   share 8 images and 4 palettes: each sprite picks one of each.
//
//   The engine's bus is one 12-bit word per access, word addresses:
//
//     address          what                  word
//     0x0000..0x007F   sprite n, {n, r}      r = 0 X, 1 Y, 2 CTRL, 3 ATTR
//     0x0080..0x0087   the control registers (spr_soc, spr.rdl), 32 bits
//     0x0100..0x013F   palettes {p, i}       RGB444; entry 0 is unused
//     0x8000..0xFFFF   images {m, py, px}    colour index, low 4 bits
//
//   The CPU sees word w at byte 0x6000_0000 + 4 w.
//
//   X and Y are two's complement. CTRL says what: bit 0 on, bits 3:1 the
//   image, bits 5:4 the palette. Animation is one CTRL write. ATTR says
//   how: bit 0 mirror left-right, bit 1 mirror up-down, bits 3:2 the
//   stretch across, bits 5:4 the stretch down (0 x1, 1 x2, 2 and 3 x4),
//   bit 6 behind the tiles: then the sprite shows only where the tile's
//   pixel is BGKEY.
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
  localparam int SPR_N_IMGS   = 8;              // images, shared
  localparam int SPR_N_PALS   = 4;              // palettes, shared
  localparam int SPR_DX_W     = SPR_PX_W + 2;   // a pixel across a x4 sprite: 0..255

  typedef logic [SPR_N_W-1:0] spr_id_t;  // a sprite's number

  typedef logic [3:0] cidx_t;  // a colour index

  typedef logic [2:0] img_id_t;  // an image's number

  typedef logic [1:0] pal_id_t;  // a palette's number

  typedef logic [1:0] scale_t;  // a stretch: 0 x1, 1 x2, 2 and 3 x4

  typedef logic [11:0] rgb444_t;  // a palette colour: R, G, B, 4 bits each

  localparam cidx_t TRANSPARENT = 4'd0;

  // CTRL, one per sprite: what it shows
  typedef struct packed {
    pal_id_t pal;  // [5:4] its palette
    img_id_t img;  // [3:1] its image
    logic    on;   // [0]   1: shown
  } spr_ctrl_t;

  // a sprite's look: CTRL without on
  typedef struct packed {
    pal_id_t pal;  // [4:3]
    img_id_t img;  // [2:0]
  } look_t;

  // ATTR, one per sprite: how it shows
  typedef struct packed {
    logic   behind;  // [6]   1: behind the tiles
    scale_t ys;      // [5:4] stretch down
    scale_t xs;      // [3:2] stretch across
    logic   vflip;   // [1]   mirror up-down
    logic   hflip;   // [0]   mirror left-right
  } spr_attr_t;

  // a line buffer entry: whose pixel, behind or not, a palette, a colour
  // index; index 0 is a hole
  typedef struct packed {
    spr_id_t id;      // [11:7]
    logic    behind;  // [6]
    pal_id_t pal;     // [5:4]
    cidx_t   idx;     // [3:0]
  } lb_pix_t;

  // two sprites that touched: a's pixel landed on b's
  typedef struct packed {
    logic    vld;  // [10]
    spr_id_t a;    // [9:5]  the one in front
    spr_id_t b;    // [4:0]
  } pair_t;

  // a stretch as a shift: x1 0, x2 1, x4 2
  function automatic logic [1:0] scale_sh(scale_t s);
    return (s[1] == 1'b1) ? 2'd2 : {1'b0, s[0]};
  endfunction : scale_sh

  //--------------------------------------
  // The bus
  //--------------------------------------
  localparam int SPR_AW = 16;  // word address bits
  localparam int SPR_DW = 12;  // word bits: a position or a colour

  typedef logic [SPR_AW-1:0] spr_addr_t;

  typedef logic [SPR_DW-1:0] spr_data_t;

  typedef enum logic [1:0] {
    REG_X    = 2'd0,
    REG_Y    = 2'd1,
    REG_CTRL = 2'd2,
    REG_ATTR = 2'd3
  } spr_reg_e;

  localparam spr_addr_t CSR_BASE = 16'h0080;  // 8 words: spr.rdl's registers
  localparam spr_addr_t PAL_BASE = 16'h0100;
  localparam spr_addr_t IMG_BASE = 16'h8000;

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

  // a word address of the control registers
  function automatic logic is_csr(spr_addr_t a);
    return ((a & ~spr_addr_t'(16'h0007)) == CSR_BASE);
  endfunction : is_csr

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
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
