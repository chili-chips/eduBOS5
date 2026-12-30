// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 2: a hardware writer for the sprite engine (no CPU). It
//   paints 4 images and 4 palettes once, lines the 32 sprites up on one
//   row, then bounces each off the screen's edges at its own speed.
//
//     S_IMAGE    every pixel of the 4 images: ball, ring, diamond, box
//     S_PALETTE  the 4 palettes, 16 entries each
//     S_LINEUP   the 32 sprites side by side, on one row
//     S_CLEAR    write STATUS: clear the overflow flag
//     S_STEP     sprite n: its next position, kept here
//     S_X        write X     \
//     S_Y        write Y      > three register writes a sprite
//     S_CTRL     write CTRL  /
//     S_WAIT     the next frame's blanking
//
//   It writes only while vblank is 1, so a frame never shows half a move.
//   Lined up, 32 sprites share a row: only 16 fit on a line, so the
//   other 16 vanish and the overflow flag goes to 1. As they spread out,
//   they come back.
//==========================================================================

module swarm_fsm
  import hdmi_pkg::*;
  import spr_pkg::*;
#(
    parameter video_mode_e MODE   = MODE_1280X720_RB2,  // the screen to bounce in
    parameter int          Y_LINE = 328                 // the row they line up on
) (
    input  logic      clk,
    input  logic      srst_n,
    input  logic      vblank,   // from the sprite engine: write now
    input  logic      pause,    // 1: the sprites stay
    input  logic      restart,  // 1: line them up again, clear the flag

    output logic      req,      // to the sprite engine's bus
    output logic      we,
    output spr_addr_t addr,
    output spr_data_t wdata
);

  localparam vmode_t T = vmode(MODE);
  localparam pos_t X_MAX = pos_t'(int'(T.h.active) - SPR_W);  // the right edge
  localparam pos_t Y_MAX = pos_t'(int'(T.v.active) - SPR_H);  // the bottom edge
  localparam int X_GAP = 38;  // lined up: 32 x 38 + 64 fits in 1280

  typedef enum logic [3:0] {
    S_IMAGE   = 4'd0,
    S_PALETTE = 4'd1,
    S_LINEUP  = 4'd2,
    S_CLEAR   = 4'd3,
    S_STEP    = 4'd4,
    S_X       = 4'd5,
    S_Y       = 4'd6,
    S_CTRL    = 4'd7,
    S_WAIT    = 4'd8
  } state_e;

  //--------------------------------------
  // The pictures. Colour indexes, the same in each image:
  //   1 outline, 2 and 3 the two main colours, 4 and 5 the same darker,
  //   6 a highlight
  //--------------------------------------
  function automatic rgb444_t palette(pal_id_t p, cidx_t i);
    rgb444_t c;
    c = 12'h000;  // 0: transparent, not used; 7..15 spare
    if ((i != 4'd0) && (i <= 4'd6)) begin
      unique case (p)
        2'd0: begin  // red and white
          unique case (i)
            4'd1:    c = 12'h113;
            4'd2:    c = 12'hE11;
            4'd3:    c = 12'hFFF;
            4'd4:    c = 12'h911;
            4'd5:    c = 12'hAAB;
            default: c = 12'hFFC;
          endcase
        end
        2'd1: begin  // blue and yellow
          unique case (i)
            4'd1:    c = 12'h001;
            4'd2:    c = 12'h22E;
            4'd3:    c = 12'hFE2;
            4'd4:    c = 12'h118;
            4'd5:    c = 12'hA91;
            default: c = 12'hCEF;
          endcase
        end
        2'd2: begin  // green and grey
          unique case (i)
            4'd1:    c = 12'h010;
            4'd2:    c = 12'h1C3;
            4'd3:    c = 12'h888;
            4'd4:    c = 12'h172;
            4'd5:    c = 12'h555;
            default: c = 12'hEFE;
          endcase
        end
        default: begin  // purple and orange
          unique case (i)
            4'd1:    c = 12'h202;
            4'd2:    c = 12'h93D;
            4'd3:    c = 12'hF92;
            4'd4:    c = 12'h627;
            4'd5:    c = 12'hB61;
            default: c = 12'hFDF;
          endcase
        end
      endcase
    end
    return c;
  endfunction : palette

  // Distances in half pixels: u, v run -63..63, the centre is 0
  typedef logic signed [7:0] half_t;

  typedef logic signed [15:0] dist2_t;  // up to 2 x 89 x 89 = 15842

  function automatic dist2_t dist2(half_t u, half_t v);
    dist2_t uu;
    dist2_t vv;
    uu = dist2_t'(u);  // widened first, so the product fits
    vv = dist2_t'(v);
    return uu * uu + vv * vv;
  endfunction : dist2

  function automatic half_t abs_h(half_t u);
    return (u < 0) ? -u : u;
  endfunction : abs_h

  // the main colour of a square, darker at the rim
  function automatic cidx_t check(logic sq, logic rim);
    return {1'b0, rim, ~rim, sq};  // 2, 3; at the rim 4, 5
  endfunction : check

  function automatic cidx_t img_pixel(img_id_t m, logic [SPR_PY_W-1:0] py, logic [SPR_PX_W-1:0] px);
    half_t  u;
    half_t  v;
    half_t  d1;  // |u| + |v|, halved: the diamond
    dist2_t r2;  // from the centre
    dist2_t s2;  // from the shine's centre, up and left
    cidx_t  c;
    u  = half_t'({px, 1'b0}) - half_t'(SPR_W - 1);
    v  = half_t'({py, 1'b0}) - half_t'(SPR_H - 1);
    d1 = (abs_h(u) >>> 1) + (abs_h(v) >>> 1);
    r2 = dist2(u, v);
    s2 = dist2(u + half_t'(26), v + half_t'(26));
    unique case (m)
      2'd0: begin  // ball: 8x8 squares, a dark rim, a shine
        if (r2 >= 63 * 63) begin
          c = TRANSPARENT;
        end
        else if (r2 >= 59 * 59) begin
          c = 4'd1;
        end
        else if (s2 < 10 * 10) begin
          c = 4'd6;
        end
        else begin
          c = check(px[3] ^ py[3], r2 >= 48 * 48);
        end
      end
      2'd1: begin  // ring: a hole in the middle shows what is behind
        if ((r2 >= 63 * 63) || (r2 < 30 * 30)) begin
          c = TRANSPARENT;
        end
        else if ((r2 >= 59 * 59) || (r2 < 34 * 34)) begin
          c = 4'd1;
        end
        else begin
          c = check(px[2] ^ py[2], 1'b0);
        end
      end
      2'd2: begin  // diamond: stripes
        if (d1 >= 31) begin
          c = TRANSPARENT;
        end
        else if (d1 >= 29) begin
          c = 4'd1;
        end
        else begin
          c = check(px[2] ^ py[2] ^ px[3], d1 >= 22);
        end
      end
      default: begin  // box: every pixel solid, a marker top left
        if ((px == '0) || (py == '0) || (px == '1) || (py == '1)) begin
          c = 4'd1;
        end
        else if ((px < 6'd10) && (py < 6'd10)) begin
          c = 4'd6;
        end
        else begin
          c = check(px[3] ^ py[3], 1'b1);
        end
      end
    endcase
    return c;
  endfunction : img_pixel

  //--------------------------------------
  // The motion: one axis, the position and the way it moves
  //--------------------------------------
  typedef struct packed {
    pos_t p;     // [12:1]
    logic back;  // [0]    1: left or up
  } axis_t;

  // v pixels along an axis; at an edge, stop there and turn back
  function automatic axis_t bounce(axis_t a, pos_t max, pos_t v);
    axis_t nx;
    nx = a;
    if (a.back == 1'b0) begin
      if (a.p >= max - v) begin
        nx.p    = max;
        nx.back = 1'b1;
      end
      else begin
        nx.p = a.p + v;
      end
    end
    else begin
      if (a.p <= v) begin
        nx.p    = '0;
        nx.back = 1'b0;
      end
      else begin
        nx.p = a.p - v;
      end
    end
    return nx;
  endfunction : bounce

  // each sprite its own speed, 1 to 4 pixels a frame, from 2 bits of its number
  function automatic pos_t speed(logic [1:0] k);
    return pos_t'(k) + 1'b1;
  endfunction : speed

  //--------------------------------------
  // The FSM
  //--------------------------------------
  state_e state;
  logic [2+SPR_PY_W+SPR_PX_W-1:0] c_img;  // {image, py, px}
  logic [5:0] c_pal;  // {palette, index}
  spr_id_t n;  // the sprite
  logic moving;  // 0: write the line-up as it is
  logic [$bits(axis_t)-1:0] ax_mem[SPR_N];  // LUT RAM, axis_t: each sprite's motion
  logic [$bits(axis_t)-1:0] ay_mem[SPR_N];
  pos_t x_p;  // sprite n's, this frame
  pos_t y_p;
  axis_t ax_next;
  axis_t ay_next;
  logic vblank_q;
  logic frame_start;  // vblank starts: a frame was shown

  assign frame_start = vblank & ~vblank_q;
  assign we          = 1'b1;  // it only writes

  // the line-up, or one step on from the kept position
  always_comb begin
    if (state == S_LINEUP) begin
      ax_next = '{p: pos_t'(int'(n) * X_GAP), back: n[2]};
      ay_next = '{p: pos_t'(Y_LINE), back: n[4]};
    end
    else if (moving == 1'b1) begin
      ax_next = bounce(axis_t'(ax_mem[n]), X_MAX, speed(n[3:2]));
      ay_next = bounce(axis_t'(ay_mem[n]), Y_MAX, speed(n[1:0]));
    end
    else begin
      ax_next = axis_t'(ax_mem[n]);
      ay_next = axis_t'(ay_mem[n]);
    end
  end

  always_ff @(posedge clk) begin
    if ((state == S_LINEUP) || (state == S_STEP)) begin
      ax_mem[n] <= ax_next;
      ay_mem[n] <= ay_next;
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state    <= S_IMAGE;
      c_img    <= '0;
      c_pal    <= '0;
      n        <= '0;
      moving   <= 1'b0;
      x_p      <= '0;
      y_p      <= '0;
      vblank_q <= 1'b0;
    end
    else begin
      vblank_q <= vblank;
      unique case (state)
        S_IMAGE: begin
          if (vblank == 1'b1) begin
            c_img <= c_img + 1'b1;
            if (c_img == '1) begin
              state <= S_PALETTE;
            end
          end
        end

        S_PALETTE: begin
          if (vblank == 1'b1) begin
            c_pal <= c_pal + 1'b1;
            if (c_pal == '1) begin
              state <= S_LINEUP;
            end
          end
        end

        S_LINEUP: begin
          n <= n + 1'b1;
          if (n == spr_id_t'(SPR_N - 1)) begin
            moving <= 1'b0;
            state  <= S_CLEAR;
          end
        end

        S_CLEAR: begin
          if (vblank == 1'b1) begin
            state <= S_STEP;  // n is 0 again
          end
        end

        S_STEP: begin
          x_p   <= ax_next.p;
          y_p   <= ay_next.p;
          state <= S_X;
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
            n     <= n + 1'b1;
            state <= (n == spr_id_t'(SPR_N - 1)) ? S_WAIT : S_STEP;
          end
        end

        S_WAIT: begin
          if ((frame_start == 1'b1) && (restart == 1'b1)) begin
            state <= S_LINEUP;
          end
          else if ((frame_start == 1'b1) && (pause == 1'b0)) begin
            moving <= 1'b1;
            state  <= S_STEP;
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
        addr  = IMG_BASE | spr_addr_t'(c_img);
        wdata = spr_data_t'(img_pixel(c_img[13:12], c_img[11:6], c_img[5:0]));
      end
      S_PALETTE: begin
        req   = vblank;
        addr  = pal_addr(c_pal[5:4], c_pal[3:0]);
        wdata = palette(c_pal[5:4], c_pal[3:0]);
      end
      S_CLEAR: begin
        req   = vblank;
        addr  = STATUS_ADDR;
        wdata = spr_data_t'(1);  // write 1 to clear
      end
      S_X: begin
        req   = vblank;
        addr  = reg_addr(n, REG_X);
        wdata = x_p;
      end
      S_Y: begin
        req   = vblank;
        addr  = reg_addr(n, REG_Y);
        wdata = y_p;
      end
      S_CTRL: begin
        req   = vblank;
        addr  = reg_addr(n, REG_CTRL);
        wdata = spr_data_t'(spr_ctrl_t'{pal: n[3:2], img: n[1:0], on: 1'b1});
      end
      default: begin  // S_LINEUP, S_STEP, S_WAIT
        req = 1'b0;
      end
    endcase
  end

endmodule : swarm_fsm

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
