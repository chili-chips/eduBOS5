// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 11: the operators' and channels' registers, in one block
//   RAM. Part 7's opl3_op_regs kept them in eight LUT RAMs; here a host
//   write goes into one byte lane of a word:
//
//     page PG_OP, {bank, offset}    20, 40, 60, 80: lanes 0..3
//     page PG_WS, {bank, offset}    E0: lane 0
//     page PG_CH, {bank, channel}   A0, B0, C0: lanes 0..2
//
//   The sweep reads a word a step, on the other port (opl3s_op).
//
//   As in part 7:
//   - OPL2 mode keeps waveforms 0..3, masked at the write
//   - C0 keeps its routing as opl3_regs takes it: A and B in OPL2 mode
//   - the keys and NTS are events, kept in flops: a B0 write keys its
//     channel's two operators; a 4-op pair's first channel keys all four;
//     NTS is taken at an A0 or B0 write, by channels 3..5 at a 104 write
//
//   A RAM has no reset. After the reset this block writes every word of
//   the three pages, 192 steps: 0, but C0 to A and B, as opl3_regs. A host
//   write in those steps is lost.
//
//   Derived from opl3_fpga's control_operators.sv (Greg Taylor), by way of
//   part 7's opl3_op_regs.sv.
//==========================================================================

module opl3s_regs
  import opl3_regs_pkg::*;
  import opl3_pkg::*;
(
    input  logic               clk,     //i
    input  logic               srst_n,  //i
    input  logic               ce,      //i clock enable

    input  opl3_reg_wr_t       reg_wr,  //i from the host bus
    input  logic               newm,    //i 105 bit 0: OPL3 mode
    input  logic               nts,     //i 08 bit 6: keyboard split
    input  logic         [5:0] conn,    //i 104: 4-op pairs

    input  logic               re,      //i the sweep's read
    input  ram_addr_t          raddr,   //i
    output ram_word_t          rdata,   //o a step later

    input  op_id_t             op,      //i the operator at R
    output logic               kon,     //o its channel's key
    output logic               op_nts   //o the NTS its channel took
);

  //--------------------------------------
  // The clear after the reset: a word a step
  //--------------------------------------
  logic      clearing;
  ram_addr_t clr_addr;

  always_ff @(negedge srst_n or posedge clk) begin : _clear
    if (srst_n == 1'b0) begin
      clearing <= 1'b1;
      clr_addr <= '0;
    end
    else if ((ce == 1'b1) && (clearing == 1'b1)) begin
      clr_addr <= clr_addr + 1'b1;
      clearing <= (clr_addr != RAM_AW'(REG_WORDS - 1));
    end
  end : _clear

  //--------------------------------------
  // The host's write: which page, which lane
  //--------------------------------------
  op_off_t op_off;  // an operator's offset
  ch_num_t ch_off;  // a channel's

  assign op_off = reg_wr.address[4:0];
  assign ch_off = reg_wr.address[3:0];

  // An operator's group goes from first to first + 21
  function automatic logic in_op(input logic [7:0] a, input logic [7:0] first);
    return (a >= first) & (a <= first + 8'h15);
  endfunction

  // A channel's goes to first + 8
  function automatic logic in_ch(input logic [7:0] a, input logic [7:0] first);
    return (a >= first) & (a <= first + 8'h08);
  endfunction

  reg_page_e       page;
  ram_be_t         lane;  // none: not a register of this RAM
  logic      [7:0] byte_in;  // the data, as kept

  always_comb begin : _decode
    logic        [7:0] a;
    ch_out_reg_t       c0;

    a       = reg_wr.address;
    c0      = ch_out_reg_t'(reg_wr.data);
    page    = PG_OP;
    lane    = '0;
    byte_in = reg_wr.data;
    if (in_op(a, 8'h20) == 1'b1) begin
      lane = 4'b0001;
    end
    else if (in_op(a, 8'h40) == 1'b1) begin
      lane = 4'b0010;
    end
    else if (in_op(a, 8'h60) == 1'b1) begin
      lane = 4'b0100;
    end
    else if (in_op(a, 8'h80) == 1'b1) begin
      lane = 4'b1000;
    end
    else if (in_op(a, 8'he0) == 1'b1) begin
      page    = PG_WS;
      lane    = 4'b0001;
      byte_in = {5'd0, reg_wr.data[2] & newm, reg_wr.data[1:0]};  // OPL2: 0..3
    end
    else if (in_ch(a, 8'ha0) == 1'b1) begin
      page = PG_CH;
      lane = 4'b0001;
    end
    else if (in_ch(a, 8'hb0) == 1'b1) begin  // BD is offset 13: no channel's
      page    = PG_CH;
      lane    = 4'b0010;
      byte_in = {3'd0, reg_wr.data[4:0]};
    end
    else if (in_ch(a, 8'hc0) == 1'b1) begin
      page = PG_CH;
      lane = 4'b0100;
      if (newm == 1'b0) begin  // OPL2 mode: A and B only
        c0 = '{chd: 1'b0, chc: 1'b0, chb: 1'b1, cha: 1'b1, fb: c0.fb, cnt: c0.cnt};
      end
      byte_in = c0;
    end
  end : _decode

  //--------------------------------------
  // The RAM: the clear's write, or the host's
  //--------------------------------------
  ram_be_t   we;
  ram_addr_t waddr;
  ram_word_t wdata;
  ch_word_t  ch_clear;

  assign ch_clear = '{unused: '0, c0: C0_RESET, pad: '0, block: '0, fnum_hi: '0, a0: '0};

  always_comb begin : _port
    we = (reg_wr.valid == 1'b1) ? lane : '0;
    waddr = (page == PG_CH) ? {page, reg_wr.bank_num, 1'b0, ch_off}
                            : {page, reg_wr.bank_num, op_off};
    wdata = {LANES{byte_in}};
    if (clearing == 1'b1) begin
      we    = '1;
      waddr = clr_addr;
      wdata = (reg_page_e'(clr_addr[RAM_AW-1-:2]) == PG_CH) ? ram_word_t'(ch_clear) : '0;
    end
  end : _port

  opl3s_sdp u_ram (
      .clk   (clk),
      .ce    (ce),
      .we    (we),
      .waddr (waddr),
      .wdata (wdata),
      .re    (re),
      .raddr (raddr),
      .rdata (rdata)
  );

  //--------------------------------------
  // The keys: one a channel, set by a B0 write
  //--------------------------------------
  logic [BANKS-1:0][CHANNELS-1:0] key;
  logic                           wr_pair;  // the channel written is in a pair (104)
  logic                           wr_first;  // a pair's first channel
  logic                           wr_second;  // its second
  logic                           wr_key;  // a B0..B8 write

  assign wr_pair   = conn[pair_bit(reg_wr.bank_num, ch_off)];
  assign wr_first  = (ch_off < 4'd3) & wr_pair;
  assign wr_second = (ch_off >= 4'd3) & (ch_off < 4'd6) & wr_pair;
  assign wr_key    = reg_wr.valid & (reg_wr.address >= 8'hb0) & (reg_wr.address <= 8'hb8);

  always_ff @(negedge srst_n or posedge clk) begin : _keys
    if (srst_n == 1'b0) begin
      key <= '0;
    end
    else if ((ce == 1'b1) && (wr_key == 1'b1)) begin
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
    else if ((ce == 1'b1) && (wr_conn == 1'b1)) begin
      for (int b = 0; b < BANKS; b++) begin
        for (int c = 3; c < 6; c++) begin
          ch_nts[b][c] <= nts;
        end
      end
    end
    else if ((ce == 1'b1) && (wr_note == 1'b1)) begin
      if (wr_second == 1'b0) begin
        ch_nts[reg_wr.bank_num][ch_off] <= nts;
      end
      if (wr_first == 1'b1) begin
        ch_nts[reg_wr.bank_num][ch_off+4'd3] <= nts;
      end
    end
  end : _nts

  // the operator's own channel
  ch_num_t ch;

  assign ch     = op_channel(op.num);
  assign kon    = key[op.bank][ch];
  assign op_nts = ch_nts[op.bank][ch];

endmodule : opl3s_regs
