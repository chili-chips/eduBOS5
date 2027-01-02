// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 11: the small OPL3. Part 7's chip, folded: the same
//   module name, ports and register map, the same samples. Part 8's card
//   takes it as it is.
//
//     host bus -> opl3_host_if -> opl3_regs -> glb (part 2's)
//                                 opl3s_regs -> the register RAM, the keys
//     sample_en -> opl3_timers -> status, irq_n (part 2's)
//     the sweep: R, C, M -> opl3s_op -> opl3s_mix -> A, B, C, D
//
//   What moved: every register and state word from LUT RAM and flops into
//   two block RAMs; four slot steps instead of two, each unit used in
//   each step (opl3s_op).
//
//   A sample: sample_en, then 38 slots of 4 steps. Slot s reads operator
//   s (R), sums operator s - 1 (C), mixes operator s - 2 (M). valid and
//   the four outputs come two steps after slot 37: 154 steps in all. Then
//   the chip waits; host writes go in now. So SAMPLE_CLKS must leave room:
//   256 in the chip bench, 288 in part 10, 544 in part 8, 2176 on the
//   board.
//
//   The clock enable: every flop and RAM port waits for ce, as in part 7.
//==========================================================================

module opl3
  import opl3_regs_pkg::*;
  import opl3_pkg::*;
#(
    parameter int SAMPLE_CLKS = CLK_DIV_COUNT  // steps (ce) a sample: 704 at 35 MHz
) (
    input  logic             clk,           //i
    input  logic             ic_n,          //i reset, synchronous to clk
    input  logic             ce,            //i clock enable

    // the YMF262's host bus
    input  logic             cs_n,          //i
    input  logic             wr_n,          //i
    input  host_addr_t       address,       //i A1, A0
    input  logic       [7:0] din,           //i
    output logic       [7:0] dout,          //o
    output logic             irq_n,         //o

    output logic             sample_valid,  //o one clock a sample
    output opl3_out_t        sample,        //o A, B, C, D
    output logic       [3:0] led            //o key-on, channels 0 to 3
);

  localparam int CW = $clog2(SAMPLE_CLKS);

  //--------------------------------------
  // The sweep: a sample strobe, then the slots, 4 steps each. Three
  // stages: R reads, C computes, M mixes
  //--------------------------------------
  logic    [CW-1:0] cnt;  // steps into the sample
  logic             wrap;  // its last step
  logic             sample_en;
  step_t            ph;  // the slot's step, one-hot; 0 between sweeps
  stage_t           st_r;
  stage_t           st_c;
  stage_t           st_m;
  op_off_t          r_off;  // st_r's register offset: the RAM reads it from a flop
  ch_num_t          r_ch;  // st_r's channel: the decode and the key read it from a flop

  assign wrap = (cnt == CW'(SAMPLE_CLKS - 1));

  // the operator after s, bank 0 first; none after the last
  function automatic stage_t next_op(input stage_t s);
    if ((s.en == 1'b0) || (s.op == OP_LAST)) begin
      return '0;
    end
    if (s.op.num == op_num_t'(OPERATORS - 1)) begin
      return '{en: 1'b1, op: '{bank: 1'b1, num: '0}};
    end
    return '{en: 1'b1, op: '{bank: s.op.bank, num: s.op.num + 1'b1}};
  endfunction

  stage_t r_next;

  assign r_next = next_op(st_r);

  always_ff @(negedge ic_n or posedge clk) begin : _sweep
    if (ic_n == 1'b0) begin
      cnt       <= '0;
      sample_en <= 1'b0;
      ph        <= '0;
      st_r      <= '0;
      st_c      <= '0;
      st_m      <= '0;
      r_off     <= '0;
      r_ch      <= '0;
    end
    else if (ce == 1'b1) begin
      sample_en <= wrap;
      cnt       <= (wrap == 1'b1) ? '0 : cnt + 1'b1;
      if (wrap == 1'b1) begin  // slot 0 starts with sample_en
        ph    <= step_t'(1 << STEP_0);
        st_r  <= '{en: 1'b1, op: '0};
        r_off <= '0;
        r_ch  <= '0;
        st_c  <= '0;
        st_m  <= '0;
      end
      else if (ph != '0) begin
        ph <= {ph[STEPS-2:0], ph[STEPS-1]};
        if (ph[STEP_3] == 1'b1) begin  // the next slot
          st_r  <= r_next;
          r_off <= op_offset(r_next.op.num);
          r_ch  <= op_channel(r_next.op.num);
          st_c  <= st_r;
          st_m  <= st_c;
          if ((st_r.en | st_c.en) == 1'b0) begin  // the mix is done
            ph <= '0;
          end
        end
      end
    end
  end : _sweep

  // The first sweep after a reset: the state RAM holds nothing yet
  logic fresh;

  always_ff @(negedge ic_n or posedge clk) begin : _fresh
    if (ic_n == 1'b0) begin
      fresh <= 1'b1;
    end
    else if ((ce & sample_valid) == 1'b1) begin
      fresh <= 1'b0;
    end
  end : _fresh

  //--------------------------------------
  // The host bus, the chip-wide registers, the timers (part 2's)
  //--------------------------------------
  opl3_reg_wr_t reg_wr;
  glb_regs_t    glb;
  logic         irq_rst;
  status_t      status;

  opl3_host_if u_host (
      .clk     (clk),
      .srst_n  (ic_n),
      .ce      (ce),
      .cs_n    (cs_n),
      .wr_n    (wr_n),
      .address (address),
      .din     (din),
      .dout    (dout),
      .newm    (glb.newm),
      .status  (status),
      .reg_wr  (reg_wr)
  );

  opl3_regs u_regs (
      .clk     (clk),
      .srst_n  (ic_n),
      .ce      (ce),
      .reg_wr  (reg_wr),
      .glb     (glb),
      .irq_rst (irq_rst),
      .ch_out  (  /*LINT:OK*/),  // C0 is in the register RAM here
      .kon_led (led)
  );

  opl3_timers u_timers (
      .clk       (clk),
      .srst_n    (ic_n),
      .ce        (ce),
      .sample_en (sample_en),
      .regs      (glb.timer),
      .irq_rst   (irq_rst),
      .status    (status),
      .irq_n     (irq_n)
  );

  //--------------------------------------
  // The registers by slot, the operator, the mix
  //--------------------------------------
  logic      reg_re;
  ram_addr_t reg_raddr;
  ram_word_t reg_rdata;
  logic      kon_ch;
  logic      nts_ch;
  wave_t     out_p6;  // the M operator's output: part 7's name, for the chip bench
  wave_t     last;
  mix_wt_t   wt;

  opl3s_regs u_op_regs (
      .clk    (clk),
      .srst_n (ic_n),
      .ce     (ce),
      .reg_wr (reg_wr),
      .newm   (glb.newm),
      .nts    (glb.nts),
      .conn   (glb.conn),
      .re     (reg_re),
      .raddr  (reg_raddr),
      .rdata  (reg_rdata),
      .bank   (st_r.op.bank),
      .ch     (r_ch),
      .kon    (kon_ch),
      .op_nts (nts_ch)
  );

  opl3s_op u_operator (
      .clk       (clk),
      .srst_n    (ic_n),
      .ce        (ce),
      .ph        (ph),
      .st_r      (st_r),
      .st_c      (st_c),
      .st_m      (st_m),
      .r_off     (r_off),
      .r_ch      (r_ch),
      .fresh     (fresh),
      .bd        (glb.bd),
      .conn      (glb.conn),
      .reg_re    (reg_re),
      .reg_raddr (reg_raddr),
      .reg_rdata (reg_rdata),
      .kon_ch    (kon_ch),
      .nts_ch    (nts_ch),
      .out       (out_p6),
      .last      (last),
      .wt        (wt)
  );

  opl3s_mix u_mix (
      .clk    (clk),
      .srst_n (ic_n),
      .ce     (ce),
      .ph     (ph),
      .st_m   (st_m),
      .op_out (out_p6),
      .last   (last),
      .wt     (wt),
      .valid  (sample_valid),
      .out    (sample)
  );

endmodule : opl3
