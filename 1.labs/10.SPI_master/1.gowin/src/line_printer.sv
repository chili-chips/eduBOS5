// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Prints the bytes of flash_reader as text, in hex, to the UART
//   transmitter. Two lines, the same as eduSOC's flash example in C:
//
//     flash ID: 0b 40 17
//     bytes at 0x000000: a5 b4 87 ... (16 bytes)
//
//   The text comes from a template. Each '#' in it is a hex digit: the
//   first '#' of a pair is the high half of the next byte, the second its
//   low half. Every other character goes out as it is.
//
//   valid/take, as lab 7's uart_tx wants it: the character waits at data
//   while valid is 1; take says it is gone, and i steps to the next one.
//
//   Two flops between i and data, so that each clock has little to do at
//   108 MHz:
//     clock 1  the template is a ROM: t_char = TEMPLATE[i], and the half
//              of byte k a '#' would show (nibble)
//     clock 2  data = t_char, or the hex digit of nibble
//   So after i steps, its character is ready two clocks later (fresh),
//   and valid waits for it. A UART character lasts 9380 clocks: two more
//   cost nothing.
//==========================================================================

module line_printer
  import lab_10_pkg::*;
(
    input  logic       clk,
    input  logic       srst_n,

    input  logic       go,      // one clock: print got
    input  got_t       got,     // the bytes; they must not change while busy
    output logic       busy,    // 1: printing

    output logic       valid,   // to uart_tx: a character waits at data
    output logic [7:0] data,
    input  logic       take
);

  localparam logic [15:0] CRLF = 16'h0d0a;  // a terminal wants both: back, and down

  localparam int LEN = 88;  // characters in the template
  localparam logic [8*LEN-1:0] TEMPLATE = {
    "flash ID: ## ## ##",
    CRLF,
    "bytes at 0x000000: ## ## ## ## ## ## ## ## ## ## ## ## ## ## ## ##",
    CRLF
  };

  // a hex digit in ASCII: a table of 16 characters, 0 to f
  localparam logic [8*16-1:0] HEX = "0123456789abcdef";

  localparam int I_W = $clog2(LEN);
  localparam int K_W = $clog2(N_BYTES);

  logic [I_W-1:0] i;  // the template's character on its way
  logic [K_W-1:0] k;  // the byte its next '#' shows
  logic           low;  // the next '#' is the low half of byte k
  logic [    1:0] fresh;  // clocks since i stepped, as a row of 1s: 11 is two
  logic           ready;  // data holds the character i
  logic [    7:0] t_char;  // the template's character i (clock 1)
  logic [    3:0] nibble;  // the half of byte k a '#' shows (clock 1)

  function automatic logic [7:0] hex_char(input logic [3:0] v);
    return HEX[8*(15-int'(v))+:8];
  endfunction

  assign ready = fresh[1];
  assign valid = busy & ready;

  //--------------------------------------
  // Clock 1: the template and the byte. Clock 2: the character.
  // t_char has a reset: _walk decides by it (a '#' or not)
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _template
    if (srst_n == 1'b0) begin
      t_char <= '0;
    end
    else begin
      t_char <= TEMPLATE[8*(LEN-1-int'(i))+:8];  // character 0 is the leftmost
    end
  end : _template

  always_ff @(posedge clk) begin : _char
    nibble <= low ? got[k][3:0] : got[k][7:4];
    data   <= (t_char == "#") ? hex_char(nibble) : t_char;
  end : _char

  //--------------------------------------
  // Step through the template, one character a take
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _walk
    if (srst_n == 1'b0) begin
      busy  <= 1'b0;
      fresh <= '0;
      i     <= '0;
      k     <= '0;
      low   <= 1'b0;
    end
    else begin
      fresh <= {fresh[0], 1'b1};  // one more clock since i stepped
      if (go && (busy == 1'b0)) begin
        busy  <= 1'b1;
        fresh <= '0;
        i     <= '0;
        k     <= '0;
        low   <= 1'b0;
      end
      else if (take) begin
        fresh <= '0;  // i steps: its character comes two clocks later
        if (t_char == "#") begin  // a digit went out
          low <= ~low;
          if (low && (k != K_W'(N_BYTES - 1))) begin
            k <= k + 1'b1;  // both halves out: the next byte (none after the last)
          end
        end
        if (i == I_W'(LEN - 1)) begin
          busy <= 1'b0;  // the last character went out
        end
        else begin
          i <= i + 1'b1;
        end
      end
    end
  end : _walk

endmodule : line_printer

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 10: SPI master
// -----------------------------------------------------------------------------
