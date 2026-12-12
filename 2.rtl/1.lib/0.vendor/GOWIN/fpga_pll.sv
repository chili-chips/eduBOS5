// SPDX-FileCopyrightText: 2024 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
// Technology-specific GoWin PLL. From external 27MHz source, creates:
//   - 108MHz system clock
//==========================================================================

module fpga_pll (
    input  logic clk_27,     // 27MHz for the Sipeed GoWin board
    input  logic force_rst,  // 1 to force reset

    output logic srst_n,     // reset, synchronized to clk_108
    output logic clk_108     // 4x clock: 108MHz, the system clock
);

  //--------------------------------------------------
  //-- Clock multiplier from 27MHz
  //--------------------------------------------------
  logic pll_lock;

  rPLL #(
      //.DEVICE           ("GW1NR-9C"),
      .DEVICE           ("GW2AR-18C"),
      .FCLKIN           ("27"),
      .DYN_IDIV_SEL     ("false"),
      .IDIV_SEL         (0),
      .DYN_FBDIV_SEL    ("false"),
      .FBDIV_SEL        (3),
      .DYN_ODIV_SEL     ("false"),
      .ODIV_SEL         (8),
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

  //--------------------------------------------------
  // Reset synchronizer
  //--------------------------------------------------
  logic  srst_n_pipe;
  logic  final_rst;
  // Logic on an asynchronous set can glitch; here it is safe: force_rst is
  // tied 0 in every design here, and LOCK changes slowly. A glitch would only
  // set the synchronizer, a reset of a few clocks, never a false release
  assign final_rst = force_rst | ~pll_lock;


  always_ff @(posedge final_rst or posedge clk_108) begin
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
