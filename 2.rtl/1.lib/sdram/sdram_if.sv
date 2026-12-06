// SPDX-FileCopyrightText: 2023 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   SDRAM I/O interface, which is the list of I/O for SDRAM embedded in
//   Gowin SIP. To connect with Gowin tools, the top-level pin names must
//   adhere to Gowin's naming convention (O_sdram_<name>, IO_sdram_dq: the
//   ports of eduSOC_top.sv); inside, they are <name>. I/O pads are LVCMOS33
//==========================================================================

interface sdram_if
  import sdram_pkg::*;
();

  logic       clk;
  logic       cke;  // not strictly needed. Always active
  logic       cs_n;  // not strictly needed. Always active

  logic       ras_n;
  logic       cas_n;
  logic       wen_n;

  sdram_ba_t  ba;
  sdram_row_t addr;  // Muxed: ROW needs more bits than COL
  sdram_dqm_t dqm;  // Data Byte Mask: 0 to EN; 1 to DIS.
  //  Applies to both reads and writes

  //wire [DATA_WIDTH-1:0] dq;


  //----------------------------------------
  // master/CPU side
  //----------------------------------------
  modport MST(
      output clk, cke, cs_n, ras_n, cas_n, wen_n, ba, addr, dqm

  //inout  dq
  );

  //----------------------------------------
  // Slave/Peripheral side
  //----------------------------------------
  modport SLV(
      input clk, cke, cs_n, ras_n, cas_n, wen_n, ba, addr, dqm

  //inout  dq
  );

endinterface : sdram_if

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
