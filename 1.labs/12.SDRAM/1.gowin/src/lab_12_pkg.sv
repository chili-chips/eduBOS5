// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 12, SDRAM: the numbers of the lab in one place.
//
//   The test writes a word to every address, then reads them all back. The
//   word is the address itself, so a word that lands at the wrong address
//   shows up; and a seed flips its bits, another seed in each run (S1), so
//   every bit of every word holds a 0 in one run and a 1 in another:
//
//     word = {~a[10:0], a[20:0]} ^ SEED[pattern]
//
//   Counts the line prints are kept in decimal digits (BCD): no division
//   needed to print them.
//==========================================================================

package lab_12_pkg;

  localparam int CLK_HZ = 108_000_000;  // the system clock, fpga_pll's
  localparam int CLK_MHZ = CLK_HZ / 1_000_000;
  localparam int MS_CLKS = CLK_HZ / 1000;  // clocks in a millisecond
  localparam int BAUD = 115_200;  // the PC's terminal setting, as in lab 7

  // the 4 seeds, one per run, then again
  localparam logic [3:0][31:0] SEED = {
    32'h5555_5555,  // [3]
    32'haaaa_aaaa,  // [2]
    32'hffff_ffff,  // [1]
    32'h0000_0000  // [0]
  };

  // the word that address a holds in pattern p
  function automatic logic [31:0] pattern_word(input logic [1:0] p, input logic [20:0] a);
    return {~a[10:0], a} ^ SEED[p];
  endfunction

  // a number in 8 decimal digits, digit 0 the lowest
  typedef logic [7:0][3:0] decimal_t;

  // one more: the lowest digit goes up; a 9 becomes 0 and carries
  function automatic decimal_t decimal_inc(input decimal_t d);
    decimal_t r;
    logic     carry;
    r     = d;
    carry = 1'b1;
    for (int i = 0; i < 8; i++) begin
      if (carry) begin
        if (d[i] == 4'd9) begin
          r[i] = 4'd0;
        end
        else begin
          r[i]  = d[i] + 4'd1;
          carry = 1'b0;
        end
      end
    end
    return r;
  endfunction

  // the memory's size as text, 7 characters, the number padded with 0
  // bytes in front (the printer skips them): "   8 MB" for 8 MB,
  // "  32 KB" for a bench's 32 KB
  function automatic logic [8*7-1:0] size_text(input int n_words);
    int             bytes;
    int             n;
    logic [8*7-1:0] t;
    logic [   15:0] unit;
    bytes = 4 * n_words;
    if (bytes >= (1 << 20)) begin
      n    = bytes >> 20;
      unit = "MB";
    end
    else begin
      n    = bytes >> 10;
      unit = "KB";
    end
    t = {8'h00, 8'h00, 8'h00, 8'h00, " ", unit};
    for (int i = 0; i < 4; i++) begin  // the digits, lowest first, from byte 3 up
      if ((i == 0) || (n > 0)) begin
        t[8*(3+i)+:8] = 8'h30 + 8'(n % 10);
      end
      n = n / 10;
    end
    return t;
  endfunction

  // clocks per UART bit, rounded to the nearest whole clock (lab 7: 938)
  function automatic int bit_clks(int clk_hz, int baud);
    return (clk_hz + baud / 2) / baud;
  endfunction

endpackage : lab_12_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 12: SDRAM
// -----------------------------------------------------------------------------
