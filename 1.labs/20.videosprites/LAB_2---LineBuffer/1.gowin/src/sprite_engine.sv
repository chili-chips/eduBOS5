// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 2: a sprite engine with 32 sprites and a line buffer. It
//   sits between the fake frame buffer and hdmi_backend: the tile's pixel
//   comes in, the sprites' pixel goes out over it.
//
//   Three line buffers, an entry per pixel across the screen. In each
//   line one is shown, the fetch draws the next line into the second,
//   and the third, shown the line before, is cleared. At the end of the
//   line they move on: drawn to shown, cleared to drawn, shown to
//   cleared. So no buffer is read and written in the same line.
//
//   Fetch, during each line, for the next one:
//     F_SCAN  32 clocks: which sprites cross the next line? The first
//             LINE_MAX, by number, go into the slot list; one more sets
//             the sticky overflow flag
//     F_LOAD  1 clock per slot: the sprite's X, its image row, its look
//     F_DRAW  64 clocks per slot: its pixels into the line buffer;
//             a transparent pixel is not written
//   The slots are drawn last to first, so sprite 0 is drawn last and
//   lands on top: the painter's way. Budget: 32 + 16 x 65 clocks of the
//   1360 in a line.
//
//   Video side, one pixel per clock, LAT = 2 clocks, as the frame buffer:
//     clock 0  the position LAT pixels ahead: read the shown line buffer
//     clock 1  the palette gives the colour
//     clock 2  pix = sprite or tile
//
//   Writer side: one bus port, the map of spr_pkg. One access per clock,
//   no wait states; read data the next clock. Update while vblank is 1:
//   from the last shown pixel to the fetch of line 0. Such a write shows
//   whole in the next frame.
//
//   Memories:
//     block RAM  the images, 4 x 4096 x 4 bit, true dual-port (the bus,
//                the fetch); the line buffers, 3 x 2048 x 6 bit (line_buffer)
//     LUT RAM    X, Y, CTRL, 32 deep; the palettes, 64 x 12 bit; the
//                slot list, 16 x 5 bit
//==========================================================================

module sprite_engine
  import hdmi_pkg::*;
  import spr_pkg::*;
#(
    parameter video_mode_e MODE     = MODE_1280X720_RB2,  // the backend's
    parameter int          LINE_MAX = 16                  // sprites drawn per line
) (
    input  logic      clk,       // the pixel clock
    input  logic      srst_n,    // reset, synchronized to clk

    // video side
    input  pos_t      x,         // the position hdmi_backend paints
    input  pos_t      y,
    input  pix_t      tile_pix,  // the frame buffer's pixel for x, y
    output pix_t      pix,       // to hdmi_backend: the sprites over the tile
    output logic      vblank,    // 1: write now, it shows in the next frame
    output logic      overflow,  // STATUS.overflow, for an LED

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
  localparam int     LAT    = 2;                                         // clocks from x, y to pix
  localparam int     IMG_AW = $clog2(SPR_N_IMGS) + SPR_PY_W + SPR_PX_W;  // {image, py, px}
  localparam int     LB_AW  = $clog2(HA);                                // a line buffer: 2048 deep
  localparam int     CNT_W  = $clog2(LINE_MAX + 1);                      // 0..LINE_MAX
  localparam int     SLOT_W = $clog2(LINE_MAX);
  localparam int     FETCH  = SPR_N + LINE_MAX * (SPR_W + 1) + 2;        // clocks, worst case

  if (FETCH > HT) begin : g_bad_budget
    $error("sprite_engine: LINE_MAX = %0d needs %0d clocks, a line has %0d", LINE_MAX, FETCH, HT);
  end

  //--------------------------------------
  // The bus: which part an address is
  //--------------------------------------
  typedef enum logic [2:0] {
    PART_REG    = 3'd0,
    PART_STATUS = 3'd1,
    PART_PAL    = 3'd2,
    PART_IMG    = 3'd3,
    PART_NONE   = 3'd4
  } part_e;

  part_e    part;
  spr_id_t  bus_n;  // the sprite of a register access
  spr_reg_e bus_r;  // and which register

  assign bus_n = addr[2+:SPR_N_W];
  assign bus_r = spr_reg_e'(addr[1:0]);

  always_comb begin
    if (addr[14] == 1'b1) begin
      part = PART_IMG;
    end
    else if ((addr[13:7] == 7'h00) && (addr[1:0] != 2'd3)) begin
      part = PART_REG;
    end
    else if (addr == STATUS_ADDR) begin
      part = PART_STATUS;
    end
    else if (addr[13:6] == 8'h04) begin
      part = PART_PAL;
    end
    else begin
      part = PART_NONE;
    end
  end

  logic bus_rd;
  logic img_wr;
  logic pal_wr;
  logic reg_wr;
  logic status_wr;

  assign bus_rd    = req & ~we;
  assign img_wr    = req & we & (part == PART_IMG);
  assign pal_wr    = req & we & (part == PART_PAL);
  assign reg_wr    = req & we & (part == PART_REG);
  assign status_wr = req & we & (part == PART_STATUS);

  //--------------------------------------
  // The registers: X, Y and the look in LUT RAM; on in flops, off after
  // reset
  //--------------------------------------
  pos_t             x_mem   [SPR_N];
  pos_t             y_mem   [SPR_N];
  logic [      3:0] look_mem[SPR_N];  // look_t; Gowin finds no RAM in a struct array
  logic [SPR_N-1:0] on_q;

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
      look_mem[bus_n] <= wdata[4:1];
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      on_q <= '0;
    end
    else if ((reg_wr == 1'b1) && (bus_r == REG_CTRL)) begin
      on_q[bus_n] <= wdata[0];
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

  // palettes: the bus writes; the bus and the video read
  always_ff @(posedge clk) begin
    if (pal_wr == 1'b1) begin
      pal_mem[addr[5:0]] <= wdata;
    end
  end

  always_ff @(posedge clk) begin
    if ((bus_rd == 1'b1) && (part == PART_PAL)) begin
      pal_a_rdata <= pal_mem[addr[5:0]];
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
      reg_word = spr_data_t'(overflow);
    end
    else begin
      unique case (bus_r)
        REG_X:   reg_word = x_mem[bus_n];
        REG_Y:   reg_word = y_mem[bus_n];
        default: reg_word = spr_data_t'({look_mem[bus_n], on_q[bus_n]});  // REG_CTRL
      endcase
    end
  end

  always_ff @(posedge clk) begin
    if ((bus_rd == 1'b1) && ((part == PART_REG) || (part == PART_STATUS))) begin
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
  logic [CNT_W-1:0] count;  // sprites found on the line
  logic [SLOT_W-1:0] slot;  // the slot drawn
  spr_id_t slot_mem[LINE_MAX];  // the sprites found, by number
  pos_t target;  // the line drawn
  logic [SPR_PX_W-1:0] dx;  // the pixel drawn, across the sprite

  // the sprite drawn: where, which row of its image, how
  pos_t cur_x;
  logic [SPR_PY_W-1:0] cur_py;
  look_t cur_look;

  // the video side reads the registers of one sprite at a time
  spr_id_t vid;
  pos_t v_x;
  pos_t v_dy;  // the target line from the sprite's top
  logic hit;  // the sprite crosses the target line
  logic keep;  // and there is a slot for it

  assign vid  = (fstate == F_LOAD) ? slot_mem[slot] : scan_n;
  assign v_x  = x_mem[vid];
  assign v_dy = target - y_mem[vid];
  assign hit  = on_q[vid] & (v_dy < pos_t'(SPR_H));
  assign keep = hit & (count < CNT_W'(LINE_MAX));

  always_ff @(posedge clk) begin
    if ((fstate == F_SCAN) && (keep == 1'b1)) begin
      slot_mem[count[SLOT_W-1:0]] <= scan_n;
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      fstate   <= F_IDLE;
      scan_n   <= '0;
      count    <= '0;
      slot     <= '0;
      target   <= '0;
      dx       <= '0;
      cur_x    <= '0;
      cur_py   <= '0;
      cur_look <= '0;
      overflow <= 1'b0;
    end
    else begin
      if ((status_wr == 1'b1) && (wdata[0] == 1'b1)) begin
        overflow <= 1'b0;  // write 1 to clear
      end
      unique case (fstate)
        F_IDLE: begin
          if ((line_start == 1'b1) && (next_line < pos_t'(VA))) begin
            target <= next_line;
            scan_n <= '0;
            count  <= '0;
            fstate <= F_SCAN;
          end
        end

        F_SCAN: begin
          if (keep == 1'b1) begin
            count <= count + 1'b1;
          end
          else if (hit == 1'b1) begin
            overflow <= 1'b1;  // one too many: it is not drawn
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
          cur_x    <= v_x;
          cur_py   <= v_dy[SPR_PY_W-1:0];
          cur_look <= look_t'(look_mem[vid]);
          dx       <= '0;
          fstate   <= F_DRAW;
        end

        F_DRAW: begin
          dx <= dx + 1'b1;
          if (dx == '1) begin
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
  // Draw: the image read, then one clock later the write. A transparent
  // pixel or one off the screen is not written. A bus write to the
  // images wins its clock; it comes in the blanking, so none is lost
  //--------------------------------------
  cidx_t   draw_idx;  // the image's pixel
  logic    draw_go;  // a pixel of the sprite, in draw_x
  pos_t    draw_x;
  pal_id_t draw_pal;
  logic    draw_we;

  always_ff @(posedge clk) begin
    if ((fstate == F_DRAW) && (img_wr == 1'b0)) begin
      draw_idx <= img_mem[{cur_look.img, cur_py, dx}];
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      draw_go  <= 1'b0;
      draw_x   <= '0;
      draw_pal <= '0;
    end
    else begin
      draw_go  <= (fstate == F_DRAW);
      draw_x   <= cur_x + pos_t'(dx);  // wraps: a negative X clips on the left
      draw_pal <= cur_look.pal;
    end
  end

  assign draw_we = draw_go & (draw_idx != TRANSPARENT) & (draw_x < pos_t'(HA));

  //--------------------------------------
  // The line buffers. Each in its job of this line: shown, read by the
  // video; drawn by the fetch; cleared, one entry a clock across the line
  // (every line, so all three start clean)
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
    assign rd_here    = (shown == lb_id_t'(k)) & on_screen;
    assign wen        = (is_cleared == 1'b1) ? clr_go        : (draw_we & (drawn == lb_id_t'(k)));
    assign waddr      = (is_cleared == 1'b1) ? xa[LB_AW-1:0] : draw_x[LB_AW-1:0];
    assign wpix       = (is_cleared == 1'b1)
                      ? '0
                      : lb_pix_t'{pal: draw_pal, idx: draw_idx};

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
  // Clock 1: the entry's colour. Clock 2: sprite or tile
  //--------------------------------------
  lb_pix_t ent;
  rgb444_t rgb;
  logic    show;  // clock 2: the sprite's pixel, not the tile's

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
      show <= 1'b0;
    end
    else begin
      show <= vis_q & ready & (ent.idx != TRANSPARENT);
    end
  end

  assign pix = (show == 1'b1) ? to_pix(rgb) : tile_pix;

endmodule : sprite_engine

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites over the fake frame buffer
// -----------------------------------------------------------------------------
