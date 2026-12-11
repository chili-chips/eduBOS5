// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 4, wall clock: what both clock domains share. The time as six
//   decimal digits, the seven segments of a digit, the tile pieces a
//   segment is built from, the colours, and where the clock sits on the
//   screen of the fake frame buffer (40 x 30 tiles of 32 x 24 pixels).
//
//   A digit is 4 x 9 tiles (128 x 216 pixels), a seven-segment digit:
//
//        col 0   1   2   3
//   row 0    HL  HM  HM  HR     segment a
//       1    VT  .   .   VT     f (left), b (right)
//       2    VM  .   .   VM
//       3    VB  .   .   VB
//       4    HL  HM  HM  HR     g
//       5    VT  .   .   VT     e (left), c (right)
//       6    VM  .   .   VM
//       7    VB  .   .   VB
//       8    HL  HM  HM  HR     d
//
//   Each tile shows one piece of one segment: 7 pieces (HL, HM, HR: a
//   horizontal bar's left end, middle, right end; VT, VM, VB: a vertical
//   bar's top, middle, bottom; DOT: half a colon). A character ID is
//   {unlit, piece}: 1..7 a lit piece, 9..15 the same piece unlit (dim, as
//   on a real LED display), 0 and 8 blank. 16 characters, all used.
//==========================================================================

package clock_pkg;

  //--------------------------------------
  // The time: six decimal digits (BCD), HH:MM:SS
  //--------------------------------------
  typedef logic [3:0] bcd_t;

  typedef struct packed {
    bcd_t h10;  // [23:20] hours, tens
    bcd_t h1;   // [19:16] hours, ones
    bcd_t m10;  // [15:12] minutes
    bcd_t m1;   // [11:8]
    bcd_t s10;  // [7:4]  seconds
    bcd_t s1;   // [3:0]
  } hms_t;

  localparam int SEC_PER_DAY  = 86_400;
  localparam int SEC_PER_HOUR = 3_600;
  localparam int SEC_PER_MIN  = 60;

  //--------------------------------------
  // Seven segments: bit 0 is a, bit 6 is g
  //
  //      aaa
  //     f   b
  //      ggg
  //     e   c
  //      ddd
  //--------------------------------------
  typedef logic [6:0] seg7_t;

  localparam int SEG_A = 0;
  localparam int SEG_B = 1;
  localparam int SEG_C = 2;
  localparam int SEG_D = 3;
  localparam int SEG_E = 4;
  localparam int SEG_F = 5;
  localparam int SEG_G = 6;

  // the segments that light for a digit (10..15: none)
  function automatic seg7_t seg7(bcd_t d);
    seg7_t s;
    unique case (d)
      4'd0:    s = 7'b011_1111;  // a b c d e f
      4'd1:    s = 7'b000_0110;  // b c
      4'd2:    s = 7'b101_1011;  // a b d e g
      4'd3:    s = 7'b100_1111;  // a b c d g
      4'd4:    s = 7'b110_0110;  // b c f g
      4'd5:    s = 7'b110_1101;  // a c d f g
      4'd6:    s = 7'b111_1101;  // a c d e f g
      4'd7:    s = 7'b000_0111;  // a b c
      4'd8:    s = 7'b111_1111;  // all
      4'd9:    s = 7'b110_1111;  // a b c d f g
      default: s = 7'b000_0000;
    endcase
    return s;
  endfunction : seg7

  //--------------------------------------
  // The pieces and the character IDs
  //--------------------------------------
  typedef enum logic [2:0] {
    P_NONE = 3'd0,  // blank
    P_HL   = 3'd1,  // horizontal bar: left end
    P_HM   = 3'd2,  //                 middle
    P_HR   = 3'd3,  //                 right end
    P_VT   = 3'd4,  // vertical bar:   top end
    P_VM   = 3'd5,  //                 middle
    P_VB   = 3'd6,  //                 bottom end
    P_DOT  = 3'd7   // one dot of the colon
  } piece_e;

  typedef logic [3:0] char_id_t;  // {unlit, piece}

  function automatic char_id_t char_id(piece_e p, logic lit);
    return (p == P_NONE) ? 4'd0 : {~lit, p};
  endfunction : char_id

  //--------------------------------------
  // Colours, RGB444: a piece's pixel is LIT or UNLIT, any other black (0).
  // Lit and unlit differ in brightness, not only in hue
  //--------------------------------------
  localparam logic [11:0] RGB_LIT       = 12'hF50;  // hot orange
  localparam logic [11:0] RGB_UNLIT     = 12'h310;  // the same, very dim

  //--------------------------------------
  // The screen: the clock is 33 x 9 tiles, its top left tile at
  // (CLOCK_COL0, CLOCK_ROW0). Across: HH:MM:SS, a digit 4 tiles, the
  // colons 1, a blank tile between any two
  //
  //   col 0..3 H  5..8 H  10 :  12..15 M  17..20 M  22 :  24..27 S  29..32 S
  //--------------------------------------
  localparam int          CLOCK_COLS    = 33;
  localparam int          CLOCK_ROWS    = 9;
  localparam int          CLOCK_COL0    = 3;        // (40 - 33) / 2, rounded down
  localparam int          CLOCK_ROW0    = 10;       // (30 - 9) / 2, rounded down
  localparam int          COLON_ROW_TOP = 2;        // the colon's two dots
  localparam int          COLON_ROW_BOT = 6;

endpackage : clock_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: wall clock: the RTC's time in big digits on HDMI
// -----------------------------------------------------------------------------
