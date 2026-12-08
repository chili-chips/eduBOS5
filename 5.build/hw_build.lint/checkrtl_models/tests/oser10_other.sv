// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// a register of PCLK into D0 of an OSER10 whose PCLK is the divided output of
// another clock than FCLK: the word crosses inside the block
// without: none
// with:    cdc/logic

module t (
    input  logic fclk,
    input  logic clk_b,
    input  logic rst_n,
    input  logic d,
    output logic y
);
  logic pclk, d_q;
  CLKDIV #(.DIV_MODE ("5")) u_div (
      .CLKOUT (pclk),
      .HCLKIN (clk_b),
      .RESETN (rst_n),
      .CALIB  (1'b0)
  );
  always_ff @(posedge pclk) d_q <= d;
  OSER10 u_ser (
      .Q     (y),
      .D0    (d_q),
      .D1    (1'b0),
      .D2    (1'b0),
      .D3    (1'b0),
      .D4    (1'b0),
      .D5    (1'b0),
      .D6    (1'b0),
      .D7    (1'b0),
      .D8    (1'b0),
      .D9    (1'b0),
      .PCLK  (pclk),
      .FCLK  (fclk),
      .RESET (1'b0)
  );
endmodule

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// -----------------------------------------------------------------------------
