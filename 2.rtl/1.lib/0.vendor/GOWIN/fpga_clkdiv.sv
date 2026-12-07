// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
// Technology-specific GoWin CLKDIV: clk_out = clk_in / DIV_MODE ("2", "3.5",
// "4", "5"), on the clock network; free running. clk_in comes from a PLL
// output.
//==========================================================================

module fpga_clkdiv #(
    parameter string DIV_MODE = "4"
) (
    input  logic clk_in,
    output logic clk_out
);

  CLKDIV #(
      .DIV_MODE (DIV_MODE),
      .GSREN    ("false")
  ) u_div (
      .CLKOUT (clk_out),
      .HCLKIN (clk_in),
      .RESETN (1'b1),
      .CALIB  (1'b0)
  );

endmodule : fpga_clkdiv

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
