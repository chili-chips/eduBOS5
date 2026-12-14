// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 10, SPI master: the numbers of the lab in one place.
//
//   The flash speaks SPI mode 0, most significant bit first. It knows many
//   commands; we use two of them:
//
//     9f  read the JEDEC ID: 3 bytes come back (maker, type, size)
//     03  read: 3 address bytes go out, then data comes back, byte after
//         byte, for as long as CS_n stays low
//
//   SCK is clk / (2 x (SPI_DIV + 1)), SPI_DIV a parameter of lab_10: 3
//   gives 108 MHz / 8 = 13.5 MHz, as eduSOC's.
//==========================================================================

package lab_10_pkg;

  localparam int          CLK_HZ    = 108_000_000;    // the system clock, fpga_pll's
  localparam int          BAUD      = 115_200;        // the PC's terminal setting, as in lab 7

  // the two flash commands, and where the read starts
  localparam logic [ 7:0] CMD_RDID  = 8'h9f;
  localparam logic [ 7:0] CMD_READ  = 8'h03;
  localparam logic [23:0] READ_ADDR = 24'h00_0000;    // line_printer says 0x000000

  // the bytes we keep: 3 of the ID, then 16 of the flash
  localparam int          N_ID      = 3;
  localparam int          N_DATA    = 16;
  localparam int          N_BYTES   = N_ID + N_DATA;

  // all of them in one vector: got[0] is the ID's first byte, got[3] the
  // flash's byte at READ_ADDR
  typedef logic [N_BYTES-1:0][7:0] got_t;

  // clocks per UART bit, rounded to the nearest whole clock (lab 7: 938)
  function automatic int bit_clks(int clk_hz, int baud);
    return (clk_hz + baud / 2) / baud;
  endfunction

endpackage : lab_10_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 10: SPI master
// -----------------------------------------------------------------------------
