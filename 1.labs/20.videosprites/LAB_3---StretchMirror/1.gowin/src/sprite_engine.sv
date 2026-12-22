// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 3: part 2's engine, with stretch, mirror, 8 images and a
//   place over or under the tiles. It sits between the fake frame buffer
//   and hdmi_backend: the tile's pixel comes in, the sprites' pixel goes
//   out over it, or under it.
//
//   Three line buffers, as in part 2: one shown, one drawn by the fetch
//   for the next line, one cleared. They move on a job at each line end.
//
//   Fetch, during each line, for the next one:
//     F_SCAN  32 clocks: which sprites cross the next line? A sprite x2
//             or x4 tall crosses 128 or 256 lines. The first by number go
//             into the slot list while two limits hold: LINE_MAX sprites,
//             and BUDGET clocks of drawing. A sprite past the first sets
//             overflow, past the second time over. Both sticky
//     F_LOAD  1 clock per slot: the sprite's X, its image row, its look
//     F_DRAW  64, 128 or 256 clocks per slot, one per screen pixel: its
//             pixels into the line buffer; a transparent one is not written
//   Stretch and mirror are all in the image address. Screen pixel dx of a
//   sprite x4 across is image pixel dx / 4; mirrored, 63 minus that. The
//   same down the sprite, for its row. The slots are drawn last to first:
//   sprite 0 lands on top, the painter's way.
//
//   Video side, one pixel per clock, LAT = 2 clocks, as the frame buffer:
//     clock 0  the position LAT pixels ahead: read the shown line buffer
//     clock 1  the palette gives the colour
//     clock 2  pix = sprite or tile. A sprite behind the tiles shows only
//              where the tile's pixel is BGKEY, the background colour
//   The front sprite decides alone, as on the VIC-II: a sprite behind the
//   tiles, in front of another, hides that one too, where a tile covers it.
//
//   Writer side: one bus port, the map of spr_pkg. One access per clock,
//   no wait states; read data the next clock. Update while vblank is 1.
//
//   Memories:
//     block RAM  the images, 8 x 4096 x 4 bit, true dual-port (the bus,
//                the fetch); the line buffers, 3 x 2048 x 7 bit (part 2's
//                line_buffer)
//     LUT RAM    X, Y, CTRL, ATTR, 32 deep; the palettes, 64 x 12 bit; the
//                slot list, 16 x 5 bit
//==========================================================================

module sprite_engine
  import hdmi_pkg::*;
  import spr_pkg::*;
#(
    parameter video_mode_e MODE     = MODE_1280X720_RB2,  // the backend's
    parameter int          LINE_MAX = 16                  // sprites drawn per line
) (
    input  logic      clk,        // the pixel clock
    input  logic      srst_n,     // reset, synchronized to clk

    // video side
    input  pos_t      x,          // the position hdmi_backend paints
    input  pos_t      y,
    input  pix_t      tile_pix,   // the frame buffer's pixel for x, y
    output pix_t      pix,        // to hdmi_backend: the sprites and the tile
    output logic      vblank,     // 1: write now, it shows in the next frame
    output logic      overflow,   // STATUS.overflow, for an LED
    output logic      time_over,  // STATUS.time over, for an LED

    // writer side: the bus
    input  logic      req,        // one access per clock
    input  logic      we,         // 1 write, 0 read
    input  spr_addr_t addr,       // word address
    input  spr_data_t wdata,
    output spr_data_t rdata       // the clock after a read
);

  localparam vmode_t T      = vmode(MODE);
  localparam int     HT     = int'(T.h.total);
  localparam int     VT     = int'(T.v.total);
  localparam int     HA     = int'(T.h.active);
  localparam int     VA     = int'(T.v.active);
  localparam int     LAT    = 2;                                         // clocks from x, y to pix
  localparam int     IMG_AW = $clog2(SPR_N_IMGS) + SPR_PY_W + SPR_PX_W;  // {image, py, px}
  localparam int     LB_AW  = $clog2(HA);                                // a line buffer: 2048 deep
  localparam int     CNT_W  = $clog2(LINE_MAX + 1);                      // 0..LINE_MAX
  localparam int     SLOT_W = $clog2(LINE_MAX);
  localparam int     BUDGET = HT - SPR_N - 8;                            // draw clocks a line
  localparam int     USED_W = $clog2(BUDGET + 1);
  localparam int     COST_W = SPR_DX_W + 1;                              // 1 + 256 at most

  //--------------------------------------
  // The bus: which part an address is
  //--------------------------------------
  typedef enum logic [2:0] {
    PART_REG    = 3'd0,
    PART_STATUS = 3'd1,
    PART_BGKEY  = 3'd2,
    PART_PAL    = 3'd3,
    PART_IMG    = 3'd4,
    PART_NONE   = 3'd5
  } part_e;

  part_e    part;
  spr_id_t  bus_n;  // the sprite of a register access
  spr_reg_e bus_r;  // and which register

  assign bus_n = addr[2+:SPR_N_W];
  assign bus_r = spr_reg_e'(addr[1:0]);

  always_comb begin
    if (addr[15] == 1'b1) begin
      part = PART_IMG;
    end
    else if (addr[14:7] == 8'h00) begin
      part = PART_REG;
    end
    else if (addr == STATUS_ADDR) begin
      part = PART_STATUS;
    end
    else if (addr == BGKEY_ADDR) begin
      part = PART_BGKEY;
    end
    else if (addr[14:6] == 9'h004) begin
      part = PART_PAL;
    end
    else begin
      part = PART_NONE;
    end
  end

  logic bus_rd;
  logic img_wr;
  logic reg_wr;
  logic status_wr;
  logic bgkey_wr;

  assign bus_rd    = req & ~we;
  assign img_wr    = req & we & (part == PART_IMG);
  assign reg_wr    = req & we & (part == PART_REG);
  assign status_wr = req & we & (part == PART_STATUS);
  assign bgkey_wr  = req & we & (part == PART_BGKEY);

  //--------------------------------------
  // The registers: X, Y, the look and ATTR in LUT RAM; on in flops, off
  // after reset. BGKEY in flops
  //--------------------------------------
  pos_t                x_mem   [SPR_N];
  pos_t                y_mem   [SPR_N];
  logic    [      4:0] look_mem[SPR_N];  // look_t; Gowin finds no RAM in a struct array
  logic    [      6:0] attr_mem[SPR_N];  // spr_attr_t
  logic    [SPR_N-1:0] on_q;
  rgb444_t             bgkey;

  always_ff @(posedge clk) begin
    if ((reg_wr == 1'b1) && (bus_r == REG_X)) begin
      x_mem[bus_n] <= wdata;
    end
  end

  always_ff @(posedge clk) begin
    if ((reg_wr == 1'b1) && (bus_r == REG_Y)) begin
      y_mem[bus_n] <= wdata;
    end
  end

  always_ff @(posedge clk) begin
    if ((reg_wr == 1'b1) && (bus_r == REG_CTRL)) begin
      look_mem[bus_n] <= wdata[5:1];
    end
  end

  always_ff @(posedge clk) begin
    if ((reg_wr == 1'b1) && (bus_r == REG_ATTR)) begin
      attr_mem[bus_n] <= wdata[6:0];
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      on_q  <= '0;
      bgkey <= '0;
    end
    else begin
      if ((reg_wr == 1'b1) && (bus_r == REG_CTRL)) begin
        on_q[bus_n] <= wdata[0];
      end
      if (bgkey_wr == 1'b1) begin
        bgkey <= wdata;
      end
    end
  end

  //--------------------------------------
  // The images and the palettes
  //--------------------------------------
  cidx_t   img_mem     [              1 << IMG_AW];  // {image, py, px}
  rgb444_t pal_mem     [SPR_N_PALS * SPR_N_COLORS];  // {palette, index}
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

  // palettes: the bus writes, else reads; the video reads
  always_ff @(posedge clk) begin
    if ((req == 1'b1) && (part == PART_PAL)) begin
      if (we == 1'b1) begin
        pal_mem[addr[5:0]] <= wdata;
      end
      else begin
        pal_a_rdata <= pal_mem[addr[5:0]];
      end
    end
  end

  //--------------------------------------
  // Bus reads: the part of the read, one clock later
  //--------------------------------------
  part_e     rd_part;
  spr_data_t reg_word;  // the register a read picks
  spr_data_t rd_reg;

  always_comb begin
    if (part == PART_STATUS) begin
      reg_word = spr_data_t'({time_over, overflow});
    end
    else if (part == PART_BGKEY) begin
      reg_word = bgkey;
    end
    else begin
      unique case (bus_r)
        REG_X:    reg_word = x_mem[bus_n];
        REG_Y:    reg_word = y_mem[bus_n];
        REG_CTRL: reg_word = spr_data_t'({look_mem[bus_n], on_q[bus_n]});
        default:  reg_word = spr_data_t'(attr_mem[bus_n]);  // REG_ATTR
      endcase
    end
  end

  always_ff @(posedge clk) begin
    if ((bus_rd == 1'b1) && ((part == PART_REG) || (part == PART_STATUS) || (part == PART_BGKEY)))
    begin
      rd_reg <= reg_word;
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      rd_part <= PART_NONE;
    end
    else if (bus_rd == 1'b1) begin
      rd_part <= part;
    end
  end

  always_comb begin
    unique case (rd_part)
      PART_REG:    rdata = rd_reg;
      PART_STATUS: rdata = rd_reg;
      PART_BGKEY:  rdata = rd_reg;
      PART_PAL:    rdata = pal_a_rdata;
      PART_IMG:    rdata = spr_data_t'(img_a_rdata);
      default:     rdata = '0;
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

  logic on_screen;
  logic line_start;  // the first clock of line ya: the fetch starts
  logic line_end;  // its last: the line buffers swap
  pos_t next_line;  // the line the fetch draws

  assign on_screen  = (xa < pos_t'(HA)) & (ya < pos_t'(VA));
  assign line_start = (xa == '0);
  assign line_end   = (xa == pos_t'(HT - 1));
  assign next_line  = (ya == pos_t'(VT - 1)) ? '0 : ya + 1'b1;

  // the three line buffers' jobs in this line, by buffer number
  typedef logic [1:0] lb_id_t;

  function automatic lb_id_t lb_next(lb_id_t i);
    return (i == 2'd2) ? 2'd0 : i + 1'b1;
  endfunction : lb_next

  lb_id_t shown;  // read by the video
  lb_id_t drawn;  // written by the fetch, for the next line
  lb_id_t cleared;  // shown the line before, now cleared
  logic   ready;  // all three cleared once since reset

  assign drawn   = lb_next(shown);
  assign cleared = lb_next(drawn);

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      shown  <= '0;
      ready  <= 1'b0;
      vblank <= 1'b0;
    end
    else begin
      if (line_end == 1'b1) begin
        shown <= drawn;  // so drawn becomes cleared's, cleared shown's
      end
      if (ya == pos_t'(VA)) begin
        ready <= 1'b1;  // 720 lines cleared by now
      end
      vblank <= (ya >= pos_t'(VA)) & (ya < pos_t'(VT - 1));
    end
  end

  //--------------------------------------
  // The fetch: scan, then draw slot by slot, last to first
  //--------------------------------------
  typedef enum logic [1:0] {
    F_IDLE = 2'd0,
    F_SCAN = 2'd1,
    F_LOAD = 2'd2,
    F_DRAW = 2'd3
  } fetch_e;

  fetch_e fstate;
  spr_id_t scan_n;  // the sprite scanned
  logic [CNT_W-1:0] count;  // sprites kept for the line
  logic [USED_W-1:0] used;  // their draw clocks
  logic [SLOT_W-1:0] slot;  // the slot drawn
  spr_id_t slot_mem[LINE_MAX];  // the sprites kept, by number
  pos_t target;  // the line drawn
  logic [SPR_DX_W-1:0] dx;  // the screen pixel drawn, across the sprite

  // the sprite drawn: where, which image row, how
  pos_t cur_x;
  logic [SPR_PY_W-1:0] cur_py;
  look_t cur_look;
  logic cur_hflip;
  logic [1:0] cur_xsh;  // its stretch across, as a shift
  logic [SPR_DX_W-1:0] cur_last;  // its last dx: 63, 127 or 255
  logic cur_behind;

  // the fetch reads the registers of one sprite at a time
  spr_id_t vid;
  spr_attr_t v_attr;
  logic [1:0] v_xsh;
  logic [1:0] v_ysh;
  pos_t v_x;
  pos_t v_dy;  // the target line from the sprite's top
  logic [SPR_PY_W-1:0] v_row;  // the image row, mirror aside
  logic [COST_W-1:0] v_cost;  // its draw clocks: 1 to load, a clock a pixel
  logic hit;  // the sprite crosses the target line
  logic room;  // a slot is free
  logic fits;  // its clocks fit the budget
  logic keep;  // so it is drawn

  assign vid    = (fstate == F_LOAD) ? slot_mem[slot] : scan_n;
  assign v_attr = spr_attr_t'(attr_mem[vid]);
  assign v_xsh  = scale_sh(v_attr.xs);
  assign v_ysh  = scale_sh(v_attr.ys);
  assign v_x    = x_mem[vid];
  assign v_dy   = target - y_mem[vid];
  assign v_row  = SPR_PY_W'(v_dy >> v_ysh);
  assign v_cost = (COST_W'(SPR_W) << v_xsh) + 1'b1;
  assign hit    = on_q[vid] & (v_dy < (pos_t'(SPR_H) << v_ysh));
  assign room   = (count < CNT_W'(LINE_MAX));
  assign fits   = ((USED_W + 1)'(used) + (USED_W + 1)'(v_cost)) <= (USED_W + 1)'(BUDGET);
  assign keep   = hit & room & fits;

  always_ff @(posedge clk) begin
    if ((fstate == F_SCAN) && (keep == 1'b1)) begin
      slot_mem[count[SLOT_W-1:0]] <= scan_n;
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      fstate     <= F_IDLE;
      scan_n     <= '0;
      count      <= '0;
      used       <= '0;
      slot       <= '0;
      target     <= '0;
      dx         <= '0;
      cur_x      <= '0;
      cur_py     <= '0;
      cur_look   <= '0;
      cur_hflip  <= 1'b0;
      cur_xsh    <= '0;
      cur_last   <= '0;
      cur_behind <= 1'b0;
      overflow   <= 1'b0;
      time_over  <= 1'b0;
    end
    else begin
      if ((status_wr == 1'b1) && (wdata[0] == 1'b1)) begin
        overflow <= 1'b0;  // write 1 to clear
      end
      if ((status_wr == 1'b1) && (wdata[1] == 1'b1)) begin
        time_over <= 1'b0;
      end
      unique case (fstate)
        F_IDLE: begin
          if ((line_start == 1'b1) && (next_line < pos_t'(VA))) begin
            target <= next_line;
            scan_n <= '0;
            count  <= '0;
            used   <= '0;
            fstate <= F_SCAN;
          end
        end

        F_SCAN: begin
          if (keep == 1'b1) begin
            count <= count + 1'b1;
            used  <= used + USED_W'(v_cost);
          end
          else if ((hit == 1'b1) && (room == 1'b0)) begin
            overflow <= 1'b1;  // one sprite too many: not drawn
          end
          else if (hit == 1'b1) begin
            time_over <= 1'b1;  // too many clocks: not drawn
          end
          scan_n <= scan_n + 1'b1;
          if (scan_n == spr_id_t'(SPR_N - 1)) begin
            if ((count == '0) && (keep == 1'b0)) begin
              fstate <= F_IDLE;  // an empty line
            end
            else begin
              slot   <= (keep == 1'b1) ? SLOT_W'(count) : SLOT_W'(count - 1'b1);
              fstate <= F_LOAD;
            end
          end
        end

        F_LOAD: begin
          cur_x      <= v_x;
          cur_py     <= (v_attr.vflip == 1'b1) ? ~v_row : v_row;
          cur_look   <= look_t'(look_mem[vid]);
          cur_hflip  <= v_attr.hflip;
          cur_xsh    <= v_xsh;
          cur_last   <= SPR_DX_W'(v_cost - 2'd2);
          cur_behind <= v_attr.behind;
          dx         <= '0;
          fstate     <= F_DRAW;
        end

        F_DRAW: begin
          dx <= dx + 1'b1;
          if (dx == cur_last) begin
            if (slot == '0) begin
              fstate <= F_IDLE;  // sprite 0's slot was the last
            end
            else begin
              slot   <= slot - 1'b1;
              fstate <= F_LOAD;
            end
          end
        end

        default: begin
          fstate <= F_IDLE;
        end
      endcase
    end
  end

  //--------------------------------------
  // Draw: the image read, then one clock later the write. The image
  // pixel of screen pixel dx: dx shifted by the stretch, then mirrored. A
  // transparent pixel or one off the screen is not written. A bus write
  // to the images wins its clock; it comes in the blanking, so none is lost
  //--------------------------------------
  logic    [SPR_PX_W-1:0] dx_img;  // dx in image pixels
  logic    [SPR_PX_W-1:0] img_px;
  cidx_t                  draw_idx;  // the image's pixel
  logic                   draw_go;  // a pixel of the sprite, in draw_x
  pos_t                   draw_x;
  pal_id_t                draw_pal;
  logic                   draw_behind;
  logic                   draw_we;

  assign dx_img = SPR_PX_W'(dx >> cur_xsh);
  assign img_px = (cur_hflip == 1'b1) ? ~dx_img : dx_img;

  always_ff @(posedge clk) begin
    if ((fstate == F_DRAW) && (img_wr == 1'b0)) begin
      draw_idx <= img_mem[{cur_look.img, cur_py, img_px}];
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      draw_go     <= 1'b0;
      draw_x      <= '0;
      draw_pal    <= '0;
      draw_behind <= 1'b0;
    end
    else begin
      draw_go     <= (fstate == F_DRAW);
      draw_x      <= cur_x + pos_t'(dx);  // wraps: a negative X clips on the left
      draw_pal    <= cur_look.pal;
      draw_behind <= cur_behind;
    end
  end

  assign draw_we = draw_go & (draw_idx != TRANSPARENT) & (draw_x < pos_t'(HA));

  //--------------------------------------
  // The line buffers. Each in its job of this line: shown, read by the
  // video; drawn by the fetch; cleared, one entry a clock across the line
  //--------------------------------------
  logic    clr_go;
  lb_id_t  rd_bank;  // clock 1: the buffer clock 0 read
  lb_pix_t lb_q                                         [3];  // clock 1: each buffer's read
  logic    vis_q;

  assign clr_go = (xa < pos_t'(HA));

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      rd_bank <= '0;
      vis_q   <= 1'b0;
    end
    else begin
      rd_bank <= shown;
      vis_q   <= on_screen;
    end
  end

  for (genvar k = 0; k < 3; k++) begin : g_lb
    logic                is_cleared;  // this buffer's job now
    logic                rd_here;  // the video reads this one
    logic                wen;
    logic    [LB_AW-1:0] waddr;
    lb_pix_t             wpix;

    assign is_cleared = (cleared == lb_id_t'(k));
    assign rd_here = (shown == lb_id_t'(k)) & on_screen;
    assign wen = (is_cleared == 1'b1) ? clr_go : (draw_we & (drawn == lb_id_t'(k)));
    assign waddr = (is_cleared == 1'b1) ? xa[LB_AW-1:0] : draw_x[LB_AW-1:0];
    assign wpix = (is_cleared == 1'b1)
                ? '0
                : lb_pix_t'{behind: draw_behind, pal: draw_pal, idx: draw_idx};

    line_buffer #(
        .AW (LB_AW),
        .DW ($bits(lb_pix_t))
    ) u_lb (
        .clk   (clk),
        .we    (wen),
        .waddr (waddr),
        .wdata (wpix),
        .re    (rd_here),
        .raddr (xa[LB_AW-1:0]),
        .rdata (lb_q[k])
    );
  end

  //--------------------------------------
  // Clock 1: the entry's colour. Clock 2: sprite or tile. Behind the
  // tiles, the sprite shows only on the background colour
  //--------------------------------------
  lb_pix_t ent;
  rgb444_t rgb;
  logic    show;  // clock 2: a sprite's pixel is here
  logic    show_behind;  // and it is behind the tiles
  logic    tile_bg;  // the tile's pixel is the background

  always_comb begin
    unique case (rd_bank)
      2'd1:    ent = lb_q[1];
      2'd2:    ent = lb_q[2];
      default: ent = lb_q[0];
    endcase
  end

  always_ff @(posedge clk) begin
    rgb <= pal_mem[{ent.pal, ent.idx}];
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      show        <= 1'b0;
      show_behind <= 1'b0;
    end
    else begin
      show        <= vis_q & ready & (ent.idx != TRANSPARENT);
      show_behind <= ent.behind;
    end
  end

  assign tile_bg = (tile_pix == to_pix(bgkey));
  assign pix     = ((show & (~show_behind | tile_bg)) == 1'b1) ? to_pix(rgb) : tile_pix;

endmodule : sprite_engine

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
