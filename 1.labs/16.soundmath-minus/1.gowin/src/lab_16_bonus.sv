// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 16's bonus, timing closure: lab_16 with one pipeline register on
//   its critical path, the envelope's env_pick (synth_voices, ENV_PIPE).
//   The same pins, the same sound; each voice takes one clock more.
//   Build it with run-gowin-bonus.tcl; the README's bonus section tells
//   the story.
//==========================================================================

module lab_16_bonus (
    input  logic       clk_27,
    input  logic       btn_s1,
    input  logic       btn_s2,

    output logic       i2s_bclk,
    output logic       i2s_lrck,
    output logic       i2s_din,
    output logic       pa_en,

    output logic [5:0] led_n
);

  lab_16 #(
      .ENV_PIPE (1'b1)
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

endmodule : lab_16_bonus

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 16: soundmath-minus, the timing-closure bonus
// -----------------------------------------------------------------------------
