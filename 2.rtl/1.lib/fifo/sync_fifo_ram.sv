// SPDX-FileCopyrightText: 2023 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Synchronous FIFO on a RAM with an asynchronous read (LUT RAM; on Gowin,
//   shadow SRAM), 2**AWIDTH entries, all of them used. dout_comb shows the
//   oldest entry without a read (fall-through). A write to a full FIFO and
//   a read of an empty one are dropped.
//
//   The RAM is inferred from the RTL, with no attribute: a write port and an
//   asynchronous read port, which never meet on one word (below).
//==========================================================================

module sync_fifo_ram #(
    parameter int DWIDTH = 16,
    parameter int AWIDTH = 4
) (
    input  logic              arst_n,
    input  logic              clk,

    //-------------------------------------------------
    input  logic [DWIDTH-1:0] din,       // input data into FIFO
    input  logic              we,        // FIFO write enable
    input  logic              re,        // FIFO read enable

    //----------------------------------------------
    output logic              empty,     // 1 when FIFO is empty
    output logic              full,      // 1 when FIFO is full
                                         //
    output logic [DWIDTH-1:0] dout_comb  // "look-ahead" output data from FIFO
);

  logic we_protected, re_protected;

  typedef logic [AWIDTH-1:0] addr_t;

  typedef logic [AWIDTH : 0] dcount_t;

  addr_t wr_addr, rd_addr;
  dcount_t dcount;  // fullness (occupancy) of FIFO in DWIDTH words

  assign full         = dcount[AWIDTH];

  // this is a bit more gate-efficient, but results in combo 'empty' output
  // assign {empty, dcount_dec} = dcount - dcount_t'(1);

  assign we_protected = we & ~full;  //-\ logic for prevention of overflow
  assign re_protected = re & ~empty;  //-/  and underflow


  always_ff @(negedge arst_n or posedge clk) begin : _fifo_ctrl

    if (arst_n == 1'b0) begin
      dcount  <= '0;
      wr_addr <= '0;
      rd_addr <= '0;

      empty   <= 1'b1;
    end
    else begin

      if (we_protected == 1'b1) begin
        wr_addr <= wr_addr + addr_t'(1);
      end
      if (re_protected == 1'b1) begin
        rd_addr <= rd_addr + addr_t'(1);
      end

      unique case ({
        we_protected, re_protected
      })

        // reading without writing: Decrement data occupancy count
        //  (*) we can to this only when 'empty=0'
        2'b01: begin
          dcount <= dcount - dcount_t'(1);
          //dcount <= dcount_dec;
          empty  <= ~|dcount[AWIDTH:1];  // dcount less than of equal 1
        end

        // writing without reading: Increment data occupancy count
        //  (*) we can to this only when 'full=0'
        2'b10: begin
          dcount <= dcount + dcount_t'(1);
          empty  <= 1'b0;
        end

        // leave alone if (neither reading nor writing)
        //  or (simultaneously reading and writing)
        default: begin
        end
      endcase

    end
  end : _fifo_ctrl


  //------------------------------------------------------------
  // storage element
  //------------------------------------------------------------
  // asynchronous read: LUT RAM (Gowin shadow SRAM)
  logic [DWIDTH-1:0] mem[2**AWIDTH];

  always_comb begin
    dout_comb = mem[rd_addr];
  end

  always_ff @(posedge clk) begin
    if (we_protected == 1'b1) begin
      mem[wr_addr] <= din;
    end
  end

  // A write and a read of one word never meet: the addresses are equal only
  // when the FIFO is empty (no read) or full (no write). So the LUT RAM needs
  // no write-first or bypass logic, and Gowin no -rw_check_on_ram.

endmodule : sync_fifo_ram

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
