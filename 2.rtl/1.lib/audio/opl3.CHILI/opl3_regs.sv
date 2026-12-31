// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 2: the register file. One place decodes every chip-wide
//   register and the channels' output bits; the blocks read typed fields.
//   Derived from the decoders of opl3_fpga (Greg Taylor): timers.sv,
//   channels.sv, control_operators.sv, leds.sv.
//
//   The per-operator registers (20..95, E0..F5) and the channels' tone
//   (A0..B8, C0's FB) are the chip's own: control_operators (parts 2..6),
//   opl3_op_regs (part 7), opl3s_regs (part 11).
//
//   As the real chip, and Nuked-OPL3:
//   - 04 with bit 7 set clears the timer flags. Its other bits are not
//     taken. Upstream took them too
//   - C0..C8 in OPL2 mode: the channel goes to A and B, whatever the
//     data's bits 7..4 say. The mode is the one at the write. Upstream
//     sent each channel to all four outputs instead: 6 dB too loud
//==========================================================================

module opl3_regs
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
(
    input  logic                                   clk,      //i
    input  logic                                   srst_n,   //i
    input  logic                                   ce,       //i clock enable

    input  opl3_reg_wr_t                           reg_wr,   //i from the host bus
    output glb_regs_t                              glb,      //o the chip-wide registers
    output logic                                   irq_rst,  //o 04 bit 7: one clock
    output ch_out_t      [BANKS-1:0][CHANNELS-1:0] ch_out,   //o C0..C8, both banks
    output logic         [      3:0]               kon_led   //o B0..B3 bit 5: key-on
);

  reg_e      reg_n;  // {bank, register}
  reg_data_t d;  // the data, in each register's view
  ch_num_t   ch;  // a channel's register: its offset from A0, B0 or C0
  logic      is_kon_led;  // B0..B3 of bank 0
  logic      is_ch_out;  // C0..C8
  ch_out_t   ch_new;  // what a C0..C8 write keeps

  assign reg_n      = reg_e'({reg_wr.bank_num, reg_wr.address});
  assign d          = reg_data_t'(reg_wr.data);
  assign ch         = reg_wr.address[3:0];
  assign is_kon_led = (reg_wr.bank_num == 1'b0) & (reg_wr.address[7:2] == REG_KON[7:2]);
  assign is_ch_out  = (reg_wr.address >= REG_CH_OUT) & (reg_wr.address < REG_CH_OUT + 8'(CHANNELS));

  always_comb begin : _ch_new
    ch_new = '{
        chd: d.ch_out.chd,
        chc: d.ch_out.chc,
        chb: d.ch_out.chb,
        cha: d.ch_out.cha,
        cnt: d.ch_out.cnt
    };
    if (glb.newm == 1'b0) begin  // OPL2 mode: A and B only, whatever bits 7..4 say
      ch_new = '{
          chd: CH_OUT_OPL2.chd,
          chc: CH_OUT_OPL2.chc,
          chb: CH_OUT_OPL2.chb,
          cha: CH_OUT_OPL2.cha,
          cnt: d.ch_out.cnt
      };
    end
  end : _ch_new

  //--------------------------------------
  // The chip-wide registers
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _glb
    if (srst_n == 1'b0) begin
      glb     <= '0;
      irq_rst <= 1'b0;
      kon_led <= '0;
    end
    else if (ce == 1'b1) begin
      irq_rst <= 1'b0;
      if (reg_wr.valid == 1'b1) begin
        unique case (reg_n)
          REG_TIMER1: glb.timer.t1 <= d.raw;
          REG_TIMER2: glb.timer.t2 <= d.raw;
          REG_TCTRL: begin
            if (d.tctrl.irq_rst == 1'b1) begin
              irq_rst <= 1'b1;
            end
            else begin
              glb.timer.mt1 <= d.tctrl.mt1;
              glb.timer.mt2 <= d.tctrl.mt2;
              glb.timer.st2 <= d.tctrl.st2;
              glb.timer.st1 <= d.tctrl.st1;
            end
          end
          REG_NTS:    glb.nts <= d.nts.nts;
          REG_BD:     glb.bd <= d.bd;
          REG_CONN:   glb.conn <= d.conn.conn;
          REG_NEW:    glb.newm <= d.newm.newm;
          default:    ;
        endcase
        // B0..B3 of bank 0: the LEDs show channels 0 to 3's key-on
        if (is_kon_led == 1'b1) begin
          kon_led[ch[1:0]] <= d.kon.kon;
        end
      end
    end
  end : _glb

  //--------------------------------------
  // C0..C8: the outputs and CNT of each channel
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _ch
    if (srst_n == 1'b0) begin
      ch_out <= {(BANKS * CHANNELS) {CH_OUT_OPL2}};
    end
    else if (ce == 1'b1) begin
      if ((reg_wr.valid == 1'b1) && (is_ch_out == 1'b1)) begin
        ch_out[reg_wr.bank_num][ch] <= ch_new;
      end
    end
  end : _ch

endmodule : opl3_regs
