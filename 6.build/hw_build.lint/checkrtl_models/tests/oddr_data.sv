// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// a register of another clock into D0 of a Gowin ODDR (one-clock.txt)
// without: none
// with:    cdc/single_flop

module t (
    input  logic clk_a,
    input  logic clk_b,
    input  logic d,
    output logic y
);
  logic a_q;
  always_ff @(posedge clk_a) a_q <= d;
  ODDR u_oddr (
      .Q0  (y),
      .Q1  (),
      .D0  (a_q),
      .D1  (1'b0),
      .TX  (1'b0),
      .CLK (clk_b)
  );
endmodule

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// -----------------------------------------------------------------------------
