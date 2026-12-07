// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A hardware writer for the fake frame buffer (no CPU): it paints the
//   character set, clears the map, then moves a line of characters down
//   the screen, one tile row every STEP_FRAMES frames.
//
//     S_PAINT  every pixel of every character, from its id, py, px
//     S_CLEAR  every map entry to character 0, the background
//     S_DRAW   the line: one row of tiles, characters 1, 2, 3, ...
//     S_WAIT   STEP_FRAMES frames
//     S_ERASE  the line's row back to 0; then one row down, and S_DRAW
//
//   It writes only while vblank is 1 (update in the blanking), so a frame
//   never shows half a change. A pass stops when vblank ends and goes on
//   in the next one. The writes are bus writes: the same addresses a CPU
//   will use (ffb_pkg). Each address is counters side by side: the
//   counters walk the same order as the address, so nothing multiplies.
//
//   The characters:
//     0      background: dark blue, a faint line on its top and left edge
//            (the tile grid)
//     1..15  a block: a colour of the palette, a 2-pixel darker border,
//            a white shine near the top left corner
//==========================================================================

module line_fsm
  import ffb_pkg::*;
#(
    parameter int COLS        = FFB_COLS,     // the frame buffer's geometry
    parameter int ROWS        = FFB_ROWS,
    parameter int TILE_W      = FFB_TILE_W,
    parameter int TILE_H      = FFB_TILE_H,
    parameter int N_CHARS     = FFB_N_CHARS,
    parameter int COLOR_W     = FFB_COLOR_W,
    parameter int STEP_FRAMES = 6,            // frames per step: 6 is 10 rows per second

    localparam int AW    = ffb_aw(COLS, ROWS, N_CHARS, TILE_W, TILE_H),
    localparam int DW    = 3 * COLOR_W,
    localparam int ROW_W = ffb_bits(ROWS)
) (
    input  logic             clk,
    input  logic             srst_n,
    input  logic             vblank,   // from the frame buffer: write now
    input  logic             pause,    // 1: the line stays
    input  logic             restart,  // 1: clear the screen, line to the top

    output logic             req,      // to the frame buffer's bus
    output logic             we,
    output logic [   AW-1:0] addr,
    output logic [   DW-1:0] wdata,
    output logic [ROW_W-1:0] line_row  // the line's tile row
);

  localparam int COL_W  = ffb_bits(COLS);
  localparam int PX_W   = ffb_bits(TILE_W);
  localparam int PY_W   = ffb_bits(TILE_H);
  localparam int ID_W   = ffb_bits(N_CHARS);
  localparam int MAP_AW = ROW_W + COL_W;
  localparam int FR_W   = ffb_bits(STEP_FRAMES);

  typedef enum logic [2:0] {
    S_PAINT = 3'd0,
    S_CLEAR = 3'd1,
    S_DRAW  = 3'd2,
    S_WAIT  = 3'd3,
    S_ERASE = 3'd4
  } state_e;

  //--------------------------------------
  // The characters: the colour of pixel px, py of character id, RGB in
  // COLOR_W bits per colour (the palette is RGB444: its top bits)
  //--------------------------------------
  typedef logic [11:0] rgb444_t;

  // character i's colour; from 16 on, the palette again
  function automatic rgb444_t palette(int i);
    rgb444_t c;
    unique case (i % 16)
      1:       c = 12'hF00;  // red
      2:       c = 12'hF80;  // orange
      3:       c = 12'hFF0;  // yellow
      4:       c = 12'h8F0;  // lime
      5:       c = 12'h0F0;  // green
      6:       c = 12'h0F8;  // spring green
      7:       c = 12'h0FF;  // cyan
      8:       c = 12'h08F;  // sky blue
      9:       c = 12'h22F;  // blue
      10:      c = 12'h80F;  // violet
      11:      c = 12'hF0F;  // magenta
      12:      c = 12'hF08;  // pink
      13:      c = 12'hCCC;  // light grey
      14:      c = 12'hC84;  // brown
      15:      c = 12'h8CF;  // ice blue
      default: c = 12'h112;  // 0: the background, dark blue
    endcase
    return c;
  endfunction : palette

  // RGB444 to COLOR_W bits per colour: the top bits, or the bits again
  function automatic logic [DW-1:0] to_rgb(rgb444_t c);
    logic [DW-1:0] o;
    for (int k = 0; k < 3; k++) begin
      for (int i = 0; i < COLOR_W; i++) begin
        o[k*COLOR_W+COLOR_W-1-i] = c[k*4+3-(i%4)];
      end
    end
    return o;
  endfunction : to_rgb

  function automatic logic [DW-1:0] char_pixel(
      logic [ID_W-1:0] id,
      logic [PY_W-1:0] py,
      logic [PX_W-1:0] px
  );
    rgb444_t c;
    logic    border;
    logic    shine;
    border = (px < PX_W'(2))
           | (px >= PX_W'(TILE_W - 2))
           | (py < PY_W'(2))
           | (py >= PY_W'(TILE_H - 2));
    shine = (px >= PX_W'(4)) & (px < PX_W'(8)) & (py >= PY_W'(4)) & (py < PY_W'(7));
    c = palette(int'(id));
    if (id == '0) begin
      if ((px == '0) || (py == '0)) begin
        c = 12'h334;  // the grid
      end
    end
    else if (border == 1'b1) begin
      c = {1'b0, c[11:9], 1'b0, c[7:5], 1'b0, c[3:1]};  // half as bright
    end
    else if (shine == 1'b1) begin
      c = 12'hFFF;
    end
    return to_rgb(c);
  endfunction : char_pixel

  // the next character of the line: 1, 2, .. N_CHARS-1, then 1 again
  function automatic logic [ID_W-1:0] next_char(logic [ID_W-1:0] k);
    return (k == ID_W'(N_CHARS - 1)) ? ID_W'(1) : k + 1'b1;
  endfunction : next_char

  //--------------------------------------
  // The FSM. Its counters walk the bus address: px fastest, then py, then
  // id (charset); col, then row (map)
  //--------------------------------------
  state_e              state;
  logic   [  PX_W-1:0] c_px;
  logic   [  PY_W-1:0] c_py;
  logic   [  ID_W-1:0] c_id;
  logic   [MAP_AW-1:0] c_map;  // S_CLEAR: every map entry
  logic   [ COL_W-1:0] c_col;  // S_DRAW, S_ERASE: the tile in the line
  logic   [  ID_W-1:0] c_char;  // S_DRAW: the character for c_col
  logic   [  ID_W-1:0] first;  // the line's first character: it shifts each step
  logic   [  FR_W-1:0] frames;  // S_WAIT: frames seen
  logic                vblank_q;
  logic                frame_start;  // vblank starts: a frame was shown

  assign frame_start = vblank & ~vblank_q;
  assign we          = 1'b1;  // it only writes

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state    <= S_PAINT;
      c_px     <= '0;
      c_py     <= '0;
      c_id     <= '0;
      c_map    <= '0;
      c_col    <= '0;
      c_char   <= ID_W'(1);
      first    <= ID_W'(1);
      line_row <= '0;
      frames   <= '0;
      vblank_q <= 1'b0;
    end
    else begin
      vblank_q <= vblank;
      if ((restart == 1'b1) && (state != S_PAINT)) begin
        state    <= S_CLEAR;
        c_map    <= '0;
        line_row <= '0;
        first    <= ID_W'(1);
      end
      else begin
        unique case (state)
          S_PAINT: begin
            if (vblank == 1'b1) begin
              if (c_px == PX_W'(TILE_W - 1)) begin
                c_px <= '0;
                if (c_py == PY_W'(TILE_H - 1)) begin
                  c_py <= '0;
                  c_id <= c_id + 1'b1;
                  if (c_id == ID_W'(N_CHARS - 1)) begin
                    state <= S_CLEAR;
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
          end

          S_CLEAR: begin
            if (vblank == 1'b1) begin
              c_map <= c_map + 1'b1;
              if (c_map == '1) begin
                state  <= S_DRAW;
                c_col  <= '0;
                c_char <= first;
              end
            end
          end

          S_DRAW: begin
            if (vblank == 1'b1) begin
              c_char <= next_char(c_char);
              if (c_col == COL_W'(COLS - 1)) begin
                state  <= S_WAIT;
                frames <= '0;
              end
              else begin
                c_col <= c_col + 1'b1;
              end
            end
          end

          S_WAIT: begin
            if ((frame_start == 1'b1) && (pause == 1'b0)) begin
              if (frames == FR_W'(STEP_FRAMES - 1)) begin
                state <= S_ERASE;
                c_col <= '0;
              end
              else begin
                frames <= frames + 1'b1;
              end
            end
          end

          S_ERASE: begin
            if (vblank == 1'b1) begin
              if (c_col == COL_W'(COLS - 1)) begin
                state  <= S_DRAW;
                c_col  <= '0;
                first  <= next_char(first);
                c_char <= next_char(first);
                if (line_row == ROW_W'(ROWS - 1)) begin
                  line_row <= '0;
                end
                else begin
                  line_row <= line_row + 1'b1;
                end
              end
              else begin
                c_col <= c_col + 1'b1;
              end
            end
          end

          default: begin
            state <= S_PAINT;
          end
        endcase
      end
    end
  end

  //--------------------------------------
  // The bus: a write in every clock of the blanking, while there is work.
  // The address is its fields (ffb_pkg), side by side
  //--------------------------------------
  always_comb begin
    req   = 1'b0;
    addr  = '0;
    wdata = '0;
    unique case (state)
      S_PAINT: begin
        req                   = vblank;
        addr[AW-1]            = 1'b1;  // the charset: {1, id, py, px}
        addr[PX_W-1:0]        = c_px;
        addr[PX_W+:PY_W]      = c_py;
        addr[PX_W+PY_W+:ID_W] = c_id;
        wdata                 = char_pixel(c_id, c_py, c_px);
      end
      S_CLEAR: begin
        req              = vblank;
        addr[MAP_AW-1:0] = c_map;  // the map: {0, row, col}
      end
      S_DRAW: begin
        req                = vblank;
        addr[COL_W-1:0]    = c_col;
        addr[COL_W+:ROW_W] = line_row;
        wdata[ID_W-1:0]    = c_char;
      end
      S_ERASE: begin
        req                = vblank;
        addr[COL_W-1:0]    = c_col;
        addr[COL_W+:ROW_W] = line_row;
      end
      default: begin  // S_WAIT
        req = 1'b0;
      end
    endcase
  end

endmodule : line_fsm

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: fake frame buffer: a tile frame buffer for HDMI
// -----------------------------------------------------------------------------
