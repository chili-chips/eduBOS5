// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 15, step 4: lab_15's chip with the rolled CORDIC, one stage used 16 times: a sine sample every 17 clocks; and
//   no cordic_rotate (ROTATE 0): no AM in the CORDIC, no pan, both
//   channels the same. The rest is lab_15 as it is.
//==========================================================================

module lab_15_4
(
    input  logic       clk_27,
    input  logic       btn_s1,
    input  logic       btn_s2,
    output logic       i2s_bclk,
    output logic       i2s_lrck,
    output logic       i2s_din,
    output logic       pa_en,
    output logic [5:0] led_n
);

  lab_15 #(
      .CORDIC (synth_pkg::CORDIC_ROLLED),
      .ROTATE (1'b0)
  ) u_lab (
      .clk_27   (clk_27),
      .btn_s1   (btn_s1),
      .btn_s2   (btn_s2),
      .i2s_bclk (i2s_bclk),
      .i2s_lrck (i2s_lrck),
      .i2s_din  (i2s_din),
      .pa_en    (pa_en),
      .led_n    (led_n)
  );

endmodule : lab_15_4

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 15: soundbeeps, step 4
// -----------------------------------------------------------------------------
