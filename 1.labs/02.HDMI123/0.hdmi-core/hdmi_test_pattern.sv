// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A test pattern for any video mode (hdmi_pkg), painted from x, y:
//    - top 3/5: eight colour bars: white, yellow, cyan, green, magenta,
//      red, blue, black
//    - next 1/5: a grey ramp, black at the left to white at the right
//    - bottom 1/5: a tartan of the bits of x and y
//    - a 1-pixel white frame on the outermost pixels: all four edges show
//      on the monitor only when the timing is right
//    - a 64x64 square that bounces around the screen, 2 pixels per frame,
//      in the inverse colour of what is under it. freeze stops it, home
//      puts it back to the top left corner.
//==========================================================================

module hdmi_test_pattern
  import hdmi_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_RB2
) (
    input  logic clk,
    input  logic srst_n,
    input  pos_t x,
    input  pos_t y,
    input  logic frame_done,  // pulse: move the square
    input  logic freeze,      // 1: the square stands still
    input  logic home,        // 1: the square goes to the top left corner

    output pix_t pix
);

  localparam vmode_t T        = vmode(MODE);
  localparam int     HA       = int'(T.h.active);
  localparam int     VA       = int'(T.v.active);
  localparam int     BAR_W    = HA / 8;
  localparam int     SQ       = 64;                // the square's side
  localparam int     STEP     = 2;                 // its speed, pixels per frame
  // grey = x * 256 / HA, as (x * GREY_MUL) / 65536: no divider in hardware.
  // Both cuts floor, so the last column stays below 256
  localparam int     GREY_MUL = 65536 * 256 / HA;

  //--------------------------------------
  // The square: its top left corner and direction, moved once per frame
  //--------------------------------------
  pos_t sq_x;
  pos_t sq_y;
  logic sq_left;  // 1: moving left, 0: right
  logic sq_up;  // 1: moving up, 0: down

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      sq_x    <= pos_t'(1);
      sq_y    <= pos_t'(1);
      sq_left <= 1'b0;
      sq_up   <= 1'b0;
    end
    else if (home == 1'b1) begin
      sq_x    <= pos_t'(1);
      sq_y    <= pos_t'(1);
      sq_left <= 1'b0;
      sq_up   <= 1'b0;
    end
    else if ((frame_done == 1'b1) && (freeze == 1'b0)) begin
      // move, and turn round at an edge (inside the white frame)
      if (sq_left == 1'b1) begin
        sq_x <= sq_x - pos_t'(STEP);
        if (sq_x <= pos_t'(1 + STEP)) begin
          sq_left <= 1'b0;
        end
      end
      else begin
        sq_x <= sq_x + pos_t'(STEP);
        if (sq_x >= pos_t'(HA - 1 - SQ - STEP)) begin
          sq_left <= 1'b1;
        end
      end

      if (sq_up == 1'b1) begin
        sq_y <= sq_y - pos_t'(STEP);
        if (sq_y <= pos_t'(1 + STEP)) begin
          sq_up <= 1'b0;
        end
      end
      else begin
        sq_y <= sq_y + pos_t'(STEP);
        if (sq_y >= pos_t'(VA - 1 - SQ - STEP)) begin
          sq_up <= 1'b1;
        end
      end
    end
  end

  //--------------------------------------
  // Paint
  //--------------------------------------
  logic [2:0] bar;  // which colour bar x is in
  logic [7:0] grey;  // x * GREY_MUL / 65536
  logic       in_sq;
  pix_t       bg;  // the pattern without the square

  always_comb begin
    bar = '0;
    for (int k = 1; k < 8; k++) begin
      if (x >= pos_t'(k * BAR_W)) begin
        bar = 3'(k);
      end
    end
    grey  = 8'((28'(x) * 28'(GREY_MUL)) >> 16);
    in_sq = (x >= sq_x) & (x < sq_x + pos_t'(SQ)) & (y >= sq_y) & (y < sq_y + pos_t'(SQ));

    if ((x == '0) || (x == pos_t'(HA - 1)) || (y == '0) || (y == pos_t'(VA - 1))) begin
      bg = '1;  // the white frame
    end
    else if (y < pos_t'(VA * 3 / 5)) begin
      // bar k: red on in bars 0, 1, 4, 5; green in 0..3; blue in 0, 2, 4, 6
      bg.r = {8{~bar[1]}};
      bg.g = {8{~bar[2]}};
      bg.b = {8{~bar[0]}};
    end
    else if (y < pos_t'(VA * 4 / 5)) begin
      bg.r = grey;
      bg.g = grey;
      bg.b = grey;
    end
    else begin
      bg.r = {y[5], x[5], y[5], x[5], 4'h4};
      bg.g = {y[6], x[3], y[6], x[3], 4'h3};
      bg.b = {x[7], y[1], x[7], y[1], 4'h2};
    end

    if (in_sq == 1'b1) begin
      pix = ~bg;
    end
    else begin
      pix = bg;
    end
  end

endmodule : hdmi_test_pattern

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
