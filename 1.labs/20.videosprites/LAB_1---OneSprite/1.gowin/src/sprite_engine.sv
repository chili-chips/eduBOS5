// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 1: a sprite engine with one sprite. It sits between the
//   fake frame buffer and hdmi_backend: the tile's pixel comes in, the
//   sprite's pixel goes out over it, where the sprite is and not
//   transparent.
//
//   Video side, one pixel per clock, LAT = 2 clocks, as the frame buffer:
//     clock 0  the position LAT pixels ahead; is it on the sprite? Its
//              pixel's address in the image RAM
//     clock 1  the image RAM gives the colour index
//     clock 2  the palette gives its colour; pix = sprite or tile
//   So pix belongs to x, y in the same clock, as the backend wants it.
//
//   The on-sprite test is one subtract per axis: dx = x - X. Unsigned,
//   a pixel left of the sprite wraps to a big number, so dx < 64 is the
//   whole test. The same wrap makes a negative X work.
//
//   Writer side: one bus port, the map of spr_pkg. One access per clock,
//   no wait states; read data the next clock. Update in the blanking: a
//   write while the frame buffer's vblank is 1 shows whole in the next
//   frame.
//
//   Memories: the image, 4096 x 4 bit, a block RAM, true dual-port (port
//   A the bus's, port B the video's); the palette, 16 x 12 bit, LUT RAM.
//==========================================================================

module sprite_engine
  import hdmi_pkg::*;
  import spr_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_RB2  // the backend's
) (
    input  logic      clk,       // the pixel clock
    input  logic      srst_n,    // reset, synchronized to clk

    // video side
    input  pos_t      x,         // the position hdmi_backend paints
    input  pos_t      y,
    input  pix_t      tile_pix,  // the frame buffer's pixel for x, y
    output pix_t      pix,       // to hdmi_backend: the sprite over the tile

    // writer side: the bus
    input  logic      req,       // one access per clock
    input  logic      we,        // 1 write, 0 read
    input  spr_addr_t addr,      // word address
    input  spr_data_t wdata,
    output spr_data_t rdata      // the clock after a read
);

  localparam vmode_t T      = vmode(MODE);
  localparam int     HT     = int'(T.h.total);
  localparam int     VT     = int'(T.v.total);
  localparam int     HA     = int'(T.h.active);
  localparam int     VA     = int'(T.v.active);
  localparam int     LAT    = 2;                    // clocks from x, y to pix
  localparam int     IMG_AW = SPR_PY_W + SPR_PX_W;

  //--------------------------------------
  // The bus: which part an address is
  //--------------------------------------
  typedef enum logic [1:0] {
    PART_REG  = 2'd0,
    PART_PAL  = 2'd1,
    PART_IMG  = 2'd2,
    PART_NONE = 2'd3
  } part_e;

  part_e part;

  always_comb begin
    if (addr[12] == 1'b1) begin
      part = PART_IMG;
    end
    else if (addr[11:4] == 8'h01) begin
      part = PART_PAL;
    end
    else if ((addr[11:4] == 8'h00) && (addr[3:2] == 2'b00) && (addr[1:0] != 2'd3)) begin
      part = PART_REG;
    end
    else begin
      part = PART_NONE;
    end
  end

  logic img_wr;
  logic pal_wr;
  logic reg_wr;

  assign img_wr = req & we & (part == PART_IMG);
  assign pal_wr = req & we & (part == PART_PAL);
  assign reg_wr = req & we & (part == PART_REG);

  //--------------------------------------
  // The registers
  //--------------------------------------
  spr_regs_t regs;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      regs <= '0;  // off
    end
    else if (reg_wr == 1'b1) begin
      unique case (spr_reg_e'(addr[1:0]))
        REG_X:   regs.x <= wdata;
        REG_Y:   regs.y <= wdata;
        default: regs.on <= wdata[0];  // REG_CTRL
      endcase
    end
  end

  //--------------------------------------
  // The memories
  //--------------------------------------
  cidx_t   img_mem     [ 1 << IMG_AW];  // {py, px}
  rgb444_t pal_mem     [SPR_N_COLORS];
  cidx_t   img_a_rdata;
  rgb444_t pal_a_rdata;

  // image, port A: the bus writes, else reads
  always_ff @(posedge clk) begin
    if ((req == 1'b1) && (part == PART_IMG)) begin
      if (we == 1'b1) begin
        img_mem[addr[IMG_AW-1:0]] <= cidx_t'(wdata);
      end
      else begin
        img_a_rdata <= img_mem[addr[IMG_AW-1:0]];
      end
    end
  end

  // palette: the bus writes; the bus and the video read
  always_ff @(posedge clk) begin
    if (pal_wr == 1'b1) begin
      pal_mem[addr[3:0]] <= wdata;
    end
  end

  always_ff @(posedge clk) begin
    if ((req == 1'b1) && (we == 1'b0) && (part == PART_PAL)) begin
      pal_a_rdata <= pal_mem[addr[3:0]];
    end
  end

  // read data: the part of the read, one clock later
  part_e     rd_part;
  spr_data_t rd_reg;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      rd_part <= PART_NONE;
      rd_reg  <= '0;
    end
    else if ((req == 1'b1) && (we == 1'b0)) begin
      rd_part <= part;
      unique case (spr_reg_e'(addr[1:0]))
        REG_X:   rd_reg <= regs.x;
        REG_Y:   rd_reg <= regs.y;
        default: rd_reg <= spr_data_t'(regs.on);
      endcase
    end
  end

  always_comb begin
    unique case (rd_part)
      PART_REG: rdata = rd_reg;
      PART_PAL: rdata = pal_a_rdata;
      PART_IMG: rdata = spr_data_t'(img_a_rdata);
      default:  rdata = '0;
    endcase
  end

  //--------------------------------------
  // Video, clock 0: the position LAT pixels ahead. Past the end of a
  // line it is the start of the next one
  //--------------------------------------
  pos_t xa;
  pos_t ya;

  always_comb begin
    if (x >= pos_t'(HT - LAT)) begin
      xa = x - pos_t'(HT - LAT);
      ya = (y == pos_t'(VT - 1)) ? '0 : y + 1'b1;
    end
    else begin
      xa = x + pos_t'(LAT);
      ya = y;
    end
  end

  // on the sprite: dx, dy from its top left corner, both inside it
  pos_t dx;
  pos_t dy;
  logic on_screen;
  logic hit;

  assign dx        = xa - regs.x;
  assign dy        = ya - regs.y;
  assign on_screen = (xa < pos_t'(HA)) & (ya < pos_t'(VA));
  assign hit       = regs.on & on_screen & (dx < pos_t'(SPR_W)) & (dy < pos_t'(SPR_H));

  //--------------------------------------
  // Clock 1: the colour index. Clock 2: its colour. A bus write to the
  // image wins its clock; it comes in the blanking, so no pixel is lost
  //--------------------------------------
  cidx_t   idx;
  rgb444_t rgb;
  logic    hit_q;
  logic    show;  // clock 2: the sprite's pixel, not the tile's

  always_ff @(posedge clk) begin
    if (img_wr == 1'b0) begin
      idx <= img_mem[{dy[SPR_PY_W-1:0], dx[SPR_PX_W-1:0]}];
    end
  end

  always_ff @(posedge clk) begin
    rgb <= pal_mem[idx];
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      hit_q <= 1'b0;
      show  <= 1'b0;
    end
    else begin
      hit_q <= hit;
      show  <= hit_q & (idx != TRANSPARENT);
    end
  end

  assign pix = (show == 1'b1) ? to_pix(rgb) : tile_pix;

endmodule : sprite_engine

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
