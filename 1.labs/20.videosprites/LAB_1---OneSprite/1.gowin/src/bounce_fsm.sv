// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 1: a hardware writer for the sprite engine (no CPU). It
//   paints the sprite once, then bounces it off the screen's edges, one
//   pixel per frame each way.
//
//     S_IMAGE    every pixel of the image: a ball, red and white squares
//     S_PALETTE  the 16 palette entries
//     S_WAIT     the next frame's blanking
//     S_X        write X  \
//     S_Y        write Y   > three register writes a frame
//     S_CTRL     write CTRL: on, unless hide
//
//   It writes only while vblank is 1, so a frame never shows half a move.
//   The writes are bus writes, the addresses a CPU will use (spr_pkg): the
//   FSM keeps the position, as a program keeps it in a variable.
//==========================================================================

module bounce_fsm
  import hdmi_pkg::*;
  import spr_pkg::*;
#(
    parameter video_mode_e MODE  = MODE_1280X720_RB2,  // the screen to bounce in
    parameter int          X0    = 100,                // where it starts
    parameter int          Y0    = 60,
    parameter bit          LEFT0 = 1'b0,               // 1: it starts moving left
    parameter bit          UP0   = 1'b0                // 1: it starts moving up
) (
    input  logic      clk,
    input  logic      srst_n,
    input  logic      vblank,  // from the frame buffer: write now
    input  logic      pause,   // 1: the sprite stays
    input  logic      hide,    // 1: the sprite is off

    output logic      req,     // to the sprite engine's bus
    output logic      we,
    output spr_addr_t addr,
    output spr_data_t wdata,
    output logic      left,    // the direction, for the LEDs
    output logic      up
);

  localparam vmode_t T     = vmode(MODE);
  localparam pos_t   X_MAX = pos_t'(int'(T.h.active) - SPR_W);  // the right edge
  localparam pos_t   Y_MAX = pos_t'(int'(T.v.active) - SPR_H);  // the bottom edge

  typedef enum logic [2:0] {
    S_IMAGE   = 3'd0,
    S_PALETTE = 3'd1,
    S_WAIT    = 3'd2,
    S_X       = 3'd3,
    S_Y       = 3'd4,
    S_CTRL    = 3'd5
  } state_e;

  //--------------------------------------
  // The picture: a ball of 8x8 red and white squares, a dark rim, a shine
  //--------------------------------------
  function automatic rgb444_t palette(cidx_t i);
    rgb444_t c;
    unique case (i)
      4'd1:    c = 12'h113;  // the outline, dark blue
      4'd2:    c = 12'hE11;  // red
      4'd3:    c = 12'hFFF;  // white
      4'd4:    c = 12'h911;  // red, at the rim
      4'd5:    c = 12'hAAB;  // white, at the rim
      4'd6:    c = 12'hFFC;  // the shine
      default: c = 12'h000;  // 0: transparent, not used; 7..15 spare
    endcase
    return c;
  endfunction : palette

  // Distances squared, in half pixels: u, v run -63..63, the centre is 0
  typedef logic signed [7:0] half_t;

  typedef logic signed [15:0] dist2_t;  // up to 2 x 89 x 89 = 15842

  function automatic dist2_t dist2(half_t u, half_t v);
    dist2_t uu;
    dist2_t vv;
    uu = dist2_t'(u);  // widened first, so the product fits
    vv = dist2_t'(v);
    return uu * uu + vv * vv;
  endfunction : dist2

  function automatic cidx_t ball_pixel(logic [SPR_PY_W-1:0] py, logic [SPR_PX_W-1:0] px);
    half_t  u;
    half_t  v;
    dist2_t r2;  // from the centre
    dist2_t s2;  // from the shine's centre, up and left
    cidx_t  c;
    u  = half_t'({px, 1'b0}) - half_t'(SPR_W - 1);
    v  = half_t'({py, 1'b0}) - half_t'(SPR_H - 1);
    r2 = dist2(u, v);
    s2 = dist2(u + half_t'(26), v + half_t'(26));
    if (r2 >= 63 * 63) begin
      c = TRANSPARENT;  // outside the ball: the tiles show
    end
    else if (r2 >= 59 * 59) begin
      c = 4'd1;
    end
    else if (s2 < 10 * 10) begin
      c = 4'd6;
    end
    else if ((px[3] ^ py[3]) == 1'b1) begin
      c = (r2 >= 48 * 48) ? 4'd4 : 4'd2;
    end
    else begin
      c = (r2 >= 48 * 48) ? 4'd5 : 4'd3;
    end
    return c;
  endfunction : ball_pixel

  //--------------------------------------
  // The FSM
  //--------------------------------------
  // one axis: the position and the way it moves
  typedef struct packed {
    pos_t p;     // [12:1]
    logic back;  // [0]    1: left or up
  } axis_t;

  // one pixel along an axis; at an edge, turn back
  function automatic axis_t bounce(axis_t a, pos_t max);
    axis_t n;
    n = a;
    if ((a.back == 1'b0) && (a.p == max)) begin
      n.back = 1'b1;
    end
    else if ((a.back == 1'b1) && (a.p == '0)) begin
      n.back = 1'b0;
    end
    n.p = (n.back == 1'b1) ? a.p - 1'b1 : a.p + 1'b1;
    return n;
  endfunction : bounce

  state_e                state;
  logic   [SPR_PX_W-1:0] c_px;
  logic   [SPR_PY_W-1:0] c_py;
  cidx_t                 c_pal;
  axis_t                 ax;
  axis_t                 ay;
  logic                  vblank_q;
  logic                  frame_start;  // vblank starts: a frame was shown

  assign frame_start = vblank & ~vblank_q;
  assign we          = 1'b1;  // it only writes
  assign left        = ax.back;
  assign up          = ay.back;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state    <= S_IMAGE;
      c_px     <= '0;
      c_py     <= '0;
      c_pal    <= '0;
      ax       <= '{p: pos_t'(X0), back: LEFT0};
      ay       <= '{p: pos_t'(Y0), back: UP0};
      vblank_q <= 1'b0;
    end
    else begin
      vblank_q <= vblank;
      unique case (state)
        S_IMAGE: begin
          if (vblank == 1'b1) begin
            c_px <= c_px + 1'b1;
            if (c_px == '1) begin
              c_py <= c_py + 1'b1;
              if (c_py == '1) begin
                state <= S_PALETTE;
              end
            end
          end
        end

        S_PALETTE: begin
          if (vblank == 1'b1) begin
            c_pal <= c_pal + 1'b1;
            if (c_pal == '1) begin
              state <= S_X;  // show it at once, in this blanking
            end
          end
        end

        S_WAIT: begin
          if ((frame_start == 1'b1) && (pause == 1'b0)) begin
            ax    <= bounce(ax, X_MAX);
            ay    <= bounce(ay, Y_MAX);
            state <= S_X;
          end
          else if (frame_start == 1'b1) begin
            state <= S_CTRL;  // paused: only hide can change
          end
        end

        S_X: begin
          if (vblank == 1'b1) begin
            state <= S_Y;
          end
        end

        S_Y: begin
          if (vblank == 1'b1) begin
            state <= S_CTRL;
          end
        end

        S_CTRL: begin
          if (vblank == 1'b1) begin
            state <= S_WAIT;
          end
        end

        default: begin
          state <= S_IMAGE;
        end
      endcase
    end
  end

  //--------------------------------------
  // The bus: a write in each clock of the blanking, while there is work
  //--------------------------------------
  always_comb begin
    req   = 1'b0;
    addr  = '0;
    wdata = '0;
    unique case (state)
      S_IMAGE: begin
        req   = vblank;
        addr  = img_addr(c_py, c_px);
        wdata = spr_data_t'(ball_pixel(c_py, c_px));
      end
      S_PALETTE: begin
        req   = vblank;
        addr  = pal_addr(c_pal);
        wdata = palette(c_pal);
      end
      S_X: begin
        req   = vblank;
        addr  = reg_addr(REG_X);
        wdata = ax.p;
      end
      S_Y: begin
        req   = vblank;
        addr  = reg_addr(REG_Y);
        wdata = ay.p;
      end
      S_CTRL: begin
        req   = vblank;
        addr  = reg_addr(REG_CTRL);
        wdata = spr_data_t'(~hide);
      end
      default: begin  // S_WAIT
        req = 1'b0;
      end
    endcase
  end

endmodule : bounce_fsm

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
