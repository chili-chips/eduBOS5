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
//
//   The bonus, 2 Mbaud: 108 MHz / 2 000 000 = 54 clocks a bit, exact. The
//   rate is lab_7's UART_BAUD; its default is UART_BAUD_DEFAULT below (the
//   same parameter as Elreg-Phase2's UART). Any rate other than 115200
//   must be a whole number of clocks a bit: 1, 1.5, 2 or 3 Mbaud.
//
//   The stream test (the bonus): the PC sends CMD_STREAM, then two bytes,
//   burst and gap; the chip then sends packets back to back, until
//   CMD_STOP. A packet is 8 bytes, byte 0 first:
//
//     | seq[7:0] | seq[15:8] | seq[23:16] | seq[31:24] | 55 | AA | FF | sum |
//
//   seq counts the packets from 0; sum makes the 8 bytes add up to 0.
//==========================================================================

package lab_7_pkg;

  localparam int CLK_HZ            = 108_000_000;  // the system clock, fpga_pll's
  localparam int UART_BAUD_DEFAULT = 115_200;  // the PC's terminal setting; the bonus: 2_000_000

  // clocks per bit, rounded to the nearest whole clock
  function automatic int bit_clks(int clk_hz, int baud);
    return (clk_hz + baud / 2) / baud;
  endfunction

  //--------------------------------------
  // The stream test
  //--------------------------------------
  localparam logic [7:0] CMD_STREAM = 8'h02;  // Ctrl-B, then burst and gap
  localparam logic [7:0] CMD_STOP   = 8'h03;  // Ctrl-C: stop after this packet

  typedef struct packed {
    logic [7:0]  sum;  // [63:56] byte 7: the 8 bytes add up to 0
    logic [7:0]  ff;   // [55:48] byte 6: 0xFF
    logic [7:0]  aa;   // [47:40] byte 5: 0xAA
    logic [7:0]  h55;  // [39:32] byte 4: 0x55
    logic [31:0] seq;  // [31:0]  bytes 0 to 3, low byte first
  } packet_t;

  function automatic packet_t make_packet(logic [31:0] seq);
    packet_t p;
    p.seq = seq;
    p.h55 = 8'h55;
    p.aa  = 8'hAA;
    p.ff  = 8'hFF;
    p.sum = 8'h02 - (seq[7:0] + seq[15:8] + seq[23:16] + seq[31:24]);  // 55+AA+FF = 1FE
    return p;
  endfunction

endpackage : lab_7_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------
