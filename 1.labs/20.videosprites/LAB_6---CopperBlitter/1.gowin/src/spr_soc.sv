// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 6: part 4's sprites' side, with a Copper and a blitter,
//   all on the pixel clock.
//     sprite_engine  part 4's engine
//     spr6_csr       the control registers (spr6.rdl, PeakRDL): part 4's,
//                    the Copper's, the blitter's
//     copper         a list of writes to the engine, each at its line
//     blitter        a glyph of eduSOC's screen from a shape and a
//                    background, on the glyph RAM's second port
//   The bridge's accesses go by address (cb_pkg): words 0x0080..0x008F the
//   control registers, 0x0400..0x04FF the Copper's list (write only), the
//   rest the engine's. Read data the clock after the access.
//
//   The engine's port: the bridge's access first; the Copper's write in a
//   clock the bridge leaves free.
//
//   The raster interrupt, as in part 4: status.raster sets when the screen
//   starts line raster.line; irq while it is set and irq_en.raster is 1.
//==========================================================================

module spr_soc
  import soc_pkg::*;
  import hdmi_pkg::*;
  import spr_pkg::*;
  import cb_pkg::*;
  import spr6_csr_pkg::*;
#(
    parameter video_mode_e MODE     = MODE_1280X720_CEA,  // eduSOC's HDMI
    parameter int          LINE_MAX = 16                  // sprites drawn per line
) (
    input  logic       clk,        // the pixel clock
    input  logic       srst_n,     // reset, synchronized to clk

    // video side
    input  pos_t       x,          // the position the video paints
    input  pos_t       y,
    input  pix_t       tile_pix,   // the tiles' pixel for x, y
    output pix_t       pix,        // the sprites and the tile
    output logic       irq,        // the raster interrupt, a level

    // the glyph RAM's second port: the blitter's
    output glyph_acc_t blt_acc,
    input  logic       blt_free,   // the port is the blitter's this clock
    input  glyph_row_t blt_rdata,  // the clock after a read

    // the bridge
    input  logic       req,        // one access per clock
    input  logic       we,         // 1 write, 0 read
    input  spr_addr_t  addr,       // word address
    input  soc_data_t  wdata,
    output soc_data_t  rdata       // the clock after a read
);

  //--------------------------------------
  // The address picks the side
  //--------------------------------------
  logic       csr_req;
  logic       br_eng;  // the bridge's access is the engine's
  logic       list_we;
  cop_idx_t   list_waddr;
  cop_entry_t list_wdata;
  logic       csr_q;  // the read was the control registers'

  assign csr_req    = req & is_csr6(addr);
  assign br_eng     = req & ~is_csr6(addr);
  assign list_we    = req & we & is_list(addr);
  assign list_waddr = cop_idx_t'(addr);
  assign list_wdata = cop_entry_t'(wdata[$bits(cop_entry_t)-1:0]);

  //--------------------------------------
  // The engine's port: the bridge, else the Copper
  //--------------------------------------
  logic      cop_pend;
  logic      cop_take;  // the Copper's write has the port
  spr_addr_t cop_addr;
  spr_data_t cop_wdata;
  logic      eng_req;
  logic      eng_we;
  spr_addr_t eng_addr;
  spr_data_t eng_wdata;

  assign cop_take  = cop_pend & ~req;
  assign eng_req   = br_eng | cop_take;
  assign eng_we    = (br_eng == 1'b1) ? we                : 1'b1;
  assign eng_addr  = (br_eng == 1'b1) ? addr              : cop_addr;
  assign eng_wdata = (br_eng == 1'b1) ? wdata[SPR_DW-1:0] : cop_wdata;

  //--------------------------------------
  // The engine, part 4's
  //--------------------------------------
  spr6_csr__out_t             from_csr;
  spr6_csr__in_t              to_csr;
  spr_data_t                  eng_rdata;
  logic                       overflow_stb;
  logic                       time_over_stb;
  logic           [SPR_N-1:0] coll_ss;
  logic           [SPR_N-1:0] coll_st;
  pair_t                      coll_pair;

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
      .we            (eng_we),
      .addr          (eng_addr),
      .wdata         (eng_wdata),
      .rdata         (eng_rdata)
  );

  //--------------------------------------
  // The Copper
  //--------------------------------------
  cop_idx_t cop_pc;

  copper #(
      .MODE (MODE)
  ) u_cop (
      .clk        (clk),
      .srst_n     (srst_n),
      .x          (x),
      .y          (y),
      .on         (from_csr.cop_ctrl.on.value),
      .list_we    (list_we),
      .list_waddr (list_waddr),
      .list_wdata (list_wdata),
      .bus_busy   (req),
      .pend       (cop_pend),
      .addr       (cop_addr),
      .wdata      (cop_wdata),
      .pc         (cop_pc)
  );

  //--------------------------------------
  // The blitter
  //--------------------------------------
  blt_job_t job;
  logic     blt_busy;

  assign job = '{
          a: from_csr.blt_glyphs.a.value,
          ap: from_csr.blt_glyphs.ap.value,
          b: from_csr.blt_glyphs.b.value,
          d: from_csr.blt_glyphs.d.value,
          shift: from_csr.blt_ctrl.shift.value,
          vofs: from_csr.blt_ctrl.vofs.value,
          a_on: from_csr.blt_ctrl.a_on.value,
          ap_on: from_csr.blt_ctrl.ap_on.value,
          lf: from_csr.blt_ctrl.lf.value
      };

  blitter u_blt (
      .clk    (clk),
      .srst_n (srst_n),
      .job    (job),
      .start  (from_csr.blt_ctrl.start.value),
      .busy   (blt_busy),
      .acc    (blt_acc),
      .free   (blt_free),
      .rdata  (blt_rdata)
  );

  //--------------------------------------
  // The control registers
  //--------------------------------------
  logic                                    raster_stb;  // the screen starts the raster line
  logic      [SPR6_CSR_MIN_ADDR_WIDTH-1:0] csr_addr;
  soc_data_t                               csr_rdata;
  soc_data_t                               csr_rdata_q;

  assign csr_addr = {addr[SPR6_CSR_MIN_ADDR_WIDTH-3:0], 2'b00};

  spr6_csr u_csr (
      .clk    (clk),
      .arst_n (srst_n),

      .s_cpuif_req          (csr_req),
      .s_cpuif_req_is_wr    (we),
      .s_cpuif_addr         (csr_addr),
      .s_cpuif_wr_data      (wdata),
      .s_cpuif_wr_biten     ('1),             // whole word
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
  assign to_csr.cop_stat.pc.next       = cop_pc;
  assign to_csr.blt_stat.busy.next     = blt_busy;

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
        csr_q <= is_csr6(addr);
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
