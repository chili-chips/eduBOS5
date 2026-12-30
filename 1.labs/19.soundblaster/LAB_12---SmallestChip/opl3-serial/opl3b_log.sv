// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 12: the write log. The sweep takes the whole sample, so
//   a host write can't go into the registers when it comes: half the
//   operators would hear it, half not. It waits here, and goes in at the
//   next frame's start, in order, a write a clock.
//
//     host bus -> the log's tail       (any time)
//     frame: the tail is marked; the head -> registers, up to the mark
//
//   A FIFO of LOG_N (64) writes in LUT RAM: 17 bits a write. The VGM
//   player sends 32 a sample at most; a 65th waiting is lost.
//==========================================================================

module opl3b_log
  import opl3_pkg::*;
  import opl3b_pkg::*;
(
    input  logic         clk,     //i
    input  logic         srst_n,  //i
    input  opl3_reg_wr_t wr_in,   //i from the host bus
    input  logic         frame,   //i one clock: a new frame starts
    output opl3_reg_wr_t wr_out   //o the replay, a write a clock
);

  localparam int IW = $clog2(LOG_N);

  typedef struct packed {
    logic       bank;     // [16]
    logic [7:0] address;  // [15:8]
    logic [7:0] data;     // [7:0]
  } entry_t;

  typedef logic [IW:0] ptr_t;  // an index, and a lap bit: full or empty

  ptr_t   wp;  // the tail: the next write goes here
  ptr_t   rp;  // the head: the next to replay
  ptr_t   mark;  // the tail at the frame's start: replay up to here
  ptr_t   used;
  logic   we;
  logic   re;
  entry_t wdata;
  entry_t rdata;
  entry_t rdata_q;
  logic   rd_v;  // a write's word is in rdata_q

  // A write in the frame's first clock is the new frame's: the mark is
  // the tail before it
  assign used  = wp - rp;
  assign we    = wr_in.valid & ~used[IW];  // full: LOG_N waiting
  assign re    = (rp != mark);
  assign wdata = '{bank: wr_in.bank_num, address: wr_in.address, data: wr_in.data};

  always_ff @(negedge srst_n or posedge clk) begin : _ptrs
    if (srst_n == 1'b0) begin
      wp   <= '0;
      rp   <= '0;
      mark <= '0;
      rd_v <= 1'b0;
    end
    else begin
      rd_v <= re;
      wp   <= wp + ptr_t'(we);
      rp   <= rp + ptr_t'(re);
      if (frame == 1'b1) begin
        mark <= wp;
      end
    end
  end : _ptrs

  opl3b_lutram #(
      .AW (IW),
      .DW ($bits(entry_t))
  ) u_ram (
      .clk   (clk),
      .we    (we),
      .waddr (wp[IW-1:0]),
      .wdata (wdata),
      .raddr (rp[IW-1:0]),
      .rdata (rdata)
  );

  // the LUT RAM's read has no clock: a flop, as a block RAM's
  always_ff @(posedge clk) begin : _rd
    rdata_q <= rdata;
  end : _rd

  always_ff @(negedge srst_n or posedge clk) begin : _out
    if (srst_n == 1'b0) begin
      wr_out <= '0;
    end
    else if (rd_v == 1'b1) begin
      wr_out <= '{
          valid: 1'b1,
          bank_num: rdata_q.bank,
          address: rdata_q.address,
          data: rdata_q.data
      };
    end
    else begin
      wr_out <= '0;
    end
  end : _out

endmodule : opl3b_log
