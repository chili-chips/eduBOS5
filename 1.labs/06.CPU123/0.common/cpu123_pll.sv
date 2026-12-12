// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The clock and reset of the CPU123 labs 2 to 9 on the Tang Nano 20K:
//   the 27 MHz oscillator times 2, 54 MHz, from a Gowin rPLL, and a reset
//   that holds until the PLL locks. Not eduSOC's 108 MHz (fpga_pll): the
//   labs' CPUs do a whole instruction step (register file, ALU, next PC)
//   in one clock, and that takes longer than 9.26 ns: at 108 MHz, labs 4
//   and 5 miss timing (Fmax 83 and 77 MHz). At 54 MHz they meet it
//   (Gowin 1.9.12.04: lab 4 70.7 MHz, lab 5 57.6 MHz). Lab 6 reads Gowin's
//   timing report: what sets that limit.
//
//   rPLL: CLKOUT = 27 MHz x (FBDIV_SEL + 1) / (IDIV_SEL + 1) = 54 MHz; its
//   VCO, CLKOUT x ODIV_SEL = 864 MHz, must be in 500..1250 MHz (GW2AR-18C
//   datasheet, DS226).
//==========================================================================

module cpu123_pll (
    input  logic clk_27,  // 27 MHz oscillator
    output logic srst_n,  // reset, low until the PLL locks; synchronous to clk
    output logic clk      // 54 MHz
);

  logic pll_lock;

  rPLL #(
      .DEVICE           ("GW2AR-18C"),
      .FCLKIN           ("27"),
      .DYN_IDIV_SEL     ("false"),
      .IDIV_SEL         (0),
      .DYN_FBDIV_SEL    ("false"),
      .FBDIV_SEL        (1),
      .DYN_ODIV_SEL     ("false"),
      .ODIV_SEL         (16),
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
      .RESET    (1'b0),
      .RESET_P  (1'b0),
      .CLKIN    (clk_27),
      .CLKFB    (1'b0),
      .FBDSEL   ('0),
      .IDSEL    ('0),
      .ODSEL    ('0),
      .PSDA     ('0),
      .DUTYDA   ('0),
      .FDLY     ('0)
  );

  //--------------------------------------------------
  // Reset synchronizer: on at once when the PLL loses its lock, off two
  // clocks after it locks, on a clock edge
  //--------------------------------------------------
  logic srst_n_pipe;
  logic no_lock;

  assign no_lock = ~pll_lock;

  always_ff @(posedge no_lock or posedge clk) begin : _rst_sync
    if (no_lock == 1'b1) begin
      srst_n_pipe <= 1'b0;
      srst_n      <= 1'b0;
    end
    else begin
      srst_n_pipe <= 1'b1;
      srst_n      <= srst_n_pipe;
    end
  end : _rst_sync

endmodule : cpu123_pll

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 labs 2 to 9: clock and reset
// -----------------------------------------------------------------------------
