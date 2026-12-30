// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   soc_if to a Wishbone master (classic, 32 bits, word addresses), as
//   LiteX's buses take it. No logic but wires: both hold a request until
//   its answer.
//    - vld is cyc and stb; rdy is ack, or err, so a bad address never
//      hangs the core.
//    - A read selects all four bytes; a write, the bytes in we.
//==========================================================================

module soc_if2wb
  import soc_pkg::*;
(
    soc_if.SLV              bus,

    // Wishbone master
    output soc_addr_t       wb_adr,
    output soc_data_t       wb_dat_w,
    input  soc_data_t       wb_dat_r,
    output soc_we_t         wb_sel,
    output logic            wb_cyc,
    output logic            wb_stb,
    input  logic            wb_ack,
    output logic            wb_we,
    output logic      [2:0] wb_cti,    // classic cycles only
    output logic      [1:0] wb_bte,
    input  logic            wb_err
);

  logic is_write;

  assign is_write = |bus.we;

  assign wb_cyc   = bus.vld;
  assign wb_stb   = bus.vld;
  assign wb_adr   = bus.addr;
  assign wb_we    = is_write;
  assign wb_sel   = is_write ? bus.we : '1;
  assign wb_dat_w = bus.wdat;
  assign wb_cti   = 3'b000;
  assign wb_bte   = 2'b00;

  assign bus.rdy  = bus.vld & (wb_ack | wb_err);
  assign bus.rdat = wb_dat_r;

endmodule : soc_if2wb

// -----------------------------------------------------------------------------
// Project:     eduBOS5 in LiteX
// Description: soc_if to Wishbone, the bus gasket
// -----------------------------------------------------------------------------
