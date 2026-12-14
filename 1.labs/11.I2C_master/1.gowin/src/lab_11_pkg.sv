// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 11, I2C master: the numbers of the lab in one place.
//
//   A monitor keeps its EDID (VESA E-EDID) in a small memory that answers
//   at I2C address 0x50, on the HDMI cable's DDC lines. Its first 128
//   bytes:
//
//      0..  7  the header: 00 ff ff ff ff ff ff 00
//      8..  9  the maker: three letters, 5 bits each ('A' is 1)
//     54..125  4 descriptors of 18 bytes; the one that starts 00 00 00 fc
//              holds the monitor's name: 13 characters from its byte 5,
//              ended by 0a
//     127      the checksum: all 128 bytes add up to 0 (mod 256)
//==========================================================================

package lab_11_pkg;

  localparam int         CLK_HZ    = 108_000_000;         // the system clock, fpga_pll's
  localparam int         CLK_MHZ   = CLK_HZ / 1_000_000;
  localparam int         BAUD      = 115_200;             // the PC's terminal setting, as in lab 7

  localparam logic [6:0] EDID_ADDR = 7'h50;               // the monitor's EDID on the I2C bus
  localparam int         N_EDID    = 128;                 // the bytes we read
  localparam int         DESC_0    = 54;                  // the first descriptor
  localparam int         DESC_LEN  = 18;                  // the bytes of one
  localparam int         N_DESC    = 4;
  localparam logic [7:0] TAG_NAME  = 8'hfc;               // a descriptor with the name
  localparam int         NAME_LEN  = 13;                  // its characters

  // the name: name[0] is its first character
  typedef logic [NAME_LEN-1:0][7:0] name_t;

  // what we learn from the 128 bytes
  typedef struct packed {
    logic        acked;   // [121]   the monitor answered at 0x50
    logic        sum_ok;  // [120]   the bytes add up to 0
    logic [15:0] maker;   // [119:104] bytes 8, 9
    name_t       name;    // [103:0]
  } edid_t;

  // a string as a name: a string's first character is its top byte
  function automatic name_t to_name(input logic [8*NAME_LEN-1:0] s);
    name_t r;
    for (int j = 0; j < NAME_LEN; j++) begin
      r[j] = s[8*(NAME_LEN-1-j)+:8];
    end
    return r;
  endfunction

  // clocks per UART bit, rounded to the nearest whole clock (lab 7: 938)
  function automatic int bit_clks(int clk_hz, int baud);
    return (clk_hz + baud / 2) / baud;
  endfunction

endpackage : lab_11_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 11: I2C master
// -----------------------------------------------------------------------------
