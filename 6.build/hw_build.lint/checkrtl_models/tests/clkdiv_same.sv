// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// a register of the CLKDIV input clock captured on its output clock, as the
// HDMI serial and pixel clocks: one clock, no crossing (without the model, the
// output is a clock of its own)
// without: cdc/single_flop
// with:    none

module t (
    input  logic clk,
    input  logic rst_n,
    input  logic d,
    output logic y
);
  logic clk_div, d_q;
  CLKDIV #(.DIV_MODE ("5")) u_div (
      .CLKOUT (clk_div),
      .HCLKIN (clk),
      .RESETN (rst_n),
      .CALIB  (1'b0)
  );
  always_ff @(posedge clk) d_q <= d;
  always_ff @(posedge clk_div) y <= d_q;
endmodule

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// -----------------------------------------------------------------------------
