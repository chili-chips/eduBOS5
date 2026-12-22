// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 4: the sprites' side of the chip, all on the pixel clock.
//     sprite_engine  part 3's engine, with the collisions
//     spr_csr        the control registers (spr.rdl, PeakRDL): STATUS,
//                    the interrupt, the raster line, BGKEY, the collisions
//   The bridge's accesses go to one or the other by address: the control
//   registers are words 0x0080..0x0087 (spr_pkg), the rest the engine's.
//   Read data the clock after the access, from the one that was asked.
//
//   The raster interrupt: status.raster sets when the screen starts line
//   raster.line, and irq is 1 while it is set and irq_en.raster is 1. The
//   CPU clears it by writing 1 to status.raster.
//==========================================================================

module spr_soc
  import soc_pkg::*;
  import hdmi_pkg::*;
  import spr_pkg::*;
  import spr_csr_pkg::*;
#(
    parameter video_mode_e MODE     = MODE_1280X720_CEA,  // eduSOC's HDMI
    parameter int          LINE_MAX = 16                  // sprites drawn per line
) (
    input  logic      clk,       // the pixel clock
    input  logic      srst_n,    // reset, synchronized to clk

    // video side
    input  pos_t      x,         // the position the video paints
    input  pos_t      y,
    input  pix_t      tile_pix,  // the tiles' pixel for x, y
    output pix_t      pix,       // the sprites and the tile
    output logic      irq,       // the raster interrupt, a level

    // the bridge
    input  logic      req,       // one access per clock
    input  logic      we,        // 1 write, 0 read
    input  spr_addr_t addr,      // word address
    input  soc_data_t wdata,
    output soc_data_t rdata      // the clock after a read
);

  //--------------------------------------
  // The address picks the side
  //--------------------------------------
  logic csr_req;
  logic eng_req;
  logic csr_q;  // the read was the control registers'

  assign csr_req = req & is_csr(addr);
  assign eng_req = req & ~is_csr(addr);

  //--------------------------------------
  // The engine
  //--------------------------------------
  spr_csr__out_t             from_csr;
  spr_csr__in_t              to_csr;
  spr_data_t                 eng_rdata;
  logic                      overflow_stb;
  logic                      time_over_stb;
  logic          [SPR_N-1:0] coll_ss;
  logic          [SPR_N-1:0] coll_st;
  pair_t                     coll_pair;

  sprite_engine #(
      .MODE     (MODE),
      .LINE_MAX (LINE_MAX)
  ) u_spr (
      .clk           (clk),
      .srst_n        (srst_n),
      .x             (x),
      .y             (y),
      .tile_pix      (tile_pix),
      .pix           (pix),
      .vblank        (  /*LINT:OK*/),             // the CPU has the raster line
      .bgkey         (from_csr.bgkey.rgb.value),
      .overflow_stb  (overflow_stb),
      .time_over_stb (time_over_stb),
      .frame_stb     (  /*LINT:OK*/),             // coll_* change in the blanking
      .coll_ss       (coll_ss),
      .coll_st       (coll_st),
      .coll_pair     (coll_pair),
      .req           (eng_req),
      .we            (we),
      .addr          (addr),
      .wdata         (wdata[SPR_DW-1:0]),
      .rdata         (eng_rdata)
  );

  //--------------------------------------
  // The control registers
  //--------------------------------------
  logic                                   raster_stb;  // the screen starts the raster line
  logic      [SPR_CSR_MIN_ADDR_WIDTH-1:0] csr_addr;
  soc_data_t                              csr_rdata;
  soc_data_t                              csr_rdata_q;

  assign csr_addr = {addr[SPR_CSR_MIN_ADDR_WIDTH-3:0], 2'b00};

  spr_csr u_csr (
      .clk    (clk),
      .arst_n (srst_n),

      .s_cpuif_req          (csr_req),
      .s_cpuif_req_is_wr    (we),
      .s_cpuif_addr         (csr_addr),
      .s_cpuif_wr_data      (wdata),
      .s_cpuif_wr_biten     (32'hFFFF_FFFF),  // a whole word; JanusHDL 0.41 sizes '1 here as 1 bit
      .s_cpuif_req_stall_wr (  /*LINT:OK*/),  // never stalls
      .s_cpuif_req_stall_rd (  /*LINT:OK*/),
      .s_cpuif_rd_ack       (  /*LINT:OK*/),  // in the clock of the access
      .s_cpuif_rd_err       (  /*LINT:OK*/),  // soc_if has no error path
      .s_cpuif_rd_data      (csr_rdata),
      .s_cpuif_wr_ack       (  /*LINT:OK*/),
      .s_cpuif_wr_err       (  /*LINT:OK*/),

      .hwif_in  (to_csr),
      .hwif_out (from_csr)
  );

  assign to_csr.status.overflow.hwset  = overflow_stb;
  assign to_csr.status.time_over.hwset = time_over_stb;
  assign to_csr.status.raster.hwset    = raster_stb;
  assign to_csr.coll_ss.mask.next      = coll_ss;
  assign to_csr.coll_st.mask.next      = coll_st;
  assign to_csr.coll_pair.a.next       = coll_pair.a;
  assign to_csr.coll_pair.b.next       = coll_pair.b;
  assign to_csr.coll_pair.valid.next   = coll_pair.vld;
  assign to_csr.beam.line.next         = y;

  //--------------------------------------
  // Read data, the raster line, the interrupt
  //--------------------------------------
  always_ff @(posedge clk) begin
    if ((csr_req == 1'b1) && (we == 1'b0)) begin
      csr_rdata_q <= csr_rdata;
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      csr_q      <= 1'b0;
      raster_stb <= 1'b0;
      irq        <= 1'b0;
    end
    else begin
      if ((req == 1'b1) && (we == 1'b0)) begin
        csr_q <= is_csr(addr);
      end
      raster_stb <= (x == '0) & (y == from_csr.raster.line.value);
      irq        <= from_csr.status.raster.value & from_csr.irq_en.raster.value;
    end
  end

  assign rdata = (csr_q == 1'b1) ? csr_rdata_q : soc_data_t'(eng_rdata);

endmodule : spr_soc

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
