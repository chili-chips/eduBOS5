// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// Gowin CLKDIV in plain RTL, for the checkrtl phase of run-lint.sh only. With
// it instead of a black box, CLKOUT is a register output on HCLKIN: the checker
// takes it for a divided clock, synchronous to HCLKIN, as it is (the pixel
// clock of the HDMI serializers, a fifth of their serial clock). As a black
// box, CLKOUT would be a clock of no known source.
//
// RESETN is an asynchronous reset of the divider, CALIB is sampled by HCLKIN
// (it slips the output by one HCLKIN period), as in the Gowin clock user guide.
// The divider has a power-up value, as the chip's configuration gives it one:
// with RESETN tied high it has no reset, and a toggle flop with neither would
// be X for ever (rule xctrl). The ratio (DIV_MODE) and the duty cycle are not
// modeled: they change the period, not the clock. GSREN (the global reset)
// changes no clock.

module CLKDIV #(
    parameter DIV_MODE = "2",
    parameter GSREN    = "false"
) (
    output logic CLKOUT,
    input  logic HCLKIN,
    input  logic RESETN,
    input  logic CALIB
);

  logic div_q = 1'b0;

  always_ff @(posedge HCLKIN or negedge RESETN) begin
    if (RESETN == 1'b0) begin
      div_q <= 1'b0;
    end
    else if (CALIB == 1'b0) begin
      div_q <= ~div_q;
    end
  end

  assign CLKOUT = div_q;

endmodule

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// -----------------------------------------------------------------------------
