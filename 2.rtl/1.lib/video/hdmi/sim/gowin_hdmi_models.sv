// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Simulation models of the Gowin primitives the HDMI core instantiates
// (0.hdmi-core/GOWIN): only what the benches need. Not for synthesis:
// Gowin EDA has the real ones.
//   rPLL        CLKOUT = 27 MHz x (FBDIV_SEL + 1) / (IDIV_SEL + 1), free
//               running from time 0; LOCK after 1 us. CLKIN only names the
//               input
//   CLKDIV      HCLKIN / 5 (DIV_MODE "5" only), from RESETN high
//   OSER10      10:1 serializer: D0..D9 taken on PCLK, sent D0 first, one
//               bit per FCLK edge (FCLK = 5x PCLK)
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
    output logic       CLKOUT = 1'b0,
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
  assign CLKOUTD3 = 1'b0;
endmodule : rPLL

module CLKDIV #(
    parameter string DIV_MODE = "5",
    parameter string GSREN    = "false"
) (
    output logic CLKOUT = 1'b0,
    input  logic HCLKIN,
    input  logic RESETN,
    input  logic CALIB
);
  int cnt = 0;

  // high for 2 HCLKIN periods, low for 3; HCLKIN's rising edges only
  always @(posedge HCLKIN or negedge RESETN) begin
    if (!RESETN) begin
      cnt    <= 0;
      CLKOUT <= 1'b0;
    end
    else begin
      cnt    <= (cnt == 4) ? 0 : cnt + 1;
      CLKOUT <= (cnt == 4) | (cnt == 0);
    end
  end
endmodule : CLKDIV

module OSER10 #(
    parameter string GSREN = "false",
    parameter string LSREN = "true"
) (
    output logic Q = 1'b0,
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
  logic [9:0] word;    // taken on PCLK
  logic [9:0] shift;   // being sent
  int         bitn = 10;  // the next bit of shift to send; 10: none
  logic       pclk_q = 1'b0;  // PCLK at the last FCLK edge

  always @(posedge PCLK) begin
    word <= {D9, D8, D7, D6, D5, D4, D3, D2, D1, D0};
  end

  // one bit per FCLK edge, 10 per PCLK period: a new word at the first FCLK
  // edge that sees PCLK high. The clocks and RESET come out of x at time 0:
  // an unknown RESET resets, an unknown PCLK is low
  always @(FCLK) begin
    pclk_q <= (PCLK === 1'b1);
    if (RESET !== 1'b0) begin
      Q    <= 1'b0;
      bitn <= 10;
    end
    else if ((PCLK === 1'b1) && !pclk_q) begin
      Q     <= word[0];
      shift <= word;
      bitn  <= 1;
    end
    else if (bitn < 10) begin
      Q    <= shift[bitn];
      bitn <= bitn + 1;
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
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
