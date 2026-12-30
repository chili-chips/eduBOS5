// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 12: the host's writes into the block RAM, a byte each, at
//   the register's own number: {0, 0, bank, register}. The sweep reads
//   them a byte a clock (opl3b_core).
//
//   As part 11's opl3s_regs:
//   - OPL2 mode keeps waveforms 0..3, masked at the write
//   - C0 keeps its routing as opl3_regs takes it: A and B in OPL2 mode
//   - the keys and NTS are events, kept in flops: a B0 write keys its
//     channel's two operators; a 4-op pair's first channel keys all four;
//     NTS is taken at an A0 or B0 write, by channels 3..5 at a 104 write
//
//   A RAM has no reset. After the reset this block writes all 2048
//   bytes, a byte a clock: the registers 0, but C0 to A and B; each
//   operator silent, released, at phase 0. The first frame has time.
//
//   Derived from opl3_fpga's control_operators.sv (Greg Taylor), by way of
//   part 11's opl3s_regs.sv.
//==========================================================================

module opl3b_regs
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
  import opl3b_pkg::*;
(
    input  logic               clk,      //i
    input  logic               srst_n,   //i

    input  opl3_reg_wr_t       reg_wr,   //i from the log
    input  logic               newm,     //i 105 bit 0: OPL3 mode
    input  logic               nts,      //i 08 bit 6: keyboard split
    input  logic         [5:0] conn,     //i 104: 4-op pairs

    output logic               we,       //o the block RAM's write
    output mem_addr_t          waddr,    //o
    output logic         [7:0] wdata,    //o
    output logic               ready,    //o the clear is done

    input  logic               op_bank,  //i the sweep's operator
    input  logic         [3:0] op_ch,    //i its channel
    output logic               kon,      //o its channel's key
    output logic               op_nts    //o the NTS its channel took
);

  //--------------------------------------
  // The clear after the reset: a byte a clock
  //--------------------------------------
  logic      clearing;
  mem_addr_t clr_addr;

  always_ff @(negedge srst_n or posedge clk) begin : _clear
    if (srst_n == 1'b0) begin
      clearing <= 1'b1;
      clr_addr <= '0;
    end
    else if (clearing == 1'b1) begin
      clr_addr <= clr_addr + 1'b1;
      clearing <= (clr_addr != '1);
    end
  end : _clear

  // C0 after the reset: A and B, as opl3_regs' ch_out
  localparam ch_out_reg_t C0_RESET = '{
      chd: 1'b0,
      chc: 1'b0,
      chb: 1'b1,
      cha: 1'b1,
      fb: 3'd0,
      cnt: 1'b0
  };

  // An operator's state after the reset: level 511, released (Nuked's)
  function automatic logic [7:0] clear_byte(input mem_addr_t a);
    if (a[MEM_AW-1] == 1'b1) begin
      unique case (a[3:0])
        SB_LVL0: return 8'hff;
        SB_LVL1: return {EG_RELEASE, 5'd0, 1'b1};
        default: return 8'h00;
      endcase
    end
    return ((a[7:4] == 4'hc) & (a[3:0] <= 4'h8)) ? C0_RESET : 8'h00;
  endfunction

  //--------------------------------------
  // The host's write, as the register keeps it
  //--------------------------------------
  logic [3:0] ch_off;  // 0..8: a channel's

  assign ch_off = reg_wr.address[3:0];

  // An operator's group goes from first to first + 21, a channel's to + 8
  function automatic logic in_op(input logic [7:0] first);
    return (reg_wr.address >= first) & (reg_wr.address <= first + 8'h15);
  endfunction

  function automatic logic in_ch(input logic [7:0] first);
    return (reg_wr.address >= first) & (reg_wr.address <= first + 8'h08);
  endfunction

  logic [7:0] byte_in;

  always_comb begin : _decode
    ch_out_reg_t c0;

    c0      = ch_out_reg_t'(reg_wr.data);
    byte_in = reg_wr.data;
    if (in_op(8'he0) == 1'b1) begin
      byte_in = {5'd0, reg_wr.data[2] & newm, reg_wr.data[1:0]};  // OPL2: 0..3
    end
    else if (in_ch(8'hc0) == 1'b1) begin
      if (newm == 1'b0) begin  // OPL2 mode: A and B only
        c0 = '{chd: 1'b0, chc: 1'b0, chb: 1'b1, cha: 1'b1, fb: c0.fb, cnt: c0.cnt};
      end
      byte_in = c0;
    end
  end : _decode

  //--------------------------------------
  // The RAM's write port: the clear's, or the host's
  //--------------------------------------
  always_comb begin : _port
    we    = reg_wr.valid;
    waddr = {2'b00, reg_wr.bank_num, reg_wr.address};
    wdata = byte_in;
    if (clearing == 1'b1) begin
      we    = 1'b1;
      waddr = clr_addr;
      wdata = clear_byte(clr_addr);
    end
  end : _port

  //--------------------------------------
  // The keys: one a channel, set by a B0 write
  //--------------------------------------
  logic [BANKS-1:0][CHANNELS-1:0] key;
  logic [      2:0]               wr_pair;  // 104's bit for the channel written
  logic                           wr_first;  // a pair's first channel
  logic                           wr_second;  // its second
  logic                           wr_key;  // a B0..B8 write

  assign wr_pair   = (reg_wr.bank_num == 1'b1) ? 3'd3 + 3'(ch_off % 4'd3) : 3'(ch_off % 4'd3);
  assign wr_first  = (ch_off < 4'd3) & conn[wr_pair];
  assign wr_second = (ch_off >= 4'd3) & (ch_off < 4'd6) & conn[wr_pair];
  assign wr_key    = reg_wr.valid & (reg_wr.address >= 8'hb0) & (reg_wr.address <= 8'hb8);

  always_ff @(negedge srst_n or posedge clk) begin : _keys
    if (srst_n == 1'b0) begin
      key <= '0;
    end
    else if (wr_key == 1'b1) begin
      if (wr_second == 1'b0) begin
        key[reg_wr.bank_num][ch_off] <= reg_wr.data[5];
      end
      if (wr_first == 1'b1) begin
        key[reg_wr.bank_num][ch_off+4'd3] <= reg_wr.data[5];
      end
    end
  end : _keys

  // NTS: as a channel last took it
  logic [BANKS-1:0][CHANNELS-1:0] ch_nts;
  logic                           wr_note;  // an A0..A8 or B0..B8 write
  logic                           wr_conn;  // a 104 write

  assign wr_note = reg_wr.valid & (reg_wr.address[7:5] == 3'b101) & (ch_off <= 4'h8);
  assign wr_conn = reg_wr.valid & (reg_wr.bank_num == 1'b1) & (reg_wr.address == 8'h04);

  always_ff @(negedge srst_n or posedge clk) begin : _nts
    if (srst_n == 1'b0) begin
      ch_nts <= '0;
    end
    else if (wr_conn == 1'b1) begin
      for (int b = 0; b < BANKS; b++) begin
        for (int c = 3; c < 6; c++) begin
          ch_nts[b][c] <= nts;
        end
      end
    end
    else if (wr_note == 1'b1) begin
      if (wr_second == 1'b0) begin
        ch_nts[reg_wr.bank_num][ch_off] <= nts;
      end
      if (wr_first == 1'b1) begin
        ch_nts[reg_wr.bank_num][ch_off+4'd3] <= nts;
      end
    end
  end : _nts

  assign ready  = ~clearing;
  assign kon    = key[op_bank][op_ch];
  assign op_nts = ch_nts[op_bank][op_ch];

endmodule : opl3b_regs
