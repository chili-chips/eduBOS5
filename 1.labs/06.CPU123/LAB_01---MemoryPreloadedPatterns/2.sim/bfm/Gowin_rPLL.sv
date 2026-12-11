// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A simulation model of lab 1's Gowin_rPLL (1.gowin/src/gowin_rpll):
//   Gowin's own model is not open, so this one does what its settings say.
//   CLKOUT = 27 MHz / (IDIV_SEL + 1) = 4.5 MHz, CLKOUTD = CLKOUT /
//   DYN_SDIV_SEL = 35.156 kHz, LOCK 1 us after the start. Not for
//   synthesis: delays.
//==========================================================================

module Gowin_rPLL #(
    parameter real     CLKOUT_MHZ = 4.5,  // 27 / 6
    parameter int      SDIV       = 128,  // CLKOUTD = CLKOUT / SDIV
    parameter realtime LOCK_AFTER = 1us
) (
    output logic clkout,
    output logic lock,
    output logic clkoutd,
    input  logic clkin
);

  localparam realtime HALF = 1000.0ns / (2.0 * CLKOUT_MHZ);

  int edges = 0;

  initial begin
    clkout  = 1'b0;
    clkoutd = 1'b0;
    lock    = 1'b0;
    #(LOCK_AFTER) lock = 1'b1;
  end

  always begin
    #(HALF) clkout = ~clkout;
  end

  // CLKOUTD: a toggle every SDIV edges of CLKOUT (SDIV / 2 periods)
  always @(clkout) begin
    edges = edges + 1;
    if (edges == SDIV) begin
      clkoutd = ~clkoutd;
      edges   = 0;
    end
  end

  logic NC_clkin;
  assign NC_clkin = clkin;  // the model makes its own clock

endmodule : Gowin_rPLL

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 1: memory with preloaded patterns
// -----------------------------------------------------------------------------
