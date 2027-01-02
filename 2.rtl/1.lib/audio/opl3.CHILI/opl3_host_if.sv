// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 2: the YMF262's host bus, on the chip's own clock.
//   Derived from opl3_fpga's host_if.sv (Greg Taylor).
//
//   A register write takes two bus cycles, as on the real chip:
//     1. A0 = 0: din is the register's number; A1 picks the bank
//        In OPL2 mode (NEW = 0) bank 1 is bank 0, except for 105: the
//        real chip does so (ymfm's tests, DOSBox's DBOPL the same)
//     2. A0 = 1: din is the data. reg_wr.valid is high for one clock
//   The number stays: more data cycles write the same register again.
//
//   A read needs no strobe. dout shows the status at address 0, and ff
//   elsewhere: Doom's OPL3 check reads address 2 and wants ff.
//
//   Upstream crossed from the host's clock with a 64-word FIFO. Here the
//   host is on the chip's clock, so a write goes straight in.
//==========================================================================

module opl3_host_if
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
(
    input  logic               clk,      //i
    input  logic               srst_n,   //i
    input  logic               ce,       //i clock enable

    // the YMF262's bus
    input  logic               cs_n,     //i
    input  logic               wr_n,     //i
    input  host_addr_t         address,  //i A1, A0
    input  logic         [7:0] din,      //i
    output logic         [7:0] dout,     //o

    input  logic               newm,     //i 105 bit 0: OPL3 mode
    input  status_t            status,   //i from the timers
    output opl3_reg_wr_t       reg_wr    //o to the register file
);

  logic wr;  // a write cycle
  logic wr_q;  // the same, a clock ago
  logic wr_go;  // a cycle's first clock

  assign wr    = ~cs_n & ~wr_n;
  assign wr_go = wr & ~wr_q;

  // A1 reaches bank 1: in OPL3 mode, or for 105 itself
  logic bank1;

  assign bank1 = address.bank & (newm | (din == 8'h05));

  always_ff @(negedge srst_n or posedge clk) begin : _write
    if (srst_n == 1'b0) begin
      wr_q   <= 1'b0;
      reg_wr <= '0;
    end
    else if (ce == 1'b1) begin
      wr_q         <= wr;
      reg_wr.valid <= 1'b0;
      if (wr_go == 1'b1) begin
        if (address.is_data == 1'b0) begin  // 1. the number
          reg_wr.bank_num <= bank1;
          reg_wr.address  <= din;
        end
        else begin  // 2. the data
          reg_wr.data  <= din;
          reg_wr.valid <= 1'b1;
        end
      end
    end
  end : _write

  assign dout = (address == '0) ? status : 8'hff;

endmodule : opl3_host_if
