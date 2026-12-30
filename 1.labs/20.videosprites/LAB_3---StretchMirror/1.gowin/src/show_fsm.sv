// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 3: a hardware writer for the sprite engine (no CPU). It
//   paints 8 images and 4 palettes once, then shows what ATTR does:
//
//     sprites 0..3   a box, mirrored four ways: its marker in each corner
//     sprites 4..8   balls x1, x2 across, x2 down, x2 both; a ring x4
//     sprite 9       Pac-Man, x2: he chomps (4 images, one CTRL write a
//                    step) and turns round by a mirror, not a new image
//     sprites 10, 11 two balls x2: 10 in front of the tiles, 11 behind
//
//   Each frame it writes all 32 sprites, 4 registers each:
//     S_IMAGE    every pixel of the 8 images, painted a clock ahead
//     S_PALETTE  the 4 palettes, 16 entries each
//     S_KEY      BGKEY: lab 3's background colour
//     S_X, S_Y, S_CTRL, S_ATTR   sprite n's registers; then n + 1
//     S_WAIT     the next frame's blanking: the movers take a step
//
//   It writes only while vblank is 1, so a frame never shows half a move.
//   behind_all puts every sprite behind the tiles; pause stops the motion
//   and the chomping.
//==========================================================================

module show_fsm
  import hdmi_pkg::*;
  import spr_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_RB2  // the screen to move in
) (
    input  logic      clk,
    input  logic      srst_n,
    input  logic      vblank,      // from the sprite engine: write now
    input  logic      pause,       // 1: the sprites stay
    input  logic      behind_all,  // 1: every sprite behind the tiles

    output logic      req,         // to the sprite engine's bus
    output logic      we,
    output spr_addr_t addr,
    output spr_data_t wdata
);

  localparam vmode_t T = vmode(MODE);
  localparam pos_t X_MAX = pos_t'(int'(T.h.active) - 2 * SPR_W);  // a x2 sprite's right edge
  localparam pos_t Y_MAX = pos_t'(int'(T.v.active) - 2 * SPR_H);  // and its bottom edge
  localparam pos_t PAC_Y = 12'd360;  // Pac-Man's row
  localparam pos_t PAC_V = 12'd4;  // his speed, pixels a frame
  localparam img_id_t PAC_IMG = 3'd4;  // his first image: the mouth shut

  typedef enum logic [2:0] {
    S_IMAGE   = 3'd0,
    S_PALETTE = 3'd1,
    S_KEY     = 3'd2,
    S_X       = 3'd3,
    S_Y       = 3'd4,
    S_CTRL    = 3'd5,
    S_ATTR    = 3'd6,
    S_WAIT    = 3'd7
  } state_e;

  //--------------------------------------
  // The palettes, as part 2's. Colour indexes, the same in each image:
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

  // Pac-Man's mouth, open k of 3, to the right: 4|v| < k u
  function automatic logic mouth(half_t u, half_t v, logic [1:0] k);
    dist2_t ku;
    ku = '0;
    if (k[0] == 1'b1) begin
      ku = ku + dist2_t'(u);
    end
    if (k[1] == 1'b1) begin
      ku = ku + (dist2_t'(u) <<< 1);
    end
    return (u > 0) & ((dist2_t'(abs_h(v)) <<< 2) < ku);
  endfunction : mouth

  function automatic cidx_t img_pixel(img_id_t m, logic [SPR_PY_W-1:0] py, logic [SPR_PX_W-1:0] px);
    half_t  u;
    half_t  v;
    half_t  d1;  // |u| + |v|, halved: the diamond
    dist2_t r2;  // from the centre
    dist2_t s2;  // from the shine's centre, up and left
    dist2_t e2;  // from Pac-Man's eye
    cidx_t  c;
    u  = half_t'({px, 1'b0}) - half_t'(SPR_W - 1);
    v  = half_t'({py, 1'b0}) - half_t'(SPR_H - 1);
    d1 = (abs_h(u) >>> 1) + (abs_h(v) >>> 1);
    r2 = dist2(u, v);
    s2 = dist2(u + half_t'(26), v + half_t'(26));
    e2 = dist2(u - half_t'(8), v + half_t'(34));
    if (m[2] == 1'b1) begin  // Pac-Man, the mouth open m[1:0] of 3
      if ((r2 >= 63 * 63) || mouth(u, v, m[1:0])) begin
        c = TRANSPARENT;
      end
      else if ((r2 >= 59 * 59) || (e2 < 7 * 7)) begin
        c = 4'd1;
      end
      else begin
        c = 4'd3;
      end
    end
    else begin
      unique case (m[1:0])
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
    end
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

  //--------------------------------------
  // The show: sprite n's registers, from the movers
  //--------------------------------------
  axis_t       pac_x;  // Pac-Man, across only
  logic  [2:0] chomp;  // his step: images 4, 5, 6, 7, 6, 5
  logic  [1:0] chomp_div;  // frames a step: 4
  axis_t       a_x;  // ball 10, in front
  axis_t       a_y;
  axis_t       b_x;  // ball 11, behind
  axis_t       b_y;

  function automatic spr_attr_t attr_of(logic hf, logic vf, scale_t xs, scale_t ys, logic bh);
    return '{behind: bh, ys: ys, xs: xs, vflip: vf, hflip: hf};
  endfunction : attr_of

  spr_id_t   n;  // the sprite written, and its registers:
  pos_t      sr_x;
  pos_t      sr_y;
  spr_ctrl_t sr_ctrl;
  spr_attr_t sr_attr;

  always_comb begin
    sr_x    = '0;  // sprites 12..31: off
    sr_y    = '0;
    sr_ctrl = '0;
    sr_attr = '0;
    if (n < spr_id_t'(4)) begin  // the mirrored boxes
      sr_x    = pos_t'(40 + 96 * int'(n));
      sr_y    = 12'd40;
      sr_ctrl = '{pal: n[1:0], img: 3'd3, on: 1'b1};
      sr_attr = attr_of(n[0], n[1], 2'd0, 2'd0, 1'b0);
    end
    else begin
      unique case (n)
        5'd4: begin  // a ball, x1
          sr_x    = 12'd440;
          sr_y    = 12'd40;
          sr_ctrl = '{pal: 2'd0, img: 3'd0, on: 1'b1};
          sr_attr = attr_of(1'b0, 1'b0, 2'd0, 2'd0, 1'b0);
        end
        5'd5: begin  // x2 across
          sr_x    = 12'd528;
          sr_y    = 12'd40;
          sr_ctrl = '{pal: 2'd1, img: 3'd0, on: 1'b1};
          sr_attr = attr_of(1'b0, 1'b0, 2'd1, 2'd0, 1'b0);
        end
        5'd6: begin  // x2 down
          sr_x    = 12'd680;
          sr_y    = 12'd40;
          sr_ctrl = '{pal: 2'd2, img: 3'd0, on: 1'b1};
          sr_attr = attr_of(1'b0, 1'b0, 2'd0, 2'd1, 1'b0);
        end
        5'd7: begin  // x2 both
          sr_x    = 12'd768;
          sr_y    = 12'd40;
          sr_ctrl = '{pal: 2'd3, img: 3'd0, on: 1'b1};
          sr_attr = attr_of(1'b0, 1'b0, 2'd1, 2'd1, 1'b0);
        end
        5'd8: begin  // a ring, x4: 256 x 256
          sr_x    = 12'd960;
          sr_y    = 12'd40;
          sr_ctrl = '{pal: 2'd0, img: 3'd1, on: 1'b1};
          sr_attr = attr_of(1'b0, 1'b0, 2'd2, 2'd2, 1'b0);
        end
        5'd9: begin  // Pac-Man: left is right, mirrored
          sr_x    = pac_x.p;
          sr_y    = PAC_Y;
          sr_ctrl = '{pal: 2'd1, img: PAC_IMG + ((chomp < 3'd4) ? chomp : 3'd6 - chomp), on: 1'b1};
          sr_attr = attr_of(pac_x.back, 1'b0, 2'd1, 2'd1, 1'b0);
        end
        5'd10: begin  // a ball in front of the tiles
          sr_x    = a_x.p;
          sr_y    = a_y.p;
          sr_ctrl = '{pal: 2'd0, img: 3'd0, on: 1'b1};
          sr_attr = attr_of(1'b0, 1'b0, 2'd1, 2'd1, 1'b0);
        end
        5'd11: begin  // and one behind
          sr_x    = b_x.p;
          sr_y    = b_y.p;
          sr_ctrl = '{pal: 2'd1, img: 3'd0, on: 1'b1};
          sr_attr = attr_of(1'b0, 1'b0, 2'd1, 2'd1, 1'b1);
        end
        default: begin
          sr_ctrl = '0;
        end
      endcase
    end
    sr_attr.behind = sr_attr.behind | behind_all;
  end

  //--------------------------------------
  // The FSM
  //--------------------------------------
  typedef logic [3+SPR_PY_W+SPR_PX_W-1:0] img_cnt_t;  // {image, py, px}

  state_e         state;
  img_cnt_t       c_img;  // the image pixel painted next
  img_cnt_t       wr_img;  // the one written now
  cidx_t          paint_q;  // and its colour index, a clock ahead
  logic           primed;  // paint_q holds wr_img's pixel
  logic     [5:0] c_pal;  // {palette, index}
  logic           vblank_q;
  logic           frame_start;  // vblank starts: a frame was shown

  assign frame_start = vblank & ~vblank_q;
  assign we          = 1'b1;  // it only writes

  // the painter, a clock ahead of its write: the squares are slow
  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      paint_q <= TRANSPARENT;
    end
    else if ((state == S_IMAGE) && ((primed == 1'b0) || (vblank == 1'b1))) begin
      paint_q <= img_pixel(c_img[14:12], c_img[11:6], c_img[5:0]);
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state     <= S_IMAGE;
      c_img     <= '0;
      wr_img    <= '0;
      primed    <= 1'b0;
      c_pal     <= '0;
      n         <= '0;
      vblank_q  <= 1'b0;
      pac_x     <= '{p: 12'd0, back: 1'b0};
      chomp     <= '0;
      chomp_div <= '0;
      a_x       <= '{p: 12'd200, back: 1'b0};
      a_y       <= '{p: 12'd500, back: 1'b0};
      b_x       <= '{p: 12'd900, back: 1'b1};
      b_y       <= '{p: 12'd420, back: 1'b0};
    end
    else begin
      vblank_q <= vblank;
      unique case (state)
        S_IMAGE: begin
          if ((primed == 1'b0) || (vblank == 1'b1)) begin
            primed <= 1'b1;  // the first pixel painted, not written
            wr_img <= c_img;
            c_img  <= c_img + 1'b1;
            if ((primed == 1'b1) && (wr_img == '1)) begin
              state <= S_PALETTE;
            end
          end
        end

        S_PALETTE: begin
          if (vblank == 1'b1) begin
            c_pal <= c_pal + 1'b1;
            if (c_pal == '1) begin
              state <= S_KEY;
            end
          end
        end

        S_KEY: begin
          if (vblank == 1'b1) begin
            state <= S_X;  // n is 0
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
            state <= S_ATTR;
          end
        end

        S_ATTR: begin
          if (vblank == 1'b1) begin
            n     <= n + 1'b1;
            state <= (n == spr_id_t'(SPR_N - 1)) ? S_WAIT : S_X;
          end
        end

        S_WAIT: begin
          if (frame_start == 1'b1) begin
            if (pause == 1'b0) begin
              pac_x     <= bounce(pac_x, X_MAX, PAC_V);
              chomp_div <= chomp_div + 1'b1;
              if (chomp_div == '1) begin
                chomp <= (chomp == 3'd5) ? 3'd0 : chomp + 1'b1;
              end
              a_x <= bounce(a_x, X_MAX, 12'd3);
              a_y <= bounce(a_y, Y_MAX, 12'd2);
              b_x <= bounce(b_x, X_MAX, 12'd2);
              b_y <= bounce(b_y, Y_MAX, 12'd3);
            end
            state <= S_X;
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
        req   = vblank & primed;
        addr  = IMG_BASE | spr_addr_t'(wr_img);
        wdata = spr_data_t'(paint_q);
      end
      S_PALETTE: begin
        req   = vblank;
        addr  = pal_addr(c_pal[5:4], c_pal[3:0]);
        wdata = palette(c_pal[5:4], c_pal[3:0]);
      end
      S_KEY: begin
        req   = vblank;
        addr  = BGKEY_ADDR;
        wdata = 12'h112;  // lab 3's background, dark blue
      end
      S_X: begin
        req   = vblank;
        addr  = reg_addr(n, REG_X);
        wdata = sr_x;
      end
      S_Y: begin
        req   = vblank;
        addr  = reg_addr(n, REG_Y);
        wdata = sr_y;
      end
      S_CTRL: begin
        req   = vblank;
        addr  = reg_addr(n, REG_CTRL);
        wdata = spr_data_t'(sr_ctrl);
      end
      S_ATTR: begin
        req   = vblank;
        addr  = reg_addr(n, REG_ATTR);
        wdata = spr_data_t'(sr_attr);
      end
      default: begin  // S_WAIT
        req = 1'b0;
      end
    endcase
  end

endmodule : show_fsm

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
