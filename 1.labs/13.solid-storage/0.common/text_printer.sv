// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Prints bytes as text, in hex, to the UART transmitter (lab 7's
//   uart_tx). Lab 10's line_printer, for any template: both parts of lab
//   13 use it.
//
//   TEMPLATE holds all the lab's messages, one after the other. go prints
//   one of them: the characters first to last of TEMPLATE. Each '#' is a
//   hex digit: the first '#' of a pair the high half of byte k, the second
//   its low half, then k steps to the next byte; k starts at k_first.
//   Every other character goes out as it is.
//
//     TEMPLATE  "count ########\r\n" ...       got  00 00 00 2a ...
//                     |||||||| one byte a pair       k = 0  1  2  3
//
//   valid/take, as uart_tx wants it: the character waits at data while
//   valid is 1; take says it is gone, and i steps to the next one.
//
//   Two flops between i and data, so that each clock has little to do at
//   108 MHz:
//     clock 1  the template is a ROM: t_char = TEMPLATE[i], and the half
//              of byte k a '#' would show (nibble)
//     clock 2  data = t_char, or the hex digit of nibble
//   So after i steps, its character is ready two clocks later (fresh),
//   and valid waits for it.
//==========================================================================

module text_printer #(
    parameter int               LEN      = 16,  // characters in TEMPLATE
    parameter logic [8*LEN-1:0] TEMPLATE = '0,  // character 0 is the leftmost
    parameter int               N_BYTES  = 4    // bytes in got
) (
    input  logic                       clk,
    input  logic                       srst_n,

    input  logic                       go,       // one clock: print a message
    input  logic [    $clog2(LEN)-1:0] first,    // its first and last characters in TEMPLATE
    input  logic [    $clog2(LEN)-1:0] last,
    input  logic [$clog2(N_BYTES)-1:0] k_first,  // the byte its first '#' shows
    input  logic [      8*N_BYTES-1:0] got,      // the bytes, byte 0 on top; steady while busy
    output logic                       busy,     // 1: printing

    output logic                       valid,    // to uart_tx: a character waits at data
    output logic [7:0]                 data,
    input  logic                       take
);

  localparam int              I_W = $clog2(LEN);
  localparam int              K_W = $clog2(N_BYTES);

  // a hex digit in ASCII: a table of 16 characters, 0 to f
  localparam logic [8*16-1:0] HEX = "0123456789abcdef";

  logic [I_W-1:0] i;  // the template's character on its way
  logic [I_W-1:0] i_last;
  logic [K_W-1:0] k;  // the byte its next '#' shows
  logic           low;  // the next '#' is the low half of byte k
  logic [    1:0] fresh;  // clocks since i stepped, as a row of 1s: 11 is two
  logic [    7:0] t_char;  // the template's character i (clock 1)
  logic [    7:0] byte_k;  // byte k of got
  logic [    3:0] nibble;  // the half of byte k a '#' shows (clock 1)

  function automatic logic [7:0] hex_char(input logic [3:0] v);
    return HEX[8*(15-int'(v))+:8];
  endfunction

  assign byte_k = got[8*(N_BYTES-1-int'(k))+:8];
  assign valid  = busy & fresh[1];

  //--------------------------------------
  // Clock 1: the template and the byte. Clock 2: the character.
  // t_char has a reset: _walk decides by it (a '#' or not)
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _template
    if (srst_n == 1'b0) begin
      t_char <= '0;
    end
    else begin
      t_char <= TEMPLATE[8*(LEN-1-int'(i))+:8];
    end
  end : _template

  always_ff @(posedge clk) begin : _char
    nibble <= low ? byte_k[3:0] : byte_k[7:4];
    data   <= (t_char == "#") ? hex_char(nibble) : t_char;
  end : _char

  //--------------------------------------
  // Step through the message, one character a take
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _walk
    if (srst_n == 1'b0) begin
      busy   <= 1'b0;
      fresh  <= '0;
      i      <= '0;
      i_last <= '0;
      k      <= '0;
      low    <= 1'b0;
    end
    else begin
      fresh <= {fresh[0], 1'b1};  // one more clock since i stepped
      if (go && (busy == 1'b0)) begin
        busy   <= 1'b1;
        fresh  <= '0;
        i      <= first;
        i_last <= last;
        k      <= k_first;
        low    <= 1'b0;
      end
      else if (take) begin
        fresh <= '0;  // i steps: its character comes two clocks later
        if (t_char == "#") begin  // a digit went out
          low <= ~low;
          if (low && (k != K_W'(N_BYTES - 1))) begin
            k <= k + 1'b1;  // both halves out: the next byte (none after the last)
          end
        end
        if (i == i_last) begin
          busy <= 1'b0;  // the last character went out
        end
        else begin
          i <= i + 1'b1;
        end
      end
    end
  end : _walk

endmodule : text_printer

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 13: solid storage
// -----------------------------------------------------------------------------
