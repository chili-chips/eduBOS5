// SPDX-FileCopyrightText: 2023 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//  Wrapper for SDRAM Controller, to facilitate Plug-and-Play into our SOC
//   - Organize Core-side interface into our standard SOC bus
//   - As SDRAM native interface handshake is fully matched to our SOC bus,
//     no other glue is needed in this case
//==========================================================================

module soc_sdram
  import sdram_pkg::*;
(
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

    input  logic        ce,           // strobe_54: the controller's rate
    input  logic        tick_1us,     // independent, precise 1us time tick
    output logic        tick_cca15us  // a pulse about every 15 us
);

  sdram_if pad ();

  sdram_ctrl u_sdram_ctrl (

      //---SDRAM interface
      .pad      (pad),
      .sdram_dq (sdram_dq),

      //---Core  interface
      .arst_n (bus.arst_n),  //i
      .clk    (bus.clk),     //i
      .ce     (ce),          //i

      .tick_1us     (tick_1us),     //i
      .tick_cca15us (tick_cca15us), //o

      // COMMAND inputs: Expected to stay valid until 'rdy=1' comes back
      .vld  (bus.vld),         //i
      .addr (bus.addr[22:2]),  //i'core_addr_t, 8MByte capacity
      .we   (bus.we),          //i'sdram_dqm_t
      .wdat (bus.wdat),        //i'sdram_data_t

      // RESPONSE outputs:
      .rdy  (bus.rdy),  //o
      .rdat (bus.rdat)  //o'sdram_data_t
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
