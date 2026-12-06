// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The fake frame buffer (fake_frame_buffer.sv): its default geometry and
//   the widths of its bus, for the IP and for every writer (a HW FSM now,
//   a CSR or bus adapter for the CPU later).
//
//   Default geometry, 1280x720: 40x30 tiles of 32x24 pixels, 16 characters,
//   RGB444. The bus is one word per access, word addresses, two regions:
//
//     region   address bits                    word
//     map      {1'b0, reserved, row, col}      character ID in the low bits
//     charset  {1'b1, reserved, id, py, px}    RGB444 in the low 12 bits
//
//   Each field is as wide as its count needs (40 columns: 6 bits), so an
//   address is the fields side by side: no multiply, for the IP or for a
//   CPU. Reserved bits are 0. Default widths: 15-bit address, 12-bit word;
//   map 0x0000..0x07FF, charset 0x4000..0x7FFF.
//==========================================================================

package ffb_pkg;

  //--------------------------------------
  // Default geometry: 1280x720
  //--------------------------------------
  localparam int FFB_COLS    = 40;  // tiles per row
  localparam int FFB_ROWS    = 30;  // tile rows
  localparam int FFB_TILE_W  = 32;  // pixels per tile, across: a power of 2
  localparam int FFB_TILE_H  = 24;  // lines per tile
  localparam int FFB_N_CHARS = 16;  // characters: a power of 2
  localparam int FFB_COLOR_W = 4;   // bits per colour: RGB444

  //--------------------------------------
  // Widths
  //--------------------------------------
  // bits to count 0..n-1 (at least 1)
  function automatic int ffb_bits(int n);
    return (n > 1) ? $clog2(n) : 1;
  endfunction : ffb_bits

  // map region: {row, col}
  function automatic int ffb_map_aw(int cols, int rows);
    return ffb_bits(rows) + ffb_bits(cols);
  endfunction : ffb_map_aw

  // charset region: {id, py, px}
  function automatic int ffb_cs_aw(int n_chars, int tile_w, int tile_h);
    return ffb_bits(n_chars) + ffb_bits(tile_h) + ffb_bits(tile_w);
  endfunction : ffb_cs_aw

  // bus address: the region bit, then the wider region
  function automatic int ffb_aw(int cols, int rows, int n_chars, int tile_w, int tile_h);
    int m;
    int c;
    m = ffb_map_aw(cols, rows);
    c = ffb_cs_aw(n_chars, tile_w, tile_h);
    return 1 + ((m > c) ? m : c);
  endfunction : ffb_aw

endpackage : ffb_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: fake frame buffer: a tile frame buffer for HDMI
// -----------------------------------------------------------------------------
