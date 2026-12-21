// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 21: two writers on one OPL3, the CPU and the song sequencer.
//
//   An OPL3 write is two: the register's number to port 220 (222: bank 1),
//   then the data to the port after it. The chip keeps one number. So when
//   the sequencer writes between the CPU's two halves, the CPU's data lands
//   in the sequencer's register.
//
//   Here the sequencer's write takes three: its number, its data, then the
//   CPU's number again. The CPU never notices.
//
//   The CPU's other accesses pass as they are. A transfer that has started
//   ends before the other side gets the card.
//==========================================================================

module opl_share
  import soc_pkg::*;
(
    soc_if.SLV         cpu,      //  page 5, from the CPU
    soc_if.MST         card,     //  to the card
    input  logic       seq_vld,  //i the sequencer's write
    output logic       seq_rdy,  //o ... done
    input  logic [8:0] seq_reg,  //i
    input  logic [7:0] seq_dat   //i
);

  typedef enum logic [2:0] {
    NONE   = 3'd0,
    CPU    = 3'd1,
    NUMBER = 3'd2,  // the sequencer's register number
    DATA   = 3'd3,  // its data
    BACK   = 3'd4   // the CPU's number again
  } owner_t;

  typedef logic [15:0] port_t;

  owner_t       owner;
  port_t        port;  // the CPU's
  logic         is_number;  // ... an OPL3 register's number
  port_t        last_port;  // its last one
  logic   [7:0] last_num;
  logic         last_vld;  // it has written one

  assign port = cpu.addr[17:2];
  assign is_number = (port == 16'h0220)
                   | (port == 16'h0222)
                   | (port == 16'h0228)
                   | (port == 16'h0388)
                   | (port == 16'h038A);

  always_ff @(negedge cpu.arst_n or posedge cpu.clk) begin : _owner
    if (cpu.arst_n == 1'b0) begin
      owner     <= NONE;
      last_port <= '0;
      last_num  <= '0;
      last_vld  <= 1'b0;
    end
    else begin
      unique case (owner)
        NONE: begin
          if (seq_vld == 1'b1) begin
            owner <= NUMBER;
          end
          else if (cpu.vld == 1'b1) begin
            owner <= CPU;
          end
        end
        CPU: begin
          if (card.rdy == 1'b1) begin
            owner <= NONE;
            if ((is_number == 1'b1) && (cpu.we != '0)) begin
              last_port <= port;
              last_num  <= cpu.wdat[7:0];
              last_vld  <= 1'b1;
            end
          end
        end
        NUMBER: begin
          if (card.rdy == 1'b1) begin
            owner <= DATA;
          end
        end
        DATA: begin
          if (card.rdy == 1'b1) begin
            owner <= (last_vld == 1'b1) ? BACK : NONE;
          end
        end
        default: begin  // BACK
          if (card.rdy == 1'b1) begin
            owner <= NONE;
          end
        end
      endcase
    end
  end : _owner

  port_t seq_port;

  assign seq_port = {14'(16'h0220 >> 2), seq_reg[8], 1'b0};  // 220, or 222: bank 1

  always_comb begin
    card.vld  = (owner != NONE);
    card.we   = '1;
    card.addr = {14'h0, seq_port};
    card.wdat = {24'h0, seq_reg[7:0]};
    unique case (owner)
      CPU: begin
        card.we   = cpu.we;
        card.addr = cpu.addr;
        card.wdat = cpu.wdat;
      end
      DATA: begin
        card.addr = {14'h0, seq_port | 16'h0001};
        card.wdat = {24'h0, seq_dat};
      end
      BACK: begin
        card.addr = {14'h0, last_port};
        card.wdat = {24'h0, last_num};
      end
      default: ;
    endcase
  end

  assign cpu.rdy  = card.rdy & (owner == CPU);
  assign cpu.rdat = card.rdat;
  assign seq_rdy  = card.rdy & (owner == DATA);

endmodule : opl_share

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 21: TetriSaraj, the full game
// -----------------------------------------------------------------------------
