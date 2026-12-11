// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 7, UART: the numbers both ends of the line must agree on.
//
//   One bit lasts 1/115200 s. In clocks of 108 MHz that is 937.5 clocks.
//   A counter counts whole clocks, so we round to the nearest whole number.
//   Each bit then comes out a tiny bit long. How long, and does it matter?
//   That is challenge 2 of the README.
//==========================================================================

package lab_7_pkg;

  localparam int CLK_HZ = 108_000_000;  // the system clock, fpga_pll's
  localparam int BAUD   = 115_200;      // bits per second, the PC's terminal setting

  // clocks per bit, rounded to the nearest whole clock
  function automatic int bit_clks(int clk_hz, int baud);
    return (clk_hz + baud / 2) / baud;
  endfunction

endpackage : lab_7_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------
