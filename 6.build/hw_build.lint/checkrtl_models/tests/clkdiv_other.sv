// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// a register of another clock captured on a CLKDIV output clock by one flop:
// the model adds no synchronizer
// without: cdc/single_flop
// with:    cdc/single_flop

module t (
    input  logic clk_a,
    input  logic clk_b,
    input  logic rst_n,
    input  logic d,
    output logic y
);
  logic clk_div, d_q;
  CLKDIV #(.DIV_MODE ("4")) u_div (
      .CLKOUT (clk_div),
      .HCLKIN (clk_a),
      .RESETN (rst_n),
      .CALIB  (1'b0)
  );
  always_ff @(posedge clk_b) d_q <= d;
  always_ff @(posedge clk_div) y <= d_q;
endmodule

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// -----------------------------------------------------------------------------
