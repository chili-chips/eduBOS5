// SPDX-FileCopyrightText: 2024 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The Gowin rPLL of the Tang Nano 20K, and the reset of its clock.
//   One clock from the 27 MHz oscillator:
//
//     clk = 27 MHz x MULT / DIV
//
//   Settings in use:
//     108 MHz    MULT 4          eduSOC, most labs (the default)
//     54 MHz     MULT 2          CPU123 labs
//     33.75 MHz  MULT 5, DIV 4   the RGB LCD's pixel clock
//
//   ODIV_SEL is not a parameter: it is the smallest legal divider that
//   puts the VCO (clk x ODIV_SEL) at 500 MHz or more.
//   GW2AR-18 limits (DS226): PFD 3..500 MHz, VCO 500..1250 MHz, CLKOUT
//   at most 625 MHz. A setting outside them fails at elaboration.
//
//   srst_n asserts at once (force_rst, or the PLL not locked). It
//   releases on clk, after two flops.
//==========================================================================

module fpga_pll #(
    parameter int MULT = 4,  // rPLL FBDIV_SEL + 1: 1..64
    parameter int DIV  = 1   // rPLL IDIV_SEL + 1: 1..9 (PFD 3 MHz or more)
) (
    input  logic clk_27,     // the board's 27 MHz oscillator
    input  logic force_rst,  // 1 to force reset

    output logic srst_n,     // reset, synchronized to clk
    output logic clk         // 27 MHz x MULT / DIV
);

  // the smallest legal ODIV_SEL with a VCO of 500 MHz or more
  function automatic int odiv_sel(input int mult, input int div);
    int odiv;
    int cand;
    odiv = 128;
    for (int i = 10; i >= 0; i--) begin
      cand = (i < 4) ? (2 << i) : (16 * (i - 2));  // 2, 4, 8, 16, 32, 48 .. 128
      if (27_000 * mult * cand >= 500_000 * div) begin
        odiv = cand;
      end
    end
    return odiv;
  endfunction

  localparam int ODIV     = odiv_sel(MULT, DIV);
  localparam int FREQ_KHZ = 27_000 * MULT / DIV;  // clk, rounded down
  localparam int VCO_KHZ  = FREQ_KHZ * ODIV;

  // elaboration checks: GW2AR-18 limits
  if ((MULT < 1) || (MULT > 64)) begin : g_bad_mult
    $error("fpga_pll: MULT = %0d; 1..64", MULT);
  end
  if ((DIV < 1) || (DIV > 9)) begin : g_bad_div
    $error("fpga_pll: DIV = %0d; 1..9, for a PFD of 3 MHz or more", DIV);
  end
  if ((27_000 * MULT * ODIV < 500_000 * DIV) || (VCO_KHZ > 1_250_000)) begin : g_bad_vco
    $error("fpga_pll: VCO %0d kHz; 500..1250 MHz", VCO_KHZ);
  end
  if (FREQ_KHZ > 625_000) begin : g_bad_clk
    $error("fpga_pll: clk %0d kHz; at most 625 MHz", FREQ_KHZ);
  end

  //--------------------------------------------------
  // Clock multiplier from 27 MHz
  //--------------------------------------------------
  logic pll_lock;

  rPLL #(
      .DEVICE           ("GW2AR-18C"),
      .FCLKIN           ("27"),
      .DYN_IDIV_SEL     ("false"),
      .IDIV_SEL         (DIV - 1),
      .DYN_FBDIV_SEL    ("false"),
      .FBDIV_SEL        (MULT - 1),
      .DYN_ODIV_SEL     ("false"),
      .ODIV_SEL         (ODIV),
      .PSDA_SEL         ("0000"),
      .DYN_DA_EN        ("true"),
      .DUTYDA_SEL       ("1000"),
      .CLKOUT_FT_DIR    (1'b1),
      .CLKOUTP_FT_DIR   (1'b1),
      .CLKOUT_DLY_STEP  (0),
      .CLKOUTP_DLY_STEP (0),
      .CLKFB_SEL        ("internal"),
      .CLKOUT_BYPASS    ("false"),
      .CLKOUTP_BYPASS   ("false"),
      .CLKOUTD_BYPASS   ("false"),
      .DYN_SDIV_SEL     (2),
      .CLKOUTD_SRC      ("CLKOUT"),
      .CLKOUTD3_SRC     ("CLKOUT")
  ) u_pll (
      .CLKOUT   (clk),
      .LOCK     (pll_lock),
      .CLKOUTP  (  /*LINT:OK*/),  // phase-shifted CLKOUT: not used
      .CLKOUTD  (  /*LINT:OK*/),  // CLKOUT / DYN_SDIV_SEL: not used
      .CLKOUTD3 (  /*LINT:OK*/),  // CLKOUT / 3: not used

      .RESET   (1'b0),
      .RESET_P (1'b0),
      .CLKIN   (clk_27),
      .CLKFB   (1'b0),
      .FBDSEL  ('0),
      .IDSEL   ('0),
      .ODSEL   ('0),
      .PSDA    ('0),
      .DUTYDA  ('0),
      .FDLY    ('0)
  );

  //--------------------------------------------------
  // Reset synchronizer
  //--------------------------------------------------
  logic  srst_n_pipe;
  logic  final_rst;
  // Logic on an asynchronous set can glitch. Here it is safe: force_rst
  // is a slow level (tied 0, or a reset from a flop), and so is LOCK.
  // A glitch only sets the synchronizer for a few clocks, never a false release.
  assign final_rst = force_rst | ~pll_lock;


  always_ff @(posedge final_rst or posedge clk) begin
    if (final_rst == 1'b1) begin
      srst_n_pipe <= 1'b0;
      srst_n      <= 1'b0;
    end
    else begin
      srst_n_pipe <= 1'b1;
      srst_n      <= srst_n_pipe;
    end
  end

endmodule : fpga_pll

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
