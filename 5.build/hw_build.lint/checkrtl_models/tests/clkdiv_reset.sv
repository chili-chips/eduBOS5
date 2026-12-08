// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// the asynchronous reset (RESETN) of a CLKDIV computed from two registers
// without: cdc/single_flop
// with:    rstglitch/computed

module t (
    input  logic       clk,
    input  logic [1:0] r,
    input  logic       d,
    output logic       y
);
  logic [1:0] r_q;
  logic clk_div, d_q;
  always_ff @(posedge clk) begin
    r_q <= r;
    d_q <= d;
  end
  CLKDIV #(.DIV_MODE ("4")) u_div (
      .CLKOUT (clk_div),
      .HCLKIN (clk),
      .RESETN (r_q[0] | r_q[1]),
      .CALIB  (1'b0)
  );
  always_ff @(posedge clk_div) y <= d_q;
endmodule

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// -----------------------------------------------------------------------------
