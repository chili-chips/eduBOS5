// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Simulation models of the Gowin primitives eduSOC instantiates (in
// 2.rtl/1.lib/0.vendor/GOWIN): only what the SoC bench needs. Not for
// synthesis: Gowin EDA has the real ones.
//   rPLL   CLKOUT = 27 MHz x (FBDIV_SEL + 1) / (IDIV_SEL + 1), free running
//          from time 0; LOCK after 1 us. CLKIN only names the input
//   IOBUF  tri-state buffer: IO driven from I while OEN is 0
//   OBUF   output buffer
//==========================================================================

module rPLL #(
    parameter string DEVICE           = "GW2AR-18C",
    parameter string FCLKIN           = "27",
    parameter string DYN_IDIV_SEL     = "false",
    parameter int    IDIV_SEL         = 0,
    parameter string DYN_FBDIV_SEL    = "false",
    parameter int    FBDIV_SEL        = 0,
    parameter string DYN_ODIV_SEL     = "false",
    parameter int    ODIV_SEL         = 8,
    parameter string PSDA_SEL         = "0000",
    parameter string DYN_DA_EN        = "false",
    parameter string DUTYDA_SEL       = "1000",
    parameter bit    CLKOUT_FT_DIR    = 1'b1,
    parameter bit    CLKOUTP_FT_DIR   = 1'b1,
    parameter int    CLKOUT_DLY_STEP  = 0,
    parameter int    CLKOUTP_DLY_STEP = 0,
    parameter string CLKFB_SEL        = "internal",
    parameter string CLKOUT_BYPASS    = "false",
    parameter string CLKOUTP_BYPASS   = "false",
    parameter string CLKOUTD_BYPASS   = "false",
    parameter int    DYN_SDIV_SEL     = 2,
    parameter string CLKOUTD_SRC      = "CLKOUT",
    parameter string CLKOUTD3_SRC     = "CLKOUT"
) (
    output logic       CLKOUT,
    output logic       LOCK,
    output logic       CLKOUTP,
    output logic       CLKOUTD,
    output logic       CLKOUTD3,
    input  logic       RESET,
    input  logic       RESET_P,
    input  logic       CLKIN,
    input  logic       CLKFB,
    input  logic [5:0] FBDSEL,
    input  logic [5:0] IDSEL,
    input  logic [5:0] ODSEL,
    input  logic [3:0] PSDA,
    input  logic [3:0] DUTYDA,
    input  logic [3:0] FDLY
);
  localparam realtime HALF = 1000.0ns / (2.0 * 27.0 * (FBDIV_SEL + 1) / (IDIV_SEL + 1));

  initial begin
    CLKOUT = 1'b0;
    LOCK   = 1'b0;
    #1us LOCK = 1'b1;
  end

  always begin
    #(HALF) CLKOUT = ~CLKOUT;
  end

  assign CLKOUTP  = CLKOUT;
  assign CLKOUTD  = 1'b0;
  assign CLKOUTD3 = 1'b0;
endmodule : rPLL

module IOBUF (
    output logic O,
    input  logic I,
    input  logic OEN,
    inout  wire  IO
);
  assign IO = OEN ? 1'bz : I;
  assign O  = IO;
endmodule : IOBUF

module OBUF (
    output logic O,
    input  logic I
);
  assign O = I;
endmodule : OBUF

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
