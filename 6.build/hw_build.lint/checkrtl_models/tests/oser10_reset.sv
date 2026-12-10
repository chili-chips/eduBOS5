// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// the reset of an OSER10 computed from two registers (PCLK and FCLK one
// clock here, so the word does not cross)
// without: none
// with:    rstglitch/computed

module t (
    input  logic       clk,
    input  logic [1:0] r,
    input  logic       d,
    output logic       y
);
  logic [1:0] r_q;
  logic d_q;
  always_ff @(posedge clk) begin
    r_q <= r;
    d_q <= d;
  end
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
      .PCLK  (clk),
      .FCLK  (clk),
      .RESET (r_q[0] & r_q[1])
  );
endmodule

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// -----------------------------------------------------------------------------
