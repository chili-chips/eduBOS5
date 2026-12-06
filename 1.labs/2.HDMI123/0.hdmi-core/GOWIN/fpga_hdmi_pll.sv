// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Gowin GW2AR-18 (Tang Nano 20K) clocks for HDMI: the rPLL makes the 5x
//   serial clock from the board's 27 MHz, CLKDIV divides it by 5 into the
//   pixel clock. Then the reset, synchronized to the pixel clock.
//
//   rPLL: CLKOUT = 27 MHz x (FBDIV_SEL + 1) / (IDIV_SEL + 1),
//         VCO    = CLKOUT x ODIV_SEL
//   GW2AR-18 C8/I7 limits (DS226, table 3-19): PFD (27 MHz / (IDIV_SEL + 1))
//   3 to 500 MHz, VCO 500 to 1250 MHz, CLKOUT up to 625 MHz.
//
//   MODE               IDIV FBDIV ODIV  PFD MHz  VCO MHz  clk_ser MHz  clk_pix MHz
//   MODE_1280X720_CEA    3   54    2     6.75    742.5    371.25       74.25
//   MODE_1280X720_RB2    4   55    2     5.4     604.8    302.4        60.48
//   MODE_1024X768_RB2    2   28    2     9       522      261          52.2
//   MODE_800X600_RB2     0    5    4    27       648      162          32.4
//   MODE_1280X960_RB2    0   14    2    27       810      405          81
//
//   All inside the limits. The rPLL dividers are whole numbers, so some
//   modes run a little off the standard's clock (hdmi_pkg).
//==========================================================================

module fpga_hdmi_pll
  import hdmi_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_RB2
) (
    input  logic clk_27,   // 27 MHz from the board
    output logic srst_n,   // reset, synchronized to clk_pix
    output logic clk_ser,  // 5x pixel clock, for the serializers
    output logic clk_pix   // pixel clock
);

  // the rPLL dividers of each mode
  function automatic int idiv(video_mode_e m);
    unique case (m)
      MODE_1280X720_CEA: begin
        return 3;
      end
      MODE_1280X720_RB2: begin
        return 4;
      end
      MODE_1024X768_RB2: begin
        return 2;
      end
      default: begin
        return 0;
      end
    endcase
  endfunction : idiv

  function automatic int fbdiv(video_mode_e m);
    unique case (m)
      MODE_1280X720_CEA: begin
        return 54;
      end
      MODE_1280X720_RB2: begin
        return 55;
      end
      MODE_1024X768_RB2: begin
        return 28;
      end
      MODE_800X600_RB2: begin
        return 5;
      end
      default: begin
        return 14;
      end
    endcase
  endfunction : fbdiv

  localparam int IDIV_SEL  = idiv(MODE);
  localparam int FBDIV_SEL = fbdiv(MODE);
  localparam int ODIV_SEL  = (MODE == MODE_800X600_RB2) ? 4 : 2;

  //--------------------------------------
  // 27 MHz -> 5x pixel clock -> pixel clock
  //--------------------------------------
  logic pll_lock;

  rPLL #(
      .DEVICE           ("GW2AR-18C"),
      .FCLKIN           ("27"),
      .DYN_IDIV_SEL     ("false"),
      .IDIV_SEL         (IDIV_SEL),
      .DYN_FBDIV_SEL    ("false"),
      .FBDIV_SEL        (FBDIV_SEL),
      .DYN_ODIV_SEL     ("false"),
      .ODIV_SEL         (ODIV_SEL),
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
      .CLKOUT   (clk_ser),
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

  CLKDIV #(
      .DIV_MODE ("5"),
      .GSREN    ("false")
  ) u_div (
      .CLKOUT (clk_pix),
      .HCLKIN (clk_ser),
      .RESETN (pll_lock),
      .CALIB  (1'b0)
  );

  //--------------------------------------
  // Reset: on at once while the PLL is not locked, off on clk_pix
  //--------------------------------------
  logic srst_n_pipe;

  always_ff @(negedge pll_lock or posedge clk_pix) begin
    if (pll_lock == 1'b0) begin
      srst_n_pipe <= 1'b0;
      srst_n      <= 1'b0;
    end
    else begin
      srst_n_pipe <= 1'b1;
      srst_n      <= srst_n_pipe;
    end
  end

endmodule : fpga_hdmi_pll

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
