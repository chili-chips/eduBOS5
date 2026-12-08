// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// Gowin OSER10 in plain RTL, for the checkrtl phase of run-lint.sh only. With
// it instead of a black box, the checker sees that PCLK samples D0 to D9, that
// FCLK loads the word from the PCLK register into a shift register, and that
// RESET is an asynchronous reset of both sides (LSREN "true"; unused with
// "false"), as in the Gowin I/O logic user guide. PCLK must be FCLK divided
// (CLKDIV), so the word crosses within one clock: from any other clock it is a
// finding. The load goes through a select, as in the block: a plain copy would
// make the two registers look like a synchronizer, and hide a crossing at D.
//
// One bit per FCLK edge and a load every tenth: the DDR shift and the timing
// of Q are not modeled, they change no clock and no reset. The load counter
// has a power-up value, as the chip's configuration gives it one (with LSREN
// "false" it has no reset). GSREN (the global reset) changes no clock either.

module OSER10 #(
    parameter GSREN = "false",
    parameter LSREN = "true"
) (
    output logic Q,
    input  logic D0,
    input  logic D1,
    input  logic D2,
    input  logic D3,
    input  logic D4,
    input  logic D5,
    input  logic D6,
    input  logic D7,
    input  logic D8,
    input  logic D9,
    input  logic FCLK,
    input  logic PCLK,
    input  logic RESET
);

  logic       rst;
  logic [9:0] p_q;  // the word, on PCLK
  logic [9:0] f_q;  // the shift register, on FCLK
  logic [3:0] f_cnt = 4'd0;  // FCLK edges since the load

  assign rst = (LSREN == "true") & RESET;

  always_ff @(posedge PCLK or posedge rst) begin
    if (rst == 1'b1) begin
      p_q <= '0;
    end
    else begin
      p_q <= {D9, D8, D7, D6, D5, D4, D3, D2, D1, D0};
    end
  end

  always_ff @(posedge FCLK or posedge rst) begin
    if (rst == 1'b1) begin
      f_q   <= '0;
      f_cnt <= 4'd0;
    end
    else if (f_cnt == 4'd9) begin
      f_q   <= p_q;
      f_cnt <= 4'd0;
    end
    else begin
      f_q   <= {1'b0, f_q[9:1]};
      f_cnt <= f_cnt + 4'd1;
    end
  end

  assign Q = f_q[0];

endmodule

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// -----------------------------------------------------------------------------
