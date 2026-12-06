// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Clock, reset and time base of eduSOC, for the Tang Nano 20K:
//    - clk_108: the 27 MHz oscillator x 4 (fpga_pll), the one system clock
//    - srst_n:  the reset, active low: asserts at once (PLL not locked, or
//               force_rst), releases on clk_108 (fpga_pll synchronizes it)
//    - strobe_54: high every 2nd clock: the SDRAM controller's rate
//    - tick_1us:  a one-clock pulse every 1 us, always in a strobe_54
//               clock, so a block that runs on strobe_54 sees each one
//==========================================================================

module clk_rst_gen
  import soc_pkg::*;
(
    input  logic clk_27,     // the board's 27 MHz oscillator
    input  logic force_rst,  // 1: reset everything

    output logic clk_108,
    output logic srst_n,
    output logic strobe_54,
    output logic tick_1us
);

  localparam int NUM_1US_STB54 = CLK_MHZ / 2;  // strobe_54 clocks in 1 us

  if ((CLK_MHZ % 2) != 0) begin : g_bad_clk
    $error("clk_rst_gen: the 1 us tick needs an even CLK_MHZ");
  end

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (force_rst),
      .srst_n    (srst_n),
      .clk_108   (clk_108)
  );

  // strobe_54 and the 1 us tick, counted in strobe_54 clocks
  cnt_1us_t cnt_1us;

  always_ff @(negedge srst_n or posedge clk_108) begin
    if (srst_n == 1'b0) begin
      strobe_54 <= 1'b0;
      tick_1us  <= 1'b0;
      cnt_1us   <= '0;
    end
    else begin
      strobe_54 <= ~strobe_54;
      tick_1us  <= 1'b0;
      if (strobe_54 == 1'b0) begin  // the next clock is a strobe_54 one
        tick_1us <= (cnt_1us == cnt_1us_t'(NUM_1US_STB54 - 1));
        if (cnt_1us == cnt_1us_t'(NUM_1US_STB54 - 1)) begin
          cnt_1us <= '0;
        end
        else begin
          cnt_1us <= cnt_1us + cnt_1us_t'(1);
        end
      end
    end
  end

endmodule : clk_rst_gen

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
