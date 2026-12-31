// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A FIFO between two clocks, 2**AW entries. The two clocks need no
//   relation: neither rate nor phase.
//
//     wr, din --> LUT RAM, written on wr_clk --> dout, empty; rd
//     wr_gray ------------ 2 flops on rd_clk --> empty
//     full, drained <-- 2 flops on wr_clk ------ rd_gray
//
//   - Only the pointers cross, in gray code: one bit changes a step. A
//     flop that samples a moving pointer gets the old value or the new
//     one, never a third
//   - The data do not cross through flops. A word is written before its
//     pointer moves, and stays until the reader's pointer has passed it
//   - The other side's pointer arrives 2 clocks late. So full and empty
//     may stay on a little too long, never go off too soon
//   - dout shows the oldest entry while empty is 0; rd takes it
//   - A write to a full FIFO and a read of an empty one are dropped
//   - drained: the reader took everything, as the writer sees it
//   - Reset both sides together: a pointer alone at 0 is a wrong pointer
//==========================================================================

module async_fifo #(
    parameter int DW = 16,
    parameter int AW = 3    // 2 or more
) (
    // the write side
    input  logic          wr_arst_n,  //i
    input  logic          wr_clk,     //i
    input  logic          wr,         //i
    input  logic [DW-1:0] din,        //i
    output logic          full,       //o
    output logic          drained,    //o

    // the read side
    input  logic          rd_arst_n,  //i
    input  logic          rd_clk,     //i
    input  logic          rd,         //i
    output logic [DW-1:0] dout,       //o
    output logic          empty       //o
);

  typedef logic [AW:0] ptr_t;  // an address, and one more bit: the lap

  function automatic ptr_t gray(input ptr_t b);
    return b ^ (b >> 1);
  endfunction

  logic [DW-1:0] mem[2**AW];

  //--------------------------------------
  // The write side
  //--------------------------------------
  ptr_t wr_bin, wr_bin_next, wr_gray;  // the write pointer
  ptr_t rd_bin, rd_bin_next, rd_gray;  // the read pointer
  ptr_t rd_gray_w1, rd_gray_w2;  // rd_gray, synchronized to wr_clk
  logic put;

  assign put         = wr & ~full;
  assign wr_bin_next = wr_bin + ptr_t'(put);

  // full: the same address, a lap ahead. In gray code: the top two bits differ
  assign full        = (wr_gray == {~rd_gray_w2[AW-:2], rd_gray_w2[AW-2:0]});
  assign drained     = (wr_gray == rd_gray_w2);

  always_ff @(posedge wr_clk) begin : _ram
    if (put == 1'b1) begin
      mem[wr_bin[AW-1:0]] <= din;
    end
  end : _ram

  always_ff @(negedge wr_arst_n or posedge wr_clk) begin : _wr
    if (wr_arst_n == 1'b0) begin
      wr_bin     <= '0;
      wr_gray    <= '0;
      rd_gray_w1 <= '0;
      rd_gray_w2 <= '0;
    end
    else begin
      wr_bin     <= wr_bin_next;
      wr_gray    <= gray(wr_bin_next);
      rd_gray_w1 <= rd_gray;
      rd_gray_w2 <= rd_gray_w1;
    end
  end : _wr

  //--------------------------------------
  // The read side
  //--------------------------------------
  ptr_t wr_gray_r1, wr_gray_r2;  // wr_gray, synchronized to rd_clk

  assign rd_bin_next = rd_bin + ptr_t'(rd & ~empty);
  assign empty       = (rd_gray == wr_gray_r2);
  assign dout        = mem[rd_bin[AW-1:0]];

  always_ff @(negedge rd_arst_n or posedge rd_clk) begin : _rd
    if (rd_arst_n == 1'b0) begin
      rd_bin     <= '0;
      rd_gray    <= '0;
      wr_gray_r1 <= '0;
      wr_gray_r2 <= '0;
    end
    else begin
      rd_bin     <= rd_bin_next;
      rd_gray    <= gray(rd_bin_next);
      wr_gray_r1 <= wr_gray;
      wr_gray_r2 <= wr_gray_r1;
    end
  end : _rd

endmodule : async_fifo

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: a FIFO between two clocks (lab 19, part 10)
// -----------------------------------------------------------------------------
