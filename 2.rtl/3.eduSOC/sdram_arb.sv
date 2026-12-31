// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Two masters on the SDRAM: eduSOC's fabric (the CPU, the UART) and a
//   lab's DMA, such as the Sound Blaster's isa_dma. One request at a time,
//   the DMA first when both wait. A master holds its request until rdy,
//   so the grant (a flop) picks whose request the SDRAM sees until its rdy.
//==========================================================================

module sdram_arb
  import soc_pkg::*;
(
    soc_if.SLV fabric,  //  eduSOC's fabric
    soc_if.SLV dma,     //  the DMA
    soc_if.MST sdram    //  the SDRAM controller
);

  typedef enum logic [1:0] {
    NONE   = 2'd0,
    FABRIC = 2'd1,
    DMA    = 2'd2
  } owner_t;

  owner_t owner;

  always_ff @(negedge sdram.arst_n or posedge sdram.clk) begin : _grant
    if (sdram.arst_n == 1'b0) begin
      owner <= NONE;
    end
    else begin
      unique case (owner)
        NONE: begin
          if (dma.vld == 1'b1) begin
            owner <= DMA;
          end
          else if (fabric.vld == 1'b1) begin
            owner <= FABRIC;
          end
        end
        default: begin
          if (sdram.rdy == 1'b1) begin
            owner <= NONE;
          end
        end
      endcase
    end
  end : _grant

  logic own_dma;

  assign own_dma     = (owner == DMA);

  assign sdram.vld   = (owner != NONE);
  assign sdram.addr  = own_dma ? dma.addr : fabric.addr;
  assign sdram.we    = own_dma ? dma.we   : fabric.we;
  assign sdram.wdat  = own_dma ? dma.wdat : fabric.wdat;
  assign fabric.rdy  = sdram.rdy & (owner == FABRIC);
  assign dma.rdy     = sdram.rdy & own_dma;
  assign fabric.rdat = sdram.rdat;
  assign dma.rdat    = sdram.rdat;

endmodule : sdram_arb

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
