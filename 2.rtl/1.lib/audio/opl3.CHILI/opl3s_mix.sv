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
//   As in part 7: an operator counts 0, 1 or 2 times (opl3s_op's weights);
//   the chip takes B and D after slot 14, A and C after slot 32, so the
//   slots after those count on that side with their output of the sample
//   before (last). Nuked-OPL3's OPL_QUIRK_CHANNELSAMPLEDELAY.
//
//   Derived from opl3_fpga's channels.sv (Greg Taylor), by way of part 7's
//   opl3_mix.sv.
//==========================================================================

module opl3s_mix
  import opl3_regs_pkg::*;
  import opl3s_pkg::*;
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

  localparam int    SUM_W        = SAMPLE_W + 4;  // 36 outputs, each at most 2 x 4095

  localparam slot_t SLOT_BD_LAST = slot_t'(14);
  localparam slot_t SLOT_AC_LAST = slot_t'(32);

  typedef logic signed [SUM_W-1:0] acc_t;

  // Part 7's names, for the chip bench (tb_opl3_chip): it reads each
  // operator's output, out_p6, while en6 is high
  logic  en6;
  slot_t slot6;

  assign en6   = st_m.en;
  assign slot6 = op_slot(st_m.op);

  //--------------------------------------
  // This step's term: the output, or the last, by side; once or twice
  //--------------------------------------
  logic             right;  // B, D
  logic             late;
  logic             on;
  wave_t            v;
  acc_t             add;
  acc_t             sum;
  acc_t  [OUTS-1:0] ring;  // ring[0]: this step's output
  logic             done;  // slot 35 is in

  assign right = ph[OUT_B] | ph[OUT_D];
  assign late  = (right == 1'b1) ? (slot6 > SLOT_BD_LAST) : (slot6 > SLOT_AC_LAST);
  assign on    = |(wt.on & ph);
  assign v     = (late == 1'b1) ? last : op_out;
  assign add   = (on == 1'b0) ? '0 : (wt.twice == 1'b1) ? acc_t'(v) <<< 1 : acc_t'(v);
  assign sum   = ring[0] + add;
  assign done  = en6 & (st_m.op == OP_LAST);

  function automatic sample_t clamp(input acc_t s);
    if (s > acc_t'(32767)) begin
      return 16'sh7fff;
    end
    if (s < -acc_t'(32768)) begin
      return 16'sh8000;
    end
    return sample_t'(s);
  endfunction

  //--------------------------------------
  // The ring: a step a turn. Slot 35 sends the sums out and clears them
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _ring
    if (srst_n == 1'b0) begin
      ring  <= '0;
      out   <= '0;
      valid <= 1'b0;
    end
    else if (ce == 1'b1) begin
      valid <= done & ph[OUTS-1];
      if (en6 == 1'b1) begin
        ring <= {(done == 1'b1) ? '0 : sum, ring[OUTS-1:1]};
        for (int i = 0; i < OUTS; i++) begin
          if ((done & ph[i]) == 1'b1) begin
            out[i] <= clamp(sum);
          end
        end
      end
    end
  end : _ring

endmodule : opl3s_mix
