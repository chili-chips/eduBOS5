// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 6: the Copper and the blitter, beside part 4's engine
//   (spr_pkg). The page's map grows by two:
//
//     address          what
//     0x0080..0x008F   the control registers (spr6.rdl): part 4's eight,
//                      then the Copper's and the blitter's
//     0x0400..0x04FF   the Copper's list, 256 entries, write only
//
//   A Copper entry is one 32-bit word: at a line, write a value to one of
//   the engine's words. The list runs in order, each frame from entry 0.
//
//   The blitter makes one glyph of the eduSOC screen, 16 rows of 8
//   pixels, from three: the shape (A, and A' to its left) and the
//   background (B). Per row: shape = ({A', A} >> shift), then a truth
//   table (the minterm, lf) of the shape bit and the B bit gives D's bit.
//==========================================================================

package cb_pkg;

  import spr_pkg::*;
  import video_pkg::*;

  //--------------------------------------
  // The page
  //--------------------------------------
  localparam spr_addr_t LIST_BASE = 16'h0400;

  // a word address of the control registers: 16 words from CSR_BASE
  function automatic logic is_csr6(spr_addr_t a);
    return ((a & ~spr_addr_t'(16'h000F)) == CSR_BASE);
  endfunction : is_csr6

  // a word address of the Copper's list
  function automatic logic is_list(spr_addr_t a);
    return ((a & ~spr_addr_t'(16'h00FF)) == LIST_BASE);
  endfunction : is_list

  //--------------------------------------
  // The Copper
  //--------------------------------------
  localparam int COP_N = 256;  // list entries

  typedef logic [$clog2(COP_N)-1:0] cop_idx_t;  // an entry's number

  typedef logic [9:0] cop_line_t;  // a line, 0..749

  typedef logic [8:0] cop_dest_t;  // the engine's words 0x000..0x1FF

  // one entry: at line, write value to dest; bit 31 of the word is not
  // used. A line past the frame (1023) never comes: the list's end
  typedef struct packed {
    cop_line_t line;   // [30:21]
    cop_dest_t dest;   // [20:12] sprites 0x000..0x07F, palettes 0x100..0x13F
    spr_data_t value;  // [11:0]
  } cop_entry_t;

  //--------------------------------------
  // The blitter
  //--------------------------------------
  typedef logic [7:0] glyph_id_t;  // one of the 256 glyphs

  typedef logic [7:0] glyph_row_t;  // 8 pixels, bit 7 the leftmost

  typedef logic [3:0] row_t;  // a glyph's row, 0..15

  typedef logic signed [4:0] vofs_t;  // rows down, -16..15

  typedef logic [3:0] lf_t;  // the minterm: lf[{shape, b}]

  // one blit, as the CPU set it
  typedef struct packed {
    glyph_id_t  a;      // [45:38] the shape, this column
    glyph_id_t  ap;     // [37:30] the shape, the column to the left
    glyph_id_t  b;      // [29:22] the background
    glyph_id_t  d;      // [21:14] the result
    logic [2:0] shift;  // [13:11] pixels to the right
    vofs_t      vofs;   // [10:6] rows down
    logic       a_on;   // [5]    0: A reads as 0
    logic       ap_on;  // [4]    0: A' reads as 0
    lf_t        lf;     // [3:0]
  } blt_job_t;

  // one access to the glyph RAM's second port
  typedef struct packed {
    logic        req;    // [21]   an access, when the port is free
    logic        we;     // [20]   1 write, 0 read
    glyph_addr_t addr;   // [19:8] {glyph, row}
    glyph_row_t  wdata;  // [7:0]
  } glyph_acc_t;

  // the minterm, bit by bit: each D bit from its shape bit and B bit
  function automatic glyph_row_t minterm(lf_t lf, glyph_row_t shape, glyph_row_t b);
    glyph_row_t d;
    for (int i = 0; i < 8; i++) begin
      d[i] = lf[{shape[i], b[i]}];
    end
    return d;
  endfunction : minterm

endpackage : cb_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
