// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 13, part 1, the SPI flash as storage: the numbers of the lab.
//
//   The flash keeps a counter in a sector of its own: at each power-up and
//   each press of S1 it goes up by one. Five commands do it, as eduSOC's
//   flash driver (4.sw/drivers/flash.c) does:
//
//     03  read: 3 address bytes, then the data
//     06  write enable: before every erase and every program
//     20  erase the 4 KB sector at the address: every bit to 1
//     02  program a page: up to 256 bytes, bits only go from 1 to 0
//     05  read the status: bit 0, WIP, is 1 while it erases or programs
//
//   The counter is 8 decimal digits, 4 bits each (BCD): 00000042 is 42, and
//   the printer shows it as it is. An erased sector reads ff ff ff ff: no
//   decimal number, so the count starts at 0.
//==========================================================================

package lab_13_1_pkg;

  localparam int          CLK_HZ      = 108_000_000;  // the system clock, fpga_pll's
  localparam int          BAUD        = 115_200;      // the PC's terminal setting, as in lab 7

  // the flash commands
  localparam logic [ 7:0] CMD_READ    = 8'h03;
  localparam logic [ 7:0] CMD_WREN    = 8'h06;
  localparam logic [ 7:0] CMD_SE      = 8'h20;
  localparam logic [ 7:0] CMD_PP      = 8'h02;
  localparam logic [ 7:0] CMD_RDSR    = 8'h05;

  // the flash: 8 MB, 4 KB sectors (erase), 256-byte pages (program). The
  // FPGA loads its bitstream from address 0 at power-up: eduSOC's is
  // 907 418 bytes, uncompressed (4.sw/drivers/flash.h). Everything below
  // USER_START is the bitstream's: never erased, never programmed
  localparam logic [23:0] FLASH_SIZE  = 24'h80_0000;
  localparam logic [23:0] USER_START  = 24'h10_0000;
  localparam logic [23:0] LAST_SECTOR = 24'h7f_f000;  // the counter's home by default

  // the counter: 8 BCD digits, digit 7 the most significant
  typedef logic [7:0][3:0] bcd_t;

  // what the lab prints, byte 0 first
  typedef struct packed {
    logic [23:0] addr;      // [151:128] the sector
    bcd_t        count;     // [127:96] the new count
    bcd_t        erase_us;  // [95:64] how long the erase took (WIP 1)
    bcd_t        prog_us;   // [63:32] how long the program took
    bcd_t        readback;  // [31:0]  the count, read back
  } report_t;

  localparam int N_BYTES = $bits(report_t) / 8;  // 19

  // one decimal digit + 1, 9 back to 0: a table, so each bit is one LUT
  function automatic logic [3:0] digit_inc(input logic [3:0] d);
    unique case (d)
      4'd0:    return 4'd1;
      4'd1:    return 4'd2;
      4'd2:    return 4'd3;
      4'd3:    return 4'd4;
      4'd4:    return 4'd5;
      4'd5:    return 4'd6;
      4'd6:    return 4'd7;
      4'd7:    return 4'd8;
      4'd8:    return 4'd9;
      default: return 4'd0;
    endcase
  endfunction

  // v + 1, in decimal: a digit steps when all digits below it are 9
  function automatic bcd_t bcd_inc(input bcd_t v);
    bcd_t r;
    logic carry = 1'b1;
    for (int d = 0; d < 8; d++) begin
      r[d] = carry ? digit_inc(v[d]) : v[d];
      carry &= (v[d] == 4'd9);
    end
    return r;
  endfunction

  // 1: every digit is 0 to 9 (an erased sector, ff ff ff ff, is not); a
  // digit over 9 is 1x1x or 11xx
  function automatic logic bcd_valid(input bcd_t v);
    logic ok = 1'b1;
    for (int d = 0; d < 8; d++) begin
      ok &= ~(v[d][3] & (v[d][2] | v[d][1]));
    end
    return ok;
  endfunction

  //--------------------------------------
  // The text: two messages. '#' is a hex digit of the next byte of
  // report_t (text_printer)
  //--------------------------------------
  localparam logic [15:0] CRLF = 16'h0d0a;  // a terminal wants both: back, and down

  localparam int LEN_OK = 103;
  localparam int LEN_REFUSED = 50;
  localparam int LEN = LEN_OK + LEN_REFUSED;

  localparam logic [8*LEN-1:0] TEMPLATE = {
    "sector 0x######: count ########",
    CRLF,
    "erased in ######## us, programmed in ######## us, read back ########",
    CRLF,
    "sector 0x######: refused, the bitstream is there",
    CRLF
  };

  // clocks per UART bit, rounded to the nearest whole clock (lab 7: 938)
  function automatic int bit_clks(int clk_hz, int baud);
    return (clk_hz + baud / 2) / baud;
  endfunction

endpackage : lab_13_1_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 13: solid storage
// -----------------------------------------------------------------------------
