// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 4: the CPU's bus, on clk, to the sprites', on the pixel
//   clock: lab 21's bridge, with a 32-bit word, for the control registers.
//   One access at a time, a handshake with toggles:
//     clk      the request into flops, then req_t changes
//     clk_pix  two flops, an edge: the request into flops, the access; its
//              answer into a flop, then ack_t changes
//     clk      two flops, an edge: rdy
//   Only the two toggles are synchronized. The address and the data stand
//   still long before the other side looks at them.
//   A word address of the sprites (spr_pkg) is bits 17:2 of the CPU's.
//==========================================================================

module spr_bridge
  import soc_pkg::*;
  import spr_pkg::*;
(
    soc_if.SLV        bus,        //  the CPU, on clk

    input  logic      clk_pix,
    input  logic      rst_pix_n,
    output logic      req,        //o one clock: an access
    output logic      we,         //o
    output spr_addr_t addr,       //o
    output soc_data_t wdata,      //o
    input  soc_data_t rdata       //i the clock after req
);

  //--------------------------------------
  // clk
  //--------------------------------------
  logic            busy;
  logic            req_t;
  logic            ack_t;
  logic      [2:0] ack_s;
  logic            done;
  logic            we_c;  // the request, still while req_t crosses
  spr_addr_t       addr_c;
  soc_data_t       wdata_c;
  soc_data_t       answer;  // on clk_pix, still while ack_t crosses

  assign done = ack_s[2] ^ ack_s[1];

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _cpu
    if (bus.arst_n == 1'b0) begin
      busy     <= 1'b0;
      req_t    <= 1'b0;
      ack_s    <= '0;
      we_c     <= 1'b0;
      addr_c   <= '0;
      wdata_c  <= '0;
      bus.rdy  <= 1'b0;
      bus.rdat <= '0;
    end
    else begin
      ack_s   <= {ack_s[1:0], ack_t};
      bus.rdy <= done;
      if (done == 1'b1) begin
        busy     <= 1'b0;
        bus.rdat <= answer;
      end
      else if ((bus.vld == 1'b1) && (busy == 1'b0) && (bus.rdy == 1'b0)) begin
        busy    <= 1'b1;
        we_c    <= (bus.we != '0);
        addr_c  <= bus.addr[SPR_AW+1:2];
        wdata_c <= bus.wdat;
        req_t   <= ~req_t;
      end
    end
  end : _cpu

  //--------------------------------------
  // clk_pix
  //--------------------------------------
  logic [2:0] req_s;
  logic       req_q;  // the clock after req: rdata

  logic       go;

  assign go = req_s[2] ^ req_s[1];

  always_ff @(negedge rst_pix_n or posedge clk_pix) begin : _pix
    if (rst_pix_n == 1'b0) begin
      req_s  <= '0;
      req    <= 1'b0;
      we     <= 1'b0;
      addr   <= '0;
      wdata  <= '0;
      req_q  <= 1'b0;
      ack_t  <= 1'b0;
      answer <= '0;
    end
    else begin
      req_s <= {req_s[1:0], req_t};
      req   <= go;
      req_q <= req;
      if (go == 1'b1) begin
        we    <= we_c;
        addr  <= addr_c;
        wdata <= wdata_c;
      end
      if (req_q == 1'b1) begin
        answer <= rdata;
        ack_t  <= ~ack_t;
      end
    end
  end : _pix

endmodule : spr_bridge

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
