// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Prints what edid_reader found, one line, to the UART transmitter:
//
//     EDID: maker EDU, name eduSOC-MON, checksum OK
//     EDID: maker EDU, name eduSOC-MON, checksum BAD
//     EDID: no ACK at 0x50, no monitor?
//
//   Three messages in one ROM; the result picks one. In a message, '@' is
//   the next letter of the maker, '#' the next character of the name.
//   The name ends at its first 0a: the '#'s after it are skipped. Every
//   other character goes out as it is.
//
//   valid/take, as lab 7's uart_tx wants it; two flops between i and data,
//   as in lab 10's line_printer:
//     clock 1  t_char = TEXT[i]; the name's character j; the maker's
//              letter k
//     clock 2  data = t_char, or the one a '#' or '@' stands for
//==========================================================================

module edid_printer
  import lab_11_pkg::*;
(
    input  logic        clk,
    input  logic        srst_n,

    input  logic        go,      // one clock: print edid
    input  edid_t       edid,    // it must not change while busy
    output logic        busy,    // 1: printing

    output logic        valid,   // to uart_tx: a character waits at data
    output logic  [7:0] data,
    input  logic        take
);

  localparam logic [15:0] CRLF = 16'h0d0a;  // a terminal wants both: back, and down

  // the three messages, one after the other; LEN_*: their characters
  localparam int LEN_NONE = 35;
  localparam int LEN_OK = 50;
  localparam int LEN_BAD = 51;
  localparam int LEN = LEN_NONE + LEN_OK + LEN_BAD;
  localparam logic [8*LEN-1:0] TEXT = {
    "EDID: no ACK at 0x50, no monitor?",
    CRLF,
    "EDID: maker @@@, name #############, checksum OK",
    CRLF,
    "EDID: maker @@@, name #############, checksum BAD",
    CRLF
  };

  localparam int I_W = $clog2(LEN);
  localparam int J_W = $clog2(NAME_LEN);

  logic [I_W-1:0] i;  // the character on its way
  logic [I_W-1:0] i_last;  // the message's last character
  logic [J_W-1:0] j;  // the name's next character
  logic [    1:0] k;  // the maker's next letter
  logic           ended;  // the name has ended: skip its '#'s
  logic [    1:0] fresh;  // clocks since i stepped, as a row of 1s: 11 is two
  logic           ready;  // t_char, n_char, letter belong to i
  logic [    7:0] t_char;  // the message's character i (clock 1)
  logic [    7:0] n_char;  // the name's character j (clock 1)
  logic [    7:0] letter;  // the maker's letter k (clock 1)
  logic           skip;  // a '#' after the name's end: step over it
  logic           step;

  // the maker: 3 letters of 5 bits each, from bit 14 down; 1 is 'A'
  // (8'h41), so a letter is 8'h40 + its 5 bits
  function automatic logic [7:0] maker_letter(input logic [15:0] m, input logic [1:0] n);
    logic [4:0] c;
    c = m[5*(2-int'(n))+:5];
    return 8'h40 + {3'b000, c};
  endfunction

  assign ready = fresh[1];
  assign skip  = busy & ready & (t_char == "#") & (ended | (n_char == 8'h0a));
  assign valid = busy & ready & ~skip;
  assign step  = take | skip;

  //--------------------------------------
  // Clock 1: the message, the name, the maker. Clock 2: the character.
  // t_char and n_char have a reset: _walk decides by them (skip)
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _template
    if (srst_n == 1'b0) begin
      t_char <= '0;
      n_char <= '0;
    end
    else begin
      t_char <= TEXT[8*(LEN-1-int'(i))+:8];  // character 0 is the leftmost
      n_char <= edid.name[j];
    end
  end : _template

  always_ff @(posedge clk) begin : _char
    letter <= maker_letter(edid.maker, k);
    data   <= (t_char == "#") ? n_char : (t_char == "@") ? letter : t_char;
  end : _char

  //--------------------------------------
  // Step through the message, one character a take (or a skip)
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _walk
    if (srst_n == 1'b0) begin
      busy   <= 1'b0;
      fresh  <= '0;
      i      <= '0;
      i_last <= '0;
      j      <= '0;
      k      <= '0;
      ended  <= 1'b0;
    end
    else begin
      fresh <= {fresh[0], 1'b1};  // one more clock since i stepped
      if (go && (busy == 1'b0)) begin
        busy  <= 1'b1;
        fresh <= '0;
        j     <= '0;
        k     <= '0;
        ended <= 1'b0;
        if (edid.acked == 1'b0) begin
          i      <= '0;
          i_last <= I_W'(LEN_NONE - 1);
        end
        else if (edid.sum_ok == 1'b1) begin
          i      <= I_W'(LEN_NONE);
          i_last <= I_W'(LEN_NONE + LEN_OK - 1);
        end
        else begin
          i      <= I_W'(LEN_NONE + LEN_OK);
          i_last <= I_W'(LEN - 1);
        end
      end
      else if (step) begin
        fresh <= '0;  // i steps: its character comes two clocks later
        if (t_char == "#") begin
          if (n_char == 8'h0a) begin
            ended <= 1'b1;
          end
          if (j != J_W'(NAME_LEN - 1)) begin
            j <= j + 1'b1;
          end
        end
        if (t_char == "@") begin
          k <= k + 1'b1;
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

endmodule : edid_printer

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 11: I2C master
// -----------------------------------------------------------------------------
