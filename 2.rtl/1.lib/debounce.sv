// SPDX-FileCopyrightText: 2023 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Debouncer of a push-button or switch: the output goes active at the
//   tick after three samples in a row saw the input active, and inactive at
//   the tick after the first one that did not. A sample is taken at each
//   tick: the caller picks the rate, a few ms apart for a mechanical
//   contact. The input must already be synchronous to clk (a synchronizer
//   before it).
//==========================================================================

module debounce #(
    parameter bit ACTIVE = 1'b1  // 1: the input is active high; 0: active low
) (
    input  logic arst_n,
    input  logic clk,
    input  logic tick,    // take a sample

    input  logic inp,
    output logic out      // 1 while the input is active, debounced
);

  logic [2:0] pipe;

  always_ff @(negedge arst_n or posedge clk) begin
    if (arst_n == 1'b0) begin
      pipe <= {3{~ACTIVE}};
      out  <= 1'b0;
    end
    else if (tick == 1'b1) begin
      pipe <= {pipe[1:0], inp};
      out  <= (pipe == {3{ACTIVE}});
    end
  end

endmodule : debounce

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
