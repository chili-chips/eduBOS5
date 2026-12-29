// SPDX-FileCopyrightText: 2023 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   SDRAM I/O interface, which is the list of I/O for SDRAM embedded in
//   Gowin SIP. To connect with Gowin tools, the top-level pin names must
//   adhere to Gowin's naming convention (O_sdram_<name>, IO_sdram_dq: the
//   ports of eduSOC_top.sv); inside, they are <name>. I/O pads are LVCMOS33.
//   DQ is not here: an interface takes no inout, so sdram_ctrl has its own
//   sdram_dq port.
//==========================================================================

interface sdram_if
  import sdram_pkg::*;
();

  logic       clk;
  logic       cke;  // held high: no power-down
  logic       cs_n;  // held low: the one chip

  logic       ras_n;
  logic       cas_n;
  logic       wen_n;

  sdram_ba_t  ba;
  sdram_row_t addr;  // Muxed: ROW needs more bits than COL
  sdram_dqm_t dqm;  // Data Byte Mask: 0 to EN; 1 to DIS.
  //  Applies to both reads and writes

  //----------------------------------------
  // master/CPU side
  //----------------------------------------
  modport MST(output clk, cke, cs_n, ras_n, cas_n, wen_n, ba, addr, dqm);

  //----------------------------------------
  // Slave/Peripheral side
  //----------------------------------------
  modport SLV(input clk, cke, cs_n, ras_n, cas_n, wen_n, ba, addr, dqm);

endinterface : sdram_if

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
