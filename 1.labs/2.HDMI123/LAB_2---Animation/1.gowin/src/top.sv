// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   HDMI lab 2, game step 1: animation. A yellow ball flies up to the top
//   of the screen and falls back to the ground, again and again. It moves
//   once per frame (frame_done), in the blanking, so every frame shows it
//   whole.
//    - S1: start again
//    - S2 held: pause
//    - LED0: on while the ball rises
//==========================================================================

module top
  import hdmi_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_RB2  // hdmi_pkg: the video modes
) (
    input  logic       clk_27,      // 27 MHz oscillator
    input  logic [1:0] btn,         // S1 (btn[0]), S2 (btn[1]): 1 while pressed
    output logic [5:0] led_n,       // LED0..LED5: 0 lights

    output logic       hdmi_clk_p,  // HDMI connector
    output logic       hdmi_clk_n,
    output logic [2:0] hdmi_dat_p,
    output logic [2:0] hdmi_dat_n
);

  localparam vmode_t T          = vmode(MODE);
  localparam int     HA         = int'(T.h.active);  // screen width
  localparam int     VA         = int'(T.v.active);  // screen height

  // the ball: its centre is at BALL_X, ball_y
  localparam int     BALL_X     = HA / 2;
  localparam int     BALL_R     = 50;                // radius
  localparam int     TOP        = 60;                // the highest ball_y
  localparam int     GROUND     = VA - 60;           // the lowest ball_y
  localparam int     BALL_STEP  = 3;                 // speed: pixels per frame

  localparam pix_t   BALL_COLOR = 24'hFF_D1_28;      // yellow
  localparam pix_t   SKY_COLOR  = 24'h21_21_21;      // dark grey

  typedef logic signed [12:0] spos_t;  // a signed screen position

  logic clk_pix;
  logic srst_n;
  pos_t x;
  pos_t y;
  pix_t pix;
  logic frame_done;

  hdmi_backend #(
      .MODE (MODE)
  ) u_hdmi (
      .clk_27     (clk_27),
      .clk_pix    (clk_pix),
      .srst_n     (srst_n),
      .x          (x),
      .y          (y),
      .pix        (pix),
      .frame_done (frame_done),
      .hdmi_clk_p (hdmi_clk_p),
      .hdmi_clk_n (hdmi_clk_n),
      .hdmi_dat_p (hdmi_dat_p),
      .hdmi_dat_n (hdmi_dat_n)
  );

  // the buttons, synchronized to clk_pix
  logic [1:0] btn_meta;
  logic [1:0] btn_sync;

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      btn_meta <= '0;
      btn_sync <= '0;
    end
    else begin
      btn_meta <= btn;
      btn_sync <= btn_meta;
    end
  end

  //--------------------------------------
  // The game: moves once per frame
  //--------------------------------------
  pos_t ball_y;
  logic falling;  // 1: the ball falls, 0: it rises

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      ball_y  <= pos_t'(GROUND);
      falling <= 1'b0;
    end
    else if (btn_sync[0] == 1'b1) begin  // S1: start again
      ball_y  <= pos_t'(GROUND);
      falling <= 1'b0;
    end
    else if ((frame_done == 1'b1) && (btn_sync[1] == 1'b0)) begin  // S2 held: pause
      if (falling == 1'b0) begin
        if (ball_y > pos_t'(TOP)) begin
          ball_y <= ball_y - pos_t'(BALL_STEP);
        end
        else begin
          falling <= 1'b1;
        end
      end
      else begin
        if (ball_y < pos_t'(GROUND)) begin
          ball_y <= ball_y + pos_t'(BALL_STEP);
        end
        else begin
          falling <= 1'b0;
        end
      end
    end
  end

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n <= {5'b11111, falling};
    end
  end

  //--------------------------------------
  // Paint: the ball is the pixels with dx^2 + dy^2 <= BALL_R^2. Only
  // inside its square (|dx|, |dy| <= BALL_R) are the squares worked out:
  // small numbers, small multipliers
  //--------------------------------------
  spos_t              dx;  // from the ball's centre
  spos_t              dy;
  logic signed [ 6:0] dxs;  // dx, dy inside the ball's square: -64..63
  logic signed [ 6:0] dys;
  logic signed [13:0] dx2;
  logic signed [13:0] dy2;
  logic               in_ball;

  always_comb begin
    dx = spos_t'(x) - spos_t'(BALL_X);
    dy = spos_t'(y) - spos_t'(ball_y);
    dxs = dx[6:0];
    dys = dy[6:0];
    dx2 = 14'(dxs) * 14'(dxs);
    dy2 = 14'(dys) * 14'(dys);
    in_ball = (dx >= -spos_t'(BALL_R))
            & (dx <= spos_t'(BALL_R))
            & (dy >= -spos_t'(BALL_R))
            & (dy <= spos_t'(BALL_R))
            & (dx2 + dy2 <= 14'(BALL_R * BALL_R));

    if (in_ball == 1'b1) begin
      pix = BALL_COLOR;
    end
    else begin
      pix = SKY_COLOR;
    end
  end

endmodule : top

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
