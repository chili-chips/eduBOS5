// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 8: the PC's DMA controller, channel 1 of an Intel 8237,
//   the one a Sound Blaster Pro uses (DMA 1). The 8237 is the PC's, not the
//   card's: here it is eduSOC's, a bus master that reads the SDRAM.
//
//     the DSP: drq --> read a byte at page:address --> dack, the byte
//                       address +- 1, count - 1; at 0 - 1: TC
//
//   Its ports, as on the PC (8237 channel 1 and the page register):
//     02  address, low byte then high (the flip-flop)   read: the current
//     03  count, less 1, the same                       read: the current
//     08  read: the status, bit 1 TC (cleared by the read), bit 5 the
//         request
//     0A  the single mask: bits 1:0 the channel, bit 2 masked
//     0B  the mode: bits 1:0 the channel, 3:2 the transfer (10: memory to
//         the card, the only one done here), 4 auto-init, 5 down
//     0C  clear the flip-flop
//     0D  master clear: masked, the flip-flop clear
//     0F  all the masks: bit 1 channel 1
//     83  the page: the address's bits 23:16
//   - The address: page:address, 24 bits, a byte of the SDRAM (8 MB: bit
//     23 does not count). The address wraps in its 64 KB page, as on the PC
//   - TC: after the byte the count goes from 0 to ffff. Auto-init then
//     loads the base address and count again; otherwise channel 1 masks
//     itself
//   - One byte a request: the 8237's single mode, as the DSP asks
//==========================================================================

module isa_dma
  import soc_pkg::*;
(
    input  logic        arst_n,   //i
    input  logic        clk,      //i
    // the PC's ports
    input  logic [15:0] port,     //i the I/O port
    input  logic        wr,       //i one clock: a write of port
    input  logic        rd,       //i one clock: a read of port
    input  logic [ 7:0] wr_data,  //i
    output logic        hit,      //o port is one of these
    output logic [ 7:0] rd_data,  //o
    // the card
    input  logic        drq,      //i a byte wanted
    output logic        dack,     //o one clock: data is it
    output logic [ 7:0] data,     //o
    // the memory
    soc_if.MST          mem       //  reads of the SDRAM
);

  //--------------------------------------
  // Channel 1's registers
  //--------------------------------------
  typedef struct packed {
    logic [15:0] base_addr;   // [78:63]
    logic [15:0] base_count;  // [62:47]
    logic [15:0] addr;        // [46:31]
    logic [15:0] count;       // [30:15]
    logic [7:0]  page;        // [14:7]
    logic        auto_i;      // [6]    auto-init
    logic        down;        // [5]    the address counts down
    logic [1:0]  xfer;        // [4:3]  10: memory to the card
    logic        mask;        // [2]
    logic        tc;          // [1]    status bit 1
    logic        ff;          // [0]    the flip-flop: the high byte next
  } ch_t;

  ch_t ch;

  logic sel_addr, sel_count, sel_status, sel_mask, sel_mode, sel_ff, sel_clear, sel_masks;
  logic sel_page;

  assign sel_addr   = (port == 16'h0002);
  assign sel_count  = (port == 16'h0003);
  assign sel_status = (port == 16'h0008);
  assign sel_mask   = (port == 16'h000A);
  assign sel_mode   = (port == 16'h000B);
  assign sel_ff     = (port == 16'h000C);
  assign sel_clear  = (port == 16'h000D);
  assign sel_masks  = (port == 16'h000F);
  assign sel_page   = (port == 16'h0083);

  // the other ports of the 8237 and of the page registers (80 is the POST
  // code's): here, but empty
  assign hit        = (port[15:4] == 12'h000) | ((port[15:4] == 12'h008) & (port[3:0] != 4'h0));

  always_comb begin : _read
    rd_data = 8'hFF;
    if (sel_addr == 1'b1) begin
      rd_data = ch.ff ? ch.addr[15:8] : ch.addr[7:0];
    end
    else if (sel_count == 1'b1) begin
      rd_data = ch.ff ? ch.count[15:8] : ch.count[7:0];
    end
    else if (sel_status == 1'b1) begin
      rd_data = {2'b00, drq, 3'b000, ch.tc, 1'b0};
    end
    else if (sel_page == 1'b1) begin
      rd_data = ch.page;
    end
  end : _read

  //--------------------------------------
  // The transfer: read the byte, then dack
  //--------------------------------------
  typedef enum logic [1:0] {
    IDLE = 2'd0,  // waits for drq
    READ = 2'd1,  // the read is on the bus, until rdy
    ACK  = 2'd2,  // dack
    GAP  = 2'd3   // a clock for the DSP's drq to follow
  } dma_state_t;

  dma_state_t        state;
  logic       [22:0] where;  // the byte read: page:address, in 8 MB

  assign where = {ch.page[6:0], ch.addr};

  logic go;

  assign go = (state == IDLE) & drq & ~ch.mask & (ch.xfer == 2'b10);

  always_ff @(negedge arst_n or posedge clk) begin : _dma
    if (arst_n == 1'b0) begin
      ch      <= '0;
      ch.mask <= 1'b1;
      state   <= IDLE;
      data    <= '0;
      dack    <= 1'b0;
    end
    else begin
      dack <= 1'b0;
      // the status read clears TC; a TC in the same clock stays set
      if ((rd == 1'b1) && (sel_status == 1'b1)) begin
        ch.tc <= 1'b0;
      end

      //--- the transfer
      unique case (state)
        IDLE: begin
          if (go == 1'b1) begin
            state <= READ;
          end
        end
        READ: begin
          if (mem.rdy == 1'b1) begin
            data     <= mem.rdat[8*where[1:0]+:8];
            dack     <= 1'b1;
            state    <= ACK;
            // the next byte; TC when the count passes 0
            ch.addr  <= ch.down ? ch.addr - 16'd1 : ch.addr + 16'd1;
            ch.count <= ch.count - 16'd1;
            if (ch.count == '0) begin
              ch.tc <= 1'b1;
              if (ch.auto_i == 1'b1) begin
                ch.addr  <= ch.base_addr;
                ch.count <= ch.base_count;
              end
              else begin
                ch.mask <= 1'b1;
              end
            end
          end
        end
        ACK: begin
          state <= GAP;
        end
        default: begin
          state <= IDLE;
        end
      endcase

      //--- the CPU's writes and reads: after the transfer, so they win over
      // it. A byte and a write in the same clock: the byte, then the write
      if ((wr == 1'b1) && (sel_addr == 1'b1)) begin
        if (ch.ff == 1'b0) begin
          ch.addr[7:0]      <= wr_data;
          ch.base_addr[7:0] <= wr_data;
        end
        else begin
          ch.addr[15:8]      <= wr_data;
          ch.base_addr[15:8] <= wr_data;
        end
        ch.ff <= ~ch.ff;
      end
      if ((wr == 1'b1) && (sel_count == 1'b1)) begin
        if (ch.ff == 1'b0) begin
          ch.count[7:0]      <= wr_data;
          ch.base_count[7:0] <= wr_data;
        end
        else begin
          ch.count[15:8]      <= wr_data;
          ch.base_count[15:8] <= wr_data;
        end
        ch.ff <= ~ch.ff;
      end
      if ((rd == 1'b1) && ((sel_addr == 1'b1) || (sel_count == 1'b1))) begin
        ch.ff <= ~ch.ff;
      end
      if ((wr == 1'b1) && (sel_mask == 1'b1) && (wr_data[1:0] == 2'd1)) begin
        ch.mask <= wr_data[2];
      end
      if ((wr == 1'b1) && (sel_masks == 1'b1)) begin
        ch.mask <= wr_data[1];
      end
      if ((wr == 1'b1) && (sel_mode == 1'b1) && (wr_data[1:0] == 2'd1)) begin
        ch.xfer   <= wr_data[3:2];
        ch.auto_i <= wr_data[4];
        ch.down   <= wr_data[5];
      end
      if ((wr == 1'b1) && (sel_ff == 1'b1)) begin
        ch.ff <= 1'b0;
      end
      if ((wr == 1'b1) && (sel_clear == 1'b1)) begin
        ch.ff   <= 1'b0;
        ch.tc   <= 1'b0;
        ch.mask <= 1'b1;
      end
      if ((wr == 1'b1) && (sel_page == 1'b1)) begin
        ch.page <= wr_data;
      end
    end
  end : _dma

  // the read: the word that holds the byte, in the SDRAM's page
  assign mem.vld  = (state == READ);
  assign mem.addr = {SDRAM_PAGE, 5'd0, where[22:2]};
  assign mem.we   = '0;
  assign mem.wdat = '0;

endmodule : isa_dma

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
