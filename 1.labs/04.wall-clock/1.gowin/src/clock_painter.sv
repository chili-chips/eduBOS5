// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The painter: a hardware writer for the fake frame buffer (lab 3's
//   0.ffb-core), on the pixel clock. It paints the 16 characters from the
//   pieces ROM, clears the map, then draws the time, HH:MM:SS, in
//   seven-segment digits of 4 x 9 tiles (clock_pkg), each time a new
//   time comes in.
//
//     S_CHARS_W  wait for the blanking
//     S_CHARS    every pixel of every character: its piece's bit from the
//                ROM, in the lit or unlit colour (12288 writes)
//     S_CLEAR_W  wait for the next blanking
//     S_CLEAR    every map entry to character 0, blank (2048 writes)
//     S_IDLE     wait for the blanking, with a new time
//     S_DRAW     the clock's 33 x 9 tiles, row by row (297 writes)
//
//   Every pass starts as the blanking starts (vblank rises), and ends long
//   before it does: 12289 clocks at most, of the 28560 of a blanking at
//   1280x720 RB2 (the IP checks it for MODE). So every write lands in the
//   blanking, and a frame never shows half a time: no tearing.
//
//   The pieces ROM (pieces.INIT.vh, from make-pieces.py): 8 pieces x 32
//   lines, one 32-bit word per line of a piece, bit 31 its left pixel;
//   lines 24..31 are 0. A 1 is the piece, a 0 the black around it.
//==========================================================================

module clock_painter
  import hdmi_pkg::*;
  import ffb_pkg::*;
  import clock_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_RB2,  // the frame buffer's

    localparam int AW = ffb_aw(FFB_COLS, FFB_ROWS, FFB_N_CHARS, FFB_TILE_W, FFB_TILE_H),
    localparam int DW = 3 * FFB_COLOR_W
) (
    input  logic          clk,       // the pixel clock
    input  logic          srst_n,
    input  logic          vblank,    // from the frame buffer: write now

    input  hms_t          hms,       // the time to show
    input  logic          new_time,  // one clock: hms is new

    output logic          req,       // to the frame buffer's bus
    output logic          we,
    output logic [AW-1:0] addr,
    output logic [DW-1:0] wdata
);

  localparam int COL_W = ffb_bits(FFB_COLS);
  localparam int ROW_W = ffb_bits(FFB_ROWS);
  localparam int PX_W = ffb_bits(FFB_TILE_W);
  localparam int PY_W = ffb_bits(FFB_TILE_H);
  localparam int ID_W = ffb_bits(FFB_N_CHARS);
  localparam int MAP_AW = ROW_W + COL_W;

  localparam vmode_t T = vmode(MODE);
  localparam int BLANK_CLKS = (int'(T.v.total) - FFB_ROWS * FFB_TILE_H) * int'(T.h.total);
  localparam int CHARS_CLKS = FFB_N_CHARS * FFB_TILE_H * FFB_TILE_W + 1;  // the longest pass

  //--------------------------------------
  // What the design needs
  //--------------------------------------
  if ((FFB_TILE_W != 32) || (FFB_TILE_H != 24) || (FFB_N_CHARS != 16) || (FFB_COLOR_W != 4))
  begin : g_bad_geometry
    $error("clock_painter: needs tiles of 32 x 24, 16 characters, RGB444");
  end
  if (CHARS_CLKS > BLANK_CLKS - int'(T.h.total)) begin : g_bad_blank
    $error(
        "clock_painter: a pass of %0d clocks does not fit a blanking of %0d", CHARS_CLKS, BLANK_CLKS
    );
  end
  if ((CLOCK_COL0 + CLOCK_COLS > FFB_COLS) || (CLOCK_ROW0 + CLOCK_ROWS > FFB_ROWS))
  begin : g_bad_place
    $error("clock_painter: the clock does not fit the screen");
  end

  //--------------------------------------
  // The tile at (row, col) of the clock, for the time t: which digit or
  // colon the column belongs to, then which piece of which segment
  //--------------------------------------
  // a digit's tile: its piece, lit if its segment is
  function automatic char_id_t digit_tile(logic [3:0] row, logic [1:0] lc, bcd_t d);
    seg7_t  s;
    piece_e p;
    logic   lit;
    s   = seg7(d);
    p   = P_NONE;
    lit = 1'b0;
    if ((row == 4'd0) || (row == 4'd4) || (row == 4'd8)) begin  // a, g, d
      if (lc == 2'd0) begin
        p = P_HL;
      end
      else if (lc == 2'd3) begin
        p = P_HR;
      end
      else begin
        p = P_HM;
      end
      if (row == 4'd0) begin
        lit = s[SEG_A];
      end
      else if (row == 4'd4) begin
        lit = s[SEG_G];
      end
      else begin
        lit = s[SEG_D];
      end
    end
    else if ((lc == 2'd0) || (lc == 2'd3)) begin  // f, b above g; e, c below
      if ((row == 4'd1) || (row == 4'd5)) begin
        p = P_VT;
      end
      else if ((row == 4'd2) || (row == 4'd6)) begin
        p = P_VM;
      end
      else begin
        p = P_VB;
      end
      if (row < 4'd4) begin
        lit = (lc == 2'd0) ? s[SEG_F] : s[SEG_B];
      end
      else begin
        lit = (lc == 2'd0) ? s[SEG_E] : s[SEG_C];
      end
    end
    return char_id(p, lit);
  endfunction : digit_tile

  function automatic char_id_t tile_at(logic [3:0] row, logic [5:0] col, hms_t t);
    char_id_t c;
    c = '0;  // a gap
    if (col < 6'd4) begin
      c = digit_tile(row, 2'(col), t.h10);
    end
    else if ((col >= 6'd5) && (col < 6'd9)) begin
      c = digit_tile(row, 2'(col - 6'd5), t.h1);
    end
    else if ((col >= 6'd12) && (col < 6'd16)) begin
      c = digit_tile(row, 2'(col - 6'd12), t.m10);
    end
    else if ((col >= 6'd17) && (col < 6'd21)) begin
      c = digit_tile(row, 2'(col - 6'd17), t.m1);
    end
    else if ((col >= 6'd24) && (col < 6'd28)) begin
      c = digit_tile(row, 2'(col - 6'd24), t.s10);
    end
    else if ((col >= 6'd29) && (col < 6'd33)) begin
      c = digit_tile(row, 2'(col - 6'd29), t.s1);
    end
    else if ((col == 6'd10) || (col == 6'd22)) begin  // a colon
      if ((row == 4'(COLON_ROW_TOP)) || (row == 4'(COLON_ROW_BOT))) begin
        c = char_id(P_DOT, 1'b1);
      end
    end
    return c;
  endfunction : tile_at

  //--------------------------------------
  // The pieces ROM: 256 lines of 32 pixels, {piece, line}
  //--------------------------------------
  logic [31:0] rom[256];

  initial begin
    `include "pieces.INIT.vh"
  end

  //--------------------------------------
  // The FSM
  //--------------------------------------
  typedef enum logic [2:0] {
    S_CHARS_W = 3'd0,
    S_CHARS   = 3'd1,
    S_CLEAR_W = 3'd2,
    S_CLEAR   = 3'd3,
    S_IDLE    = 3'd4,
    S_DRAW    = 3'd5
  } state_e;

  state_e              state;
  logic                vblank_q;
  logic                frame_start;  // vblank rises: a frame was shown
  logic                pending;  // a new time waits for the blanking
  hms_t                shown;  // the time S_DRAW draws
  logic   [  ID_W-1:0] c_id;  // S_CHARS: the pixel
  logic   [  PY_W-1:0] c_py;
  logic   [  PX_W-1:0] c_px;
  logic   [MAP_AW-1:0] c_map;  // S_CLEAR: the map entry
  logic   [       3:0] c_row;  // S_DRAW: the tile in the clock
  logic   [       5:0] c_col;

  assign frame_start = vblank & ~vblank_q;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state    <= S_CHARS_W;
      vblank_q <= 1'b0;
      pending  <= 1'b0;
      shown    <= '0;
      c_id     <= '0;
      c_py     <= '0;
      c_px     <= '0;
      c_map    <= '0;
      c_row    <= '0;
      c_col    <= '0;
    end
    else begin
      vblank_q <= vblank;
      if (new_time == 1'b1) begin  // a new time wins over the start of a draw
        pending <= 1'b1;
      end
      else if ((state == S_IDLE) && (frame_start == 1'b1)) begin
        pending <= 1'b0;
      end

      unique case (state)
        S_CHARS_W: begin
          if (frame_start == 1'b1) begin
            state <= S_CHARS;
          end
        end

        S_CHARS: begin  // px fastest, then py, then the character
          if (c_px == PX_W'(FFB_TILE_W - 1)) begin
            c_px <= '0;
            if (c_py == PY_W'(FFB_TILE_H - 1)) begin
              c_py <= '0;
              c_id <= c_id + 1'b1;
              if (c_id == ID_W'(FFB_N_CHARS - 1)) begin
                state <= S_CLEAR_W;
              end
            end
            else begin
              c_py <= c_py + 1'b1;
            end
          end
          else begin
            c_px <= c_px + 1'b1;
          end
        end

        S_CLEAR_W: begin
          if (frame_start == 1'b1) begin
            state <= S_CLEAR;
          end
        end

        S_CLEAR: begin
          c_map <= c_map + 1'b1;
          if (c_map == '1) begin
            state <= S_IDLE;
          end
        end

        S_IDLE: begin
          if ((frame_start == 1'b1) && (pending == 1'b1)) begin
            state <= S_DRAW;
            shown <= hms;
            c_row <= '0;
            c_col <= '0;
          end
        end

        S_DRAW: begin  // col fastest, then row
          if (c_col == 6'(CLOCK_COLS - 1)) begin
            c_col <= '0;
            c_row <= c_row + 1'b1;
            if (c_row == 4'(CLOCK_ROWS - 1)) begin
              state <= S_IDLE;
            end
          end
          else begin
            c_col <= c_col + 1'b1;
          end
        end

        default: begin
          state <= S_CHARS_W;
        end
      endcase
    end
  end

  //--------------------------------------
  // S_CHARS, a pipeline of 2: the counters address the ROM line; a clock
  // later the line is there, and the write goes out with the counters of
  // that clock (w_*)
  //--------------------------------------
  logic [    31:0] rom_q;  // the line of w_id, w_py
  logic            w_valid;
  logic [ID_W-1:0] w_id;
  logic [PY_W-1:0] w_py;
  logic [PX_W-1:0] w_px;
  logic            w_on;  // the pixel is the piece
  logic [  DW-1:0] w_rgb;  // its colour: lit, unlit, or black around the piece

  always_ff @(posedge clk) begin
    rom_q <= rom[{c_id[2:0], c_py}];  // the piece is the ID's low bits
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      w_valid <= 1'b0;
      w_id    <= '0;
      w_py    <= '0;
      w_px    <= '0;
    end
    else begin
      w_valid <= (state == S_CHARS);
      w_id    <= c_id;
      w_py    <= c_py;
      w_px    <= c_px;
    end
  end

  assign w_on  = rom_q[5'd31-w_px];
  assign w_rgb = {DW{w_on}} & ((w_id[3] == 1'b0) ? RGB_LIT : RGB_UNLIT);  // ID bit 3: unlit

  //--------------------------------------
  // The bus: one write per clock of a pass. The address is its fields
  // (ffb_pkg), side by side
  //--------------------------------------
  assign we    = 1'b1;  // it only writes

  always_comb begin
    req   = 1'b0;
    addr  = '0;
    wdata = '0;
    if (w_valid == 1'b1) begin  // the charset: {1, id, py, px}
      req                   = 1'b1;
      addr[AW-1]            = 1'b1;
      addr[PX_W-1:0]        = w_px;
      addr[PX_W+:PY_W]      = w_py;
      addr[PX_W+PY_W+:ID_W] = w_id;
      wdata                 = w_rgb;
    end
    else if (state == S_CLEAR) begin  // the map: {0, row, col}
      req              = 1'b1;
      addr[MAP_AW-1:0] = c_map;
    end
    else if (state == S_DRAW) begin
      req                = 1'b1;
      addr[COL_W-1:0]    = COL_W'(CLOCK_COL0) + c_col;
      addr[COL_W+:ROW_W] = ROW_W'(CLOCK_ROW0) + ROW_W'(c_row);
      wdata[ID_W-1:0]    = tile_at(c_row, c_col, shown);
    end
  end

endmodule : clock_painter

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: wall clock: the RTC's time in big digits on HDMI
// -----------------------------------------------------------------------------
