// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 11: the mix, on one adder. Part 7 added an operator to
//   the four outputs at once, with four adders. Here the four sums turn in
//   a ring of flops past one adder, an output a step:
//
//     step 0: A    step 1: B    step 2: C    step 3: D
//
//   After the slot's 4 steps the ring is back where it was. Slot 35 sends
//   each sum, clamped to 16 bits, to its output, and clears it.
//
//   Two stages, a step apart, so each path is one step at 108 MHz:
//     T  the term: the output or the last, once or twice, into a flop
//     S  the sum into the ring; a sum is clamped a step later, from a flop
//
//   As in part 7: an operator counts 0, 1 or 2 times (opl3s_op's weights);
//   the chip takes B and D after slot 14, A and C after slot 32, so the
//   slots after those count on that side with their output of the sample
//   before (last, the weights' late). Nuked-OPL3's
//   OPL_QUIRK_CHANNELSAMPLEDELAY.
//
//   Derived from opl3_fpga's channels.sv (Greg Taylor), by way of part 7's
//   opl3_mix.sv.
//==========================================================================

module opl3s_mix
  import opl3_regs_pkg::*;
  import opl3_pkg::*;
(
    input  logic      clk,     //i
    input  logic      srst_n,  //i
    input  logic      ce,      //i clock enable
    input  step_t     ph,      //i the slot's step: the output it adds to
    input  stage_t    st_m,    //i the operator in the mix
    input  wave_t     op_out,  //i its output
    input  wave_t     last,    //i its output a sample ago
    input  mix_wt_t   wt,      //i how it counts
    output logic      valid,   //o a new sample
    output opl3_out_t out      //o A, B, C, D
);

  localparam int SUM_W = SAMPLE_W + 4;  // 36 outputs, each at most 2 x 4095

  typedef logic signed [SUM_W-1:0] acc_t;

  // Part 7's names, for the chip bench (tb_opl3_chip): it reads each
  // operator's output, out_p6, while en6 is high
  logic  en6;
  slot_t slot6;

  assign en6   = st_m.en;
  assign slot6 = op_slot(st_m.op);

  //--------------------------------------
  // T: this step's term, into a flop. The output, or the last, by side;
  // once or twice
  //--------------------------------------
  logic  late;
  logic  on;
  wave_t v;
  acc_t  term_q;  // the term, a step later
  logic  en_q;  // a term is in term_q
  step_t ph_q;  // its step
  logic  done_q;  // it is slot 35's

  assign late = |(wt.late & ph);
  assign on   = |(wt.on & ph);
  assign v    = (late == 1'b1) ? last : op_out;

  always_ff @(negedge srst_n or posedge clk) begin : _term
    if (srst_n == 1'b0) begin
      term_q <= '0;
      en_q   <= 1'b0;
      ph_q   <= '0;
      done_q <= 1'b0;
    end
    else if (ce == 1'b1) begin
      term_q <= (on == 1'b0) ? '0 : (wt.twice == 1'b1) ? acc_t'(v) <<< 1 : acc_t'(v);
      en_q   <= en6;
      ph_q   <= ph;
      done_q <= en6 & (slot6 == slot_t'(SLOTS - 1));
    end
  end : _term

  //--------------------------------------
  // S: the ring, a step a turn. Slot 35 sends the sums out and clears
  // them. Each is clamped from a flop, a step later: D's in the tail
  //--------------------------------------
  acc_t [OUTS-1:0] ring;  // ring[0]: this step's output
  acc_t            sum;
  acc_t            sum_q;  // the last step's sum
  logic            tail;  // the step after slot 35's

  assign sum = ring[0] + term_q;

  function automatic sample_t clamp(input acc_t s);
    if (s > acc_t'(32767)) begin
      return 16'sh7fff;
    end
    if (s < -acc_t'(32768)) begin
      return 16'sh8000;
    end
    return sample_t'(s);
  endfunction

  always_ff @(negedge srst_n or posedge clk) begin : _ring
    if (srst_n == 1'b0) begin
      ring  <= '0;
      sum_q <= '0;
      out   <= '0;
      tail  <= 1'b0;
      valid <= 1'b0;
    end
    else if (ce == 1'b1) begin
      tail  <= done_q & ph_q[OUTS-1];
      valid <= tail;
      if (en_q == 1'b1) begin
        ring  <= {(done_q == 1'b1) ? '0 : sum, ring[OUTS-1:1]};
        sum_q <= sum;
      end
      for (int i = 1; i < OUTS; i++) begin
        if ((done_q & ph_q[i]) == 1'b1) begin
          out[i-1] <= clamp(sum_q);
        end
      end
      if (tail == 1'b1) begin
        out[OUTS-1] <= clamp(sum_q);
      end
    end
  end : _ring

endmodule : opl3s_mix
