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
    output logic clkout = 1'b0,
    input  logic hclkin,
    input  logic resetn
);

  int   edges = 0;  // hclkin edges since the last clkout edge
  logic hclk_q = 1'b0;  // hclkin's last value: its source starts at 0

  // only 0/1 changes count. The logic that connects hclkin starts as x,
  // and which time-0 port assignment runs first is open (IEEE 1800 4.9.1),
  // so hclkin may pass through x at time 0: that x is no clock edge
  always @(hclkin) if (!$isunknown(hclkin) && hclkin !== hclk_q) begin
    hclk_q = hclkin;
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
