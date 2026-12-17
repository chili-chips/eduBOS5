// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19: a stand-in for the afifo of opl3_fpga's host_if.
//
//   Upstream's afifo.v is Dan Gisselquist's asynchronous FIFO, under the
//   GPL-3.0. It crosses from the host's clock to the chip's. Here the host
//   runs on the chip's clock, so one clock does. This FIFO has the same
//   name, parameters and ports; it is ours (BSD-3-Clause), so no GPL code
//   comes into the lab.
//
//   - first word falls through: o_rd_data is the oldest entry while
//     o_rd_empty is 0; i_rd takes it
//   - i_wclk and i_rclk must be the same clock; i_rclk is not used
//   - either reset empties it
//==========================================================================

module afifo #(
    parameter int LGFIFO = 3,   // 2**LGFIFO entries
    parameter int WIDTH  = 16
) (
    input  logic             i_wclk,
    input  logic             i_wr_reset_n,
    input  logic             i_wr,
    input  logic [WIDTH-1:0] i_wr_data,
    output logic             o_wr_full,
    input  logic             i_rclk,        // = i_wclk
    input  logic             i_rd_reset_n,
    input  logic             i_rd,
    output logic [WIDTH-1:0] o_rd_data,
    output logic             o_rd_empty
);

  logic [ WIDTH-1:0] mem    [2**LGFIFO];
  logic [LGFIFO-1:0] wr_ptr;
  logic [LGFIFO-1:0] rd_ptr;
  logic [  LGFIFO:0] level;
  logic              put;
  logic              take;

  assign o_wr_full  = level[LGFIFO];
  assign o_rd_empty = (level == '0);
  assign o_rd_data  = mem[rd_ptr];
  assign put        = i_wr & ~o_wr_full;
  assign take       = i_rd & ~o_rd_empty;

  always_ff @(posedge i_wclk) begin : _ram
    if (put == 1'b1) begin
      mem[wr_ptr] <= i_wr_data;
    end
  end : _ram

  always_ff @(negedge i_wr_reset_n or posedge i_wclk) begin : _ptr
    if (i_wr_reset_n == 1'b0) begin
      wr_ptr <= '0;
      rd_ptr <= '0;
      level  <= '0;
    end
    else if (i_rd_reset_n == 1'b0) begin
      wr_ptr <= '0;
      rd_ptr <= '0;
      level  <= '0;
    end
    else begin
      if (put == 1'b1) begin
        wr_ptr <= wr_ptr + 1'b1;
      end
      if (take == 1'b1) begin
        rd_ptr <= rd_ptr + 1'b1;
      end
      level <= level + (LGFIFO + 1)'(put) - (LGFIFO + 1)'(take);
    end
  end : _ptr

endmodule : afifo

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
