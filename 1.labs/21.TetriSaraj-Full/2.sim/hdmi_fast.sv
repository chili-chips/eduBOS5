// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 21: TetriSaraj, the full game
// -----------------------------------------------------------------------------
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// In place of HDMI's PLL and serializers, for tb_lab_21 only: the pixel clock
// without the 371 MHz serial one, which would take most of the simulator's
// time. The bench checks each pixel just before them; the pins are the
// business of lab 2's and eduSOC's benches.
//==========================================================================

module fpga_hdmi_pll
  import hdmi_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_CEA
) (
    input  logic clk_27,
    output logic srst_n,   //o the pixel clock's reset: low until it runs
    output logic clk_ser,  //o stands still
    output logic clk_pix   //o 74.25 MHz
);

  assign clk_ser = 1'b0;

  initial begin
    clk_pix = 1'b0;
    srst_n  = 1'b0;
    repeat (100) @(posedge clk_27);
    repeat (16) #6.734ns clk_pix = ~clk_pix;
    srst_n = 1'b1;
    forever #6.734ns clk_pix = ~clk_pix;
  end

endmodule : fpga_hdmi_pll

module fpga_oser10 (
    input  logic       srst_n,
    input  logic       clk_pix,
    input  logic       clk_ser,
    input  logic [9:0] d,
    output logic       q
);

  assign q = d[0] & srst_n;

endmodule : fpga_oser10

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 21: TetriSaraj, the full game
// -----------------------------------------------------------------------------
