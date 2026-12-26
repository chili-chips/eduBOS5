// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Simulation models of the Gowin primitives eduSOC instantiates (in
// 2.rtl/1.lib/0.vendor/GOWIN): only what the SoC bench needs. Not for
// synthesis: Gowin EDA has the real ones.
//   rPLL   CLKOUT = 27 MHz x (FBDIV_SEL + 1) / (IDIV_SEL + 1), free running
//          from time 0; LOCK after 1 us. CLKIN only names the input
//          CLKOUTD3 = CLKOUT / 3; CLKOUTD is 0
//   IOBUF  tri-state buffer: IO driven from I while OEN is 0
//   OBUF   output buffer
//   CLKDIV CLKOUT = HCLKIN / DIV_MODE (2, 4 or 5), from RESETN high
//   ODDR   Q0 is D0 while CLK is high, D1 while it is low
//   OSER10 the 10 bits taken at PCLK go out on Q, D0 first, one at each
//          edge of FCLK (5 x PCLK)
//   TLVDS_OBUF  O = I, OB = ~I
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
    output logic       CLKOUT   = 1'b0,
    output logic       LOCK,
    output logic       CLKOUTP,
    output logic       CLKOUTD,
    output logic       CLKOUTD3 = 1'b0,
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

  // the clocks start at their declarations (an initial would be an x-to-0
  // edge on them); LOCK starts low here: that x-to-0 starts the resets
  initial begin
    LOCK = 1'b0;
    #1us LOCK = 1'b1;
  end

  always begin
    #(HALF) CLKOUT = ~CLKOUT;
  end

  assign CLKOUTP  = CLKOUT;
  assign CLKOUTD  = 1'b0;
  // CLKOUTD3: CLKOUT / 3, its rising edges on CLKOUT's
  always begin
    #(3 * HALF) CLKOUTD3 = ~CLKOUTD3;
  end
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

module CLKDIV #(
    parameter string DIV_MODE = "2",
    parameter string GSREN    = "false"
) (
    output logic CLKOUT = 1'b0,
    input  logic HCLKIN,
    input  logic RESETN,
    input  logic CALIB
);
  localparam int DIV = (DIV_MODE == "5") ? 5 : (DIV_MODE == "4") ? 4 : 2;
  int   edges = 0;  // HCLKIN edges since the last CLKOUT edge
  logic hclk_q = 1'b0;  // HCLKIN's last value: its source starts at 0

  // only real changes count: the port's x-to-0 at time 0 is none
  always @(HCLKIN) if (HCLKIN !== hclk_q) begin
    hclk_q = HCLKIN;
    if (RESETN !== 1'b1) begin
      CLKOUT = 1'b0;
      edges  = 0;
    end
    else if (++edges == DIV) begin
      CLKOUT = ~CLKOUT;
      edges  = 0;
    end
  end
endmodule : CLKDIV

module ODDR #(
    parameter bit INIT      = 1'b0,
    parameter bit TXCLK_POL = 1'b0
) (
    output logic Q0,
    output logic Q1,
    input  logic D0,
    input  logic D1,
    input  logic TX,
    input  logic CLK
);
  logic d0 = INIT, d1 = INIT;

  always @(posedge CLK) begin
    d0 <= D0;
    d1 <= D1;
  end

  assign Q0 = CLK ? d0 : d1;
  assign Q1 = 1'b0;
endmodule : ODDR

module OSER10 #(
    parameter string GSREN = "false",
    parameter string LSREN = "true"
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
    input  logic PCLK,
    input  logic FCLK,
    input  logic RESET
);
  logic [9:0] word = '0, sh = '0;
  int n = 0;

  always @(posedge PCLK) begin
    word <= {D9, D8, D7, D6, D5, D4, D3, D2, D1, D0};
  end

  // a bit at each FCLK edge; a new word every 10 of them
  always @(FCLK) begin
    if (RESET === 1'b1) begin
      Q = 1'b0;
      n = 0;
    end
    else begin
      if (n == 0) begin
        sh = word;
      end
      Q  = sh[0];
      sh = sh >> 1;
      n  = (n == 9) ? 0 : n + 1;
    end
  end
endmodule : OSER10

module TLVDS_OBUF (
    output logic O,
    output logic OB,
    input  logic I
);
  assign O  = I;
  assign OB = ~I;
endmodule : TLVDS_OBUF

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
