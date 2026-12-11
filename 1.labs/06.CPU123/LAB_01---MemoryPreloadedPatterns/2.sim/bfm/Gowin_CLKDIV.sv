// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A simulation model of lab 1's Gowin_CLKDIV (1.gowin/src/gowin_clkdiv):
//   clkout = hclkin / 4, a toggle every 4 edges of hclkin. resetn low
//   holds it at 0. Not for synthesis.
//==========================================================================

module Gowin_CLKDIV #(
    parameter int DIV = 4
) (
    output logic clkout,
    input  logic hclkin,
    input  logic resetn
);

  int edges = 0;  // hclkin edges since the last clkout edge

  initial clkout = 1'b0;

  always @(hclkin) begin
    if (resetn !== 1'b1) begin
      clkout = 1'b0;
      edges  = 0;
    end
    else begin
      edges = edges + 1;
      if (edges == DIV) begin
        clkout = ~clkout;
        edges  = 0;
      end
    end
  end

endmodule : Gowin_CLKDIV

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 1: memory with preloaded patterns
// -----------------------------------------------------------------------------
