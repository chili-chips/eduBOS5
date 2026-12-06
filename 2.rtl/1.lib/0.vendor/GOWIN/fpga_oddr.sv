// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
// Technology-specific GoWin ODDR: q is d[0] while clk is high, d[1] while it
// is low. With d = 2'b01 it forwards clk to a pin (a clock output).
//==========================================================================

module fpga_oddr (
    input  logic       clk,
    input  logic [1:0] d,
    output logic       q
);

  ODDR #(
      .INIT      (1'b0),
      .TXCLK_POL (1'b0)
  ) u_oddr (
      .Q0  (q),
      .Q1  (  /*LINT:OK*/),  // the tri-state control: not used
      .D0  (d[0]),
      .D1  (d[1]),
      .TX  (1'b0),
      .CLK (clk)
  );

endmodule : fpga_oddr

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// Based on:    TetriSaraj fpgatech_lib (Chili.CHIPS, 2022)
// -----------------------------------------------------------------------------
