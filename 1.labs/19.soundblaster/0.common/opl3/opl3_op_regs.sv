// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 7: the operators' and channels' registers, read by slot.
//   The host writes them a byte at a time; the sweep reads all an
//   operator needs at once, in its p0.
//
//     per operator, 36:  20..35, 40..55, 60..75, 80..95, E0..F5
//     per channel, 18:   A0..A8, B0..B8 (block, F-number), C0's FB
//     the keys, 18:      B0..B8 bit 5, as flops
//     NTS, 18:           08 bit 6, as each channel last took it
//
//   Each register group is a small LUT RAM of its own type, written whole
//   and read without a clock. The address is {bank, offset}: an operator's
//   offset is 0..5, 8..13 or 16..21, a channel's 0..8.
//
//   A 4-op pair (104) plays channel c's note on all four operators:
//   channel c + 3's operators read channel c's A0, B0.
//
//   The key is an event, as in Nuked-OPL3: a B0 write keys its channel's two
//   operators on or off. A 4-op pair's first channel keys all four, and a
//   B0 write to its second channel keys none. A later 104 write leaves the
//   keys as they are.
//
//   NTS (08) works the same way. A channel takes it at its A0 or B0 write;
//   a 104 write makes channels 3..5 take it. Until then the channel keeps
//   the NTS it had: Nuked-OPL3 works out the key scale only then.
//
//   A RAM has no reset. After the reset this block writes 0 into every
//   word, 64 clocks, as the chip's IC pin clears its registers. A host
//   write in those clocks is lost.
//
//   Derived from opl3_fpga's control_operators.sv (Greg Taylor): its RAMs
//   and the 4-op address choice, there per register and per bank.
//==========================================================================

module opl3_op_regs
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
(
    input  logic                                   clk,     //i
    input  logic                                   srst_n,  //i
    input  logic                                   ce,      //i clock enable

    input  opl3_reg_wr_t                           reg_wr,  //i from the host bus
    input  logic                                   newm,    //i 105 bit 0: OPL3 mode
    input  logic                                   nts,     //i 08 bit 6: keyboard split
    input  logic         [      5:0]               conn,    //i 104: 4-op pairs
    input  ch_out_t      [BANKS-1:0][CHANNELS-1:0] ch_out,  //i C0..C8: CNT

    input  op_id_t                                 op,      //i the operator at p0
    output op_regs_t                               regs,    //o its registers
    output logic                                   op_nts   //o the NTS its channel took
);

  localparam int AW = 6;        // {bank, offset}: 64 words
  localparam int N  = 2 ** AW;

  //--------------------------------------
  // The clear after the reset: one word a clock
  //--------------------------------------
  logic          clearing;
  logic [AW-1:0] clr_addr;

  always_ff @(negedge srst_n or posedge clk) begin : _clear
    if (srst_n == 1'b0) begin
      clearing <= 1'b1;
      clr_addr <= '0;
    end
    else if ((ce == 1'b1) && (clearing == 1'b1)) begin
      clr_addr <= clr_addr + 1'b1;
      clearing <= (clr_addr != AW'(N - 1));
    end
  end : _clear

  //--------------------------------------
  // The write port: the host's register, or the clear
  //--------------------------------------
  // An operator's group is 32 registers (20..3F), a channel's 16 (A0..AF)
  logic [AW-1:0] op_wr_addr;
  logic [AW-1:0] ch_wr_addr;
  logic [   7:0] wr_data;
  logic [   4:0] op_off;  // 0..21: an operator's
  logic [   3:0] ch_off;  // 0..8: a channel's

  assign op_off     = reg_wr.address[4:0];
  assign ch_off     = reg_wr.address[3:0];
  assign op_wr_addr = (clearing == 1'b1) ? clr_addr : {reg_wr.bank_num, op_off};
  assign ch_wr_addr = (clearing == 1'b1) ? clr_addr : {reg_wr.bank_num, 1'b0, ch_off};
  assign wr_data    = (clearing == 1'b1) ? '0       : reg_wr.data;

  // A group's write: during the clear, or a host write to it. An
  // operator's group goes from first to first + 21, a channel's to + 8
  function automatic logic wr_op(input logic [7:0] first);
    return clearing
         | (reg_wr.valid & (reg_wr.address >= first) & (reg_wr.address <= first + 8'h15));
  endfunction

  function automatic logic wr_ch(input logic [7:0] first);
    return clearing
         | (reg_wr.valid & (reg_wr.address >= first) & (reg_wr.address <= first + 8'h08));
  endfunction

  // B0..B8 bits 4..0: the block, the F-number's top
  typedef struct packed {
    logic [2:0] block;    // [4:2]
    logic [1:0] fnum_hi;  // [1:0]
  } b0_t;

  //--------------------------------------
  // The RAMs: up to 64 words, LUT RAM in both tools. Plain bytes: Gowin
  // makes no RAM of a struct type. The read gives each its type
  //--------------------------------------
  (* ram_style = "distributed" *)
  logic  [7:0] r20_ram[N]  /* synthesis syn_ramstyle = "distributed_ram" */;
  (* ram_style = "distributed" *)
  logic  [7:0] r40_ram[N]  /* synthesis syn_ramstyle = "distributed_ram" */;
  (* ram_style = "distributed" *)
  logic  [7:0] r60_ram[N]  /* synthesis syn_ramstyle = "distributed_ram" */;
  (* ram_style = "distributed" *)
  logic  [7:0] r80_ram[N]  /* synthesis syn_ramstyle = "distributed_ram" */;
  (* ram_style = "distributed" *)
  wave_e       ws_ram [N]  /* synthesis syn_ramstyle = "distributed_ram" */;
  (* ram_style = "distributed" *)
  logic  [7:0] a0_ram [N]  /* synthesis syn_ramstyle = "distributed_ram" */;
  (* ram_style = "distributed" *)
  logic  [4:0] b0_ram [N]  /* synthesis syn_ramstyle = "distributed_ram" */;
  (* ram_style = "distributed" *)
  logic  [2:0] fb_ram [N]  /* synthesis syn_ramstyle = "distributed_ram" */;

  always_ff @(posedge clk) begin : _write
    if (ce == 1'b1) begin
      if (wr_op(8'h20) == 1'b1) begin
        r20_ram[op_wr_addr] <= wr_data;
      end
      if (wr_op(8'h40) == 1'b1) begin
        r40_ram[op_wr_addr] <= wr_data;
      end
      if (wr_op(8'h60) == 1'b1) begin
        r60_ram[op_wr_addr] <= wr_data;
      end
      if (wr_op(8'h80) == 1'b1) begin
        r80_ram[op_wr_addr] <= wr_data;
      end
      // OPL2 mode keeps waveforms 0..3: masked at the write, as on the chip
      if (wr_op(8'he0) == 1'b1) begin
        ws_ram[op_wr_addr] <= wave_e'({wr_data[2] & newm, wr_data[1:0]});
      end
      if (wr_ch(8'ha0) == 1'b1) begin
        a0_ram[ch_wr_addr] <= wr_data;
      end
      if (wr_ch(8'hb0) == 1'b1) begin  // BD is offset 13: no channel's
        b0_ram[ch_wr_addr] <= wr_data[4:0];
      end
      if (wr_ch(8'hc0) == 1'b1) begin
        fb_ram[ch_wr_addr] <= wr_data[3:1];  // C0..C8 bits 3..1
      end
    end
  end : _write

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

  //--------------------------------------
  // The read: the operator at p0
  //--------------------------------------
  logic [   3:0] ch;  // its channel
  logic [   2:0] pair;  // the 4-op pair channels 3..5 would close: 104's bit
  logic          pair4;  // the operator is in such a pair's second channel
  logic [   3:0] note_ch;  // where its note comes from
  logic [AW-1:0] op_addr;
  logic [AW-1:0] ch_addr;
  r20_t          r20;
  r40_t          r40;
  r60_t          r60;
  r80_t          r80;
  b0_t           b0;

  assign ch      = op_channel(op.num);
  assign pair    = (op.bank == 1'b1) ? 3'(ch) : 3'(ch) - 3'd3;  // bank 1: 3 + (ch - 3)
  assign pair4   = (ch >= 4'd3) & (ch < 4'd6) & conn[pair];
  assign note_ch = (pair4 == 1'b1) ? ch - 4'd3 : ch;
  assign op_addr = {op.bank, op_offset(op.num)};
  assign ch_addr = {op.bank, 1'b0, note_ch};

  assign r20     = r20_t'(r20_ram[op_addr]);
  assign r40     = r40_t'(r40_ram[op_addr]);
  assign r60     = r60_t'(r60_ram[op_addr]);
  assign r80     = r80_t'(r80_ram[op_addr]);
  assign b0      = b0_t'(b0_ram[ch_addr]);

  always_comb begin : _regs
    regs.pitch = '{
        fnum: {b0.fnum_hi, a0_ram[ch_addr]},
        block: b0.block,
        mult: r20.mult,
        vib: r20.vib
    };
    regs.env = '{
        am: r20.am,
        egt: r20.egt,
        ksr: r20.ksr,
        ksl: r40.ksl,
        tl: r40.tl,
        ar: r60.ar,
        dr: r60.dr,
        sl: r80.sl,
        rr: r80.rr
    };
    regs.ws = ws_ram[op_addr];
    // a pair's CNT is its first channel's; CNT2 the operator's own
    regs.ch = '{
        kon: key[op.bank][ch],
        fb: fb_ram[ch_addr],
        cnt: ch_out[op.bank][note_ch].cnt,
        cnt2: ch_out[op.bank][ch].cnt
    };
    op_nts = ch_nts[op.bank][ch];
  end : _regs

endmodule : opl3_op_regs
