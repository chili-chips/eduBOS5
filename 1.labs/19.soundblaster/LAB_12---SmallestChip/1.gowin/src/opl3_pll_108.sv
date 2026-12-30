// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 12: the Tang Nano 20K's PLL at 108 MHz, the eduSOC's
//   clock (part 8). From the 27 MHz oscillator:
//
//     27 MHz x 4 = 108 MHz (VCO 864 MHz)
//
//   108 MHz / 2176 = 49 632 Hz, 0.17 % below the YMF262's rate: part 8's.
//   2176 = 64 x 34, so an I2S frame fits a sample: BCLK_HALF 34.
//
//   As 0.common's opl3_pll: the reset holds until the PLL locks, then
//   leaves in step with the clock.
//==========================================================================

module opl3_pll_108 (
    input  logic clk_27,  // the 27 MHz oscillator
    output logic srst_n,  // reset, synchronized to clk_108
    output logic clk_108  // the system clock
);

  logic pll_lock;

  rPLL #(
      .DEVICE           ("GW2AR-18C"),
      .FCLKIN           ("27"),
      .DYN_IDIV_SEL     ("false"),
      .IDIV_SEL         (0),            // / 1: 27 MHz to the phase detector
      .DYN_FBDIV_SEL    ("false"),
      .FBDIV_SEL        (3),            // x 4: CLKOUT 108 MHz
      .DYN_ODIV_SEL     ("false"),
      .ODIV_SEL         (8),            // VCO 864 MHz / 8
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
      .CLKOUT   (clk_108),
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

  //--------------------------------------
  // The reset: on until the PLL locks; released in step with the clock
  //--------------------------------------
  logic srst_n_pipe;
  logic unlocked;

  assign unlocked = ~pll_lock;

  always_ff @(posedge unlocked or posedge clk_108) begin : _rst
    if (unlocked == 1'b1) begin
      srst_n_pipe <= 1'b0;
      srst_n      <= 1'b0;
    end
    else begin
      srst_n_pipe <= 1'b1;
      srst_n      <= srst_n_pipe;
    end
  end : _rst

endmodule : opl3_pll_108
