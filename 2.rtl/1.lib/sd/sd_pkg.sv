// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The microSD card: its two checksums, for both modes (SD Physical Layer
//   Simplified Specification, 4.5 "Cyclic Redundancy Code"):
//
//     CRC7   G(x) = x^7 + x^3 + 1               on every command and on
//                                               most responses
//     CRC16  G(x) = x^16 + x^12 + x^5 + 1       on every data block, one
//            (CCITT)                            per data line
//
//   Both start at 0 and take the bits most significant first. A CRC is
//   the remainder of a long division by G(x): one bit in, shift, and
//   subtract (XOR) G when a 1 falls out of the top. The *_bit functions
//   are one step of that; the *_byte functions are 8 steps, for logic
//   that sends or takes a byte a clock.
//
//   A command's last byte is {CRC7, 1}: the CRC of the first 5 bytes, then
//   the end bit. CMD0 with argument 0 gives 95, CMD8 with 1aa gives 87.
//==========================================================================

package sd_pkg;

  localparam logic [ 6:0] CRC7_POLY  = 7'h09;     // x^3 + 1; the x^7 is the bit that falls out
  localparam logic [15:0] CRC16_POLY = 16'h1021;  // x^12 + x^5 + 1

  function automatic logic [6:0] crc7_bit(input logic [6:0] crc, input logic b);
    return {crc[5:0], 1'b0} ^ ((crc[6] ^ b) ? CRC7_POLY : 7'h00);
  endfunction

  function automatic logic [15:0] crc16_bit(input logic [15:0] crc, input logic b);
    return {crc[14:0], 1'b0} ^ ((crc[15] ^ b) ? CRC16_POLY : 16'h0000);
  endfunction

  function automatic logic [6:0] crc7_byte(input logic [6:0] crc, input logic [7:0] b);
    logic [6:0] c = crc;
    for (int i = 7; i >= 0; i--) begin
      c = crc7_bit(c, b[i]);
    end
    return c;
  endfunction

  function automatic logic [15:0] crc16_byte(input logic [15:0] crc, input logic [7:0] b);
    logic [15:0] c = crc;
    for (int i = 7; i >= 0; i--) begin
      c = crc16_bit(c, b[i]);
    end
    return c;
  endfunction

endpackage : sd_pkg

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
