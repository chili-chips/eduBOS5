// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Prints the test's result, one line, to the UART transmitter:
//
//     SDRAM: 8 MB, pattern 1: written, read back, 0 errors, 351 ms
//
//   One template; in it, '@' is the pattern's number, '#' and '&' the
//   digits of the two counts (8 each, the highest first). A '#' that is a
//   leading 0 is skipped; '&' is a count's last digit, always printed. A
//   0 byte is skipped too: the size's padding. Every other character goes
//   out as it is.
//
//   valid/take, as lab 7's uart_tx wants it; two flops between i and
//   data, as in labs 10 and 11:
//     clock 1  t_char = TEXT[i]; the count's digit j
//     clock 2  data = t_char, or what it stands for
//==========================================================================

module sdram_printer
  import lab_12_pkg::*;
#(
    parameter int N_WORDS = 2 ** 21  // the words tested: the size in the line
) (
    input  logic           clk,
    input  logic           srst_n,

    input  logic           go,       // one clock: print the result
    input  logic     [1:0] pattern,  // the result: it must not change while busy
    input  decimal_t       errors,
    input  decimal_t       ms,
    output logic           busy,     // 1: printing

    output logic           valid,    // to uart_tx: a character waits at data
    output logic     [7:0] data,
    input  logic           take
);

  localparam logic [15:0] CRLF = 16'h0d0a;  // a terminal wants both: back, and down
  localparam logic [8*77-1:0] TEXT = {
    "SDRAM: ",
    size_text(N_WORDS),
    ", pattern @: written, read back, #######& errors, #######& ms",
    CRLF
  };
  localparam int LEN = $bits(TEXT) / 8;
  localparam int I_W = $clog2(LEN);

  logic [I_W-1:0]      i;  // the character on its way
  logic [    3:0]      j;  // the next digit, of {errors, ms}: 0 is the errors' highest
  logic                lead;  // the digits so far in this count are all 0
  logic [    1:0]      fresh;  // clocks since i stepped, as a row of 1s: 11 is two
  logic                ready;  // t_char and digit belong to i
  logic [    7:0]      t_char;  // the template's character i (clock 1)
  logic [    3:0]      digit;  // digit j (clock 1)
  logic                skip;  // a padding byte or a leading 0: step over it
  logic                step;
  logic [   15:0][3:0] digits;  // the two counts, digits[15] the errors' highest

  assign digits = {errors, ms};
  assign ready  = fresh[1];
  assign skip   = busy & ready & ((t_char == 8'h00) | ((t_char == "#") & lead & (digit == 4'd0)));
  assign valid  = busy & ready & ~skip;
  assign step   = take | skip;

  //--------------------------------------
  // Clock 1: the template and the digit. Clock 2: the character.
  // t_char and digit have a reset: _walk decides by them (skip)
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _template
    if (srst_n == 1'b0) begin
      t_char <= '0;
      digit  <= '0;
    end
    else begin
      t_char <= TEXT[8*(LEN-1-int'(i))+:8];  // character 0 is the leftmost
      digit  <= digits[15-j];
    end
  end : _template

  always_ff @(posedge clk) begin : _char
    unique case (t_char)
      "#", "&": data <= 8'h30 + {4'h0, digit};  // '0' + the digit
      "@":      data <= 8'h31 + {6'h00, pattern};  // patterns 1 to 4
      default:  data <= t_char;
    endcase
  end : _char

  //--------------------------------------
  // Step through the template, one character a take (or a skip)
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _walk
    if (srst_n == 1'b0) begin
      busy  <= 1'b0;
      fresh <= '0;
      i     <= '0;
      j     <= '0;
      lead  <= 1'b1;
    end
    else begin
      fresh <= {fresh[0], 1'b1};  // one more clock since i stepped
      if (go && (busy == 1'b0)) begin
        busy  <= 1'b1;
        fresh <= '0;
        i     <= '0;
        j     <= '0;
        lead  <= 1'b1;
      end
      else if (step) begin
        fresh <= '0;  // i steps: its character comes two clocks later
        if (t_char == "#") begin
          j <= j + 1'b1;
          if (digit != 4'd0) begin
            lead <= 1'b0;
          end
        end
        if (t_char == "&") begin
          j    <= j + 1'b1;
          lead <= 1'b1;  // the next count starts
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

endmodule : sdram_printer

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 12: SDRAM
// -----------------------------------------------------------------------------
