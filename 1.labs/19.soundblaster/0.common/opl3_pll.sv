// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19: the Tang Nano 20K's PLL for the OPL3. From the 27 MHz
//   oscillator it makes 35 MHz, the lab's one clock:
//
//     27 MHz / 9 x 35 = 105 MHz (VCO 840 MHz); CLKOUTD3: 105 / 3 = 35 MHz
//
//   35 MHz / 704 = 49 715.909 Hz: the YMF262's 14.31818 MHz / 288,
//   exactly. 704 = 64 x 11, so an I2S frame fits a sample: BCLK_HALF 11.
//
//   Why not 105 MHz: opl3_fpga reaches about 67 MHz on this chip. Why not
//   fpga_pll's 108 MHz, or 54 MHz: 49 632 Hz, 0.17 % flat. No other clock
//   from 27 MHz divides into 49 715.909 Hz and 64 x a whole number.
//
//   As fpga_pll (2.rtl/1.lib/0.vendor/GOWIN): the reset holds until the
//   PLL locks, then leaves in step with the clock.
//==========================================================================

module opl3_pll (
    input  logic clk_27,  // the 27 MHz oscillator
    output logic srst_n,  // reset, synchronized to clk_35
    output logic clk_35   // the system clock
);

  logic pll_lock;

  rPLL #(
      .DEVICE           ("GW2AR-18C"),
      .FCLKIN           ("27"),
      .DYN_IDIV_SEL     ("false"),
      .IDIV_SEL         (8),           // / 9: 3 MHz to the phase detector
      .DYN_FBDIV_SEL    ("false"),
      .FBDIV_SEL        (34),          // x 35: CLKOUT 105 MHz
      .DYN_ODIV_SEL     ("false"),
      .ODIV_SEL         (8),           // VCO 840 MHz / 8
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
      .CLKOUTD3_SRC     ("CLKOUT")         // CLKOUTD3: CLKOUT / 3
  ) u_pll (
      .CLKOUT   (  /*LINT:OK*/),  // 105 MHz: too fast for opl3_fpga
      .LOCK     (pll_lock),
      .CLKOUTP  (  /*LINT:OK*/),  // phase-shifted CLKOUT: not used
      .CLKOUTD  (  /*LINT:OK*/),  // CLKOUT / DYN_SDIV_SEL: not used
      .CLKOUTD3 (clk_35),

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

  always_ff @(posedge unlocked or posedge clk_35) begin : _rst
    if (unlocked == 1'b1) begin
      srst_n_pipe <= 1'b0;
      srst_n      <= 1'b0;
    end
    else begin
      srst_n_pipe <= 1'b1;
      srst_n      <= srst_n_pipe;
    end
  end : _rst

endmodule : opl3_pll

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
