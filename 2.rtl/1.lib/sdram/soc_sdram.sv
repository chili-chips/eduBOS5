// SPDX-FileCopyrightText: 2023 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//  The SDRAM controller (sdram_ctrl) on eduSOC's bus (soc_if): its
//  handshake is the bus's own (vld held until rdy), so only the address
//  needs a cut: the 8 MB page's word address, bits [22:2]
//
//  sdram_ctrl's speed-ups (lab 12, part 2) are set here. eduSOC keeps
//  each bank's row open (OPEN_PAGE) and the bank between the row and the
//  column (BANK_INTERLEAVE), the row XORed into the bank (BANK_XOR):
//  buffers a power of two apart land in different banks.
//  LAZY_REFRESH refreshes in the bus's gaps, at most 6 owed: it cuts the
//  worst-case latency under CPU-like traffic from 22 to 17 clocks.
//  The software sees the same 8 MB either way
//==========================================================================

module soc_sdram
  import soc_pkg::*;
  import sdram_pkg::*;
#(
    parameter bit OPEN_PAGE       = 1'b1,  // 1: keep each bank's row open
    parameter bit LAZY_REFRESH    = 1'b1,  // 1: refresh while the bus is idle
    parameter bit BANK_INTERLEAVE = 1'b1,  // 1: the address is row, bank, column
    parameter bit BANK_XOR        = 1'b1   // 1: and the bank XORs the row in
) (
    // SDRAM interface
    output logic        sdram_clk,
    output logic        sdram_cke,
    output logic        sdram_cs_n,

    output logic        sdram_ras_n,
    output logic        sdram_cas_n,
    output logic        sdram_wen_n,

    output logic [ 1:0] sdram_ba,
    output logic [10:0] sdram_addr,
    output logic [ 3:0] sdram_dqm,

    inout  wire  [31:0] sdram_dq,

    // SOC core interface
    soc_if.SLV          bus,

    input  logic        ce            // strobe_54: the controller's pace
);

  sdram_if pad ();

  sdram_ctrl #(
      .CLK_MHZ         (CLK_MHZ),
      .OPEN_PAGE       (OPEN_PAGE),
      .LAZY_REFRESH    (LAZY_REFRESH),
      .BANK_INTERLEAVE (BANK_INTERLEAVE),
      .BANK_XOR        (BANK_XOR)
  ) u_sdram_ctrl (
      .arst_n   (bus.arst_n),
      .clk      (bus.clk),
      .ce       (ce),
      .vld      (bus.vld),
      .addr     (bus.addr[22:2]),  // core_addr_t: 8 MB
      .we       (bus.we),
      .wdat     (bus.wdat),
      .rdy      (bus.rdy),
      .rdat     (bus.rdat),
      .pad      (pad),
      .sdram_dq (sdram_dq)
  );

  assign sdram_clk   = pad.clk;
  assign sdram_cke   = pad.cke;
  assign sdram_cs_n  = pad.cs_n;

  assign sdram_ras_n = pad.ras_n;
  assign sdram_cas_n = pad.cas_n;
  assign sdram_wen_n = pad.wen_n;

  assign sdram_ba    = pad.ba;
  assign sdram_addr  = pad.addr;
  assign sdram_dqm   = pad.dqm;

endmodule : soc_sdram

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
