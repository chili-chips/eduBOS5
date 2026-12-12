// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
// Technology-specific GoWin PLL of the RGB LCD's pixel clock: 33.75 MHz
// (27 MHz x 5 / 4; VCO 540 MHz), and the reset of its clock domain. (HDMI's
// clocks: 1.labs/02.HDMI123/0.hdmi-core/GOWIN/fpga_hdmi_pll.sv.)
// rst_pix_n asserts at once (arst_n low, or the PLL not locked) and
// releases on clk_pix, after two of its flops.
//==========================================================================

module fpga_lcd_pll (
    input  logic clk_27,    // the board's 27 MHz oscillator
    input  logic arst_n,    // the system reset

    output logic clk_pix,   // the pixel clock
    output logic rst_pix_n  // the reset of the clk_pix domain
);

  logic pll_lock;

  rPLL #(
      .DEVICE           ("GW2AR-18C"),
      .FCLKIN           ("27"),
      .DYN_IDIV_SEL     ("false"),
      .IDIV_SEL         (3),            // 27 MHz / 4
      .DYN_FBDIV_SEL    ("false"),
      .FBDIV_SEL        (4),            // x 5
      .DYN_ODIV_SEL     ("false"),
      .ODIV_SEL         (16),           // VCO 540 MHz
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
      .CLKOUT   (clk_pix),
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

  // the reset of the clk_pix domain
  logic rst_n_pipe;
  logic rst_any_n;

  // Logic on an asynchronous clear can glitch; here it is safe: both inputs
  // are slow levels (the system reset from a flop, LOCK); a glitch would only
  // clear the synchronizer, a reset of a few clocks, never a false release
  assign rst_any_n = arst_n & pll_lock;

  always_ff @(negedge rst_any_n or posedge clk_pix) begin : _rst
    if (rst_any_n == 1'b0) begin
      rst_n_pipe <= 1'b0;
      rst_pix_n  <= 1'b0;
    end
    else begin
      rst_n_pipe <= 1'b1;
      rst_pix_n  <= rst_n_pipe;
    end
  end : _rst

endmodule : fpga_lcd_pll

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
