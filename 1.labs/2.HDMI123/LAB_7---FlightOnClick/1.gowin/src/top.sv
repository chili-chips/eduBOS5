// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   HDMI lab 7, game step 6: flight on click. The swallow beats its wings
//   (the six LEDs) once each time S2 is pressed: 8 phases, WING_FRAMES
//   frames each, then the LEDs rest until the next press.
//    - S1: start again
//    - S2: fly up
//    - LED0..LED5: the wings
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

  localparam vmode_t T = vmode(MODE);
  localparam int HA = int'(T.h.active);  // screen width
  localparam int VA = int'(T.v.active);  // screen height

  // the ball: its centre is at BALL_X, ball_y
  localparam int BALL_X = HA / 2;
  localparam int BALL_R = 50;  // radius
  localparam int TOP = 60;  // the highest ball_y
  localparam int GROUND = VA - 60;  // the lowest ball_y
  localparam int BALL_STEP = 3;  // speed: pixels per frame
  localparam int JUMP = 100;  // S2 lifts the ball this far above where it is

  // the pipe: PIPE_W wide, its left edge at pipe_x; the ball passes through
  // its gap, from GAP_TOP down to GAP_BOT
  localparam int PIPE_W = 40;
  localparam int PIPE_STEP = 6;  // speed: pixels per frame
  localparam int GAP_TOP = VA - 270;
  localparam int GAP_BOT = VA - 100;

  // the wings on the LEDs
  localparam int WING_FRAMES = 4;  // frames per wing phase: a beat in half a second

  // the 8 phases of a wing beat, LED5..LED0, 0 lights
  function automatic logic [5:0] wings_n(logic [2:0] phase);
    unique case (phase)
      3'd0: begin
        return 6'b111111;
      end
      3'd1: begin
        return 6'b110011;
      end
      3'd2: begin
        return 6'b100001;
      end
      3'd3, 3'd4: begin
        return 6'b000000;
      end
      3'd5: begin
        return 6'b001100;
      end
      3'd6: begin
        return 6'b011110;
      end
      3'd7: begin
        return 6'b111111;
      end
      default: begin
        return 6'b111111;
      end
    endcase
  endfunction : wings_n

  localparam pix_t BALL_COLOR = 24'hFF_D1_28;  // yellow
  localparam pix_t PIPE_COLOR = 24'h00_A4_00;  // green
  localparam pix_t SKY_COLOR  = 24'h21_21_21;  // dark grey
  localparam pix_t OVER_COLOR = 24'hC0_00_00;  // red: game over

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
  pos_t  ball_y;
  pos_t  ball_top;  // the ball rises to here, then falls
  logic  falling;  // 1: the ball falls, 0: it rises
  spos_t pipe_x;  // its left edge: off the screen to the left when negative
  logic  game_over;
  logic  hit;  // the ball's box overlaps the pipe

  assign hit = (pipe_x <= spos_t'(BALL_X + BALL_R))
             & (pipe_x + spos_t'(PIPE_W) > spos_t'(BALL_X - BALL_R))
             & ((ball_y < pos_t'(GAP_TOP + BALL_R)) | (ball_y + pos_t'(BALL_R) >= pos_t'(GAP_BOT)));

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      ball_y    <= pos_t'(GROUND);
      ball_top  <= pos_t'(GROUND);
      falling   <= 1'b1;
      pipe_x    <= spos_t'(HA);
      game_over <= 1'b0;
    end
    else if (btn_sync[0] == 1'b1) begin  // S1: start again
      ball_y    <= pos_t'(GROUND);
      ball_top  <= pos_t'(GROUND);
      falling   <= 1'b1;
      pipe_x    <= spos_t'(HA);
      game_over <= 1'b0;
    end
    else if ((frame_done == 1'b1) && (game_over == 1'b0)) begin
      if (hit == 1'b1) begin
        game_over <= 1'b1;
      end

      // the pipe moves left; once it is off the screen, it starts again at the right
      if (pipe_x <= spos_t'(PIPE_STEP - PIPE_W)) begin
        pipe_x <= spos_t'(HA);
      end
      else begin
        pipe_x <= pipe_x - spos_t'(PIPE_STEP);
      end

      if ((falling == 1'b0) && (ball_y > ball_top)) begin  // rise
        ball_y <= ball_y - pos_t'(BALL_STEP);
      end
      else if (((falling == 1'b1) || (btn_sync[1] == 1'b0)) && (ball_y < pos_t'(GROUND))) begin
        // fall, down to the ground; not while S2 holds the ball up
        ball_y  <= ball_y + pos_t'(BALL_STEP);
        falling <= 1'b1;
      end

      // S2: fly up, JUMP pixels above where the ball is now (not above TOP)
      if (btn_sync[1] == 1'b1) begin
        falling <= 1'b0;
        if (ball_y > pos_t'(TOP + JUMP)) begin
          ball_top <= ball_y - pos_t'(JUMP);
        end
        else begin
          ball_top <= pos_t'(TOP);
        end
      end
    end
  end

  // the wings: a press of S2 (its rising edge) starts a beat, if none is
  // on; the next phase every WING_FRAMES frames
  logic [3:0] wing_frames;
  logic [2:0] wing_phase;
  logic       beating;
  logic       s2_q;  // S2 at the last frame_done

  always_ff @(negedge srst_n or posedge clk_pix) begin
    if (srst_n == 1'b0) begin
      wing_frames <= '0;
      wing_phase  <= '0;
      beating     <= 1'b0;
      s2_q        <= 1'b0;
      led_n       <= '1;
    end
    else begin
      // S2 sampled once per frame: its bounces (a few ms) cannot start a beat
      if (frame_done == 1'b1) begin
        s2_q <= btn_sync[1];
      end
      if ((frame_done == 1'b1) && (btn_sync[1] == 1'b1) && (s2_q == 1'b0)
          && (beating == 1'b0)) begin  // a press, and no beat on
        beating     <= 1'b1;
        wing_frames <= '0;
        wing_phase  <= '0;
      end
      else if ((frame_done == 1'b1) && (beating == 1'b1)) begin
        if (wing_frames == 4'(WING_FRAMES - 1)) begin
          wing_frames <= '0;
          wing_phase  <= wing_phase + 1'b1;
          if (wing_phase == 3'd7) begin
            beating <= 1'b0;
          end
        end
        else begin
          wing_frames <= wing_frames + 1'b1;
        end
      end

      if ((game_over == 1'b1) || (beating == 1'b0)) begin
        led_n <= '1;
      end
      else begin
        led_n <= wings_n(wing_phase);
      end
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
  logic               in_pipe;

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
    in_pipe = (spos_t'(x) >= pipe_x)
            & (spos_t'(x) < pipe_x + spos_t'(PIPE_W))
            & ((y < pos_t'(GAP_TOP)) | (y >= pos_t'(GAP_BOT)));

    if (game_over == 1'b1) begin
      pix = OVER_COLOR;
    end
    else if (in_pipe == 1'b1) begin
      pix = PIPE_COLOR;
    end
    else if (in_ball == 1'b1) begin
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
