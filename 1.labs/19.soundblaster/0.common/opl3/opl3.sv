// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, parts 7 and 8: the OPL3 chip, all ours, on one clock. Derived
//   from opl3_fpga's opl3.sv, channels.sv and control_operators.sv (Greg
//   Taylor). From 0.common/opl3:
//
//     host bus -> opl3_host_if -> opl3_regs -> glb, ch_out
//                                 opl3_op_regs -> regs, by slot
//     opl3_strobes -> sample_en -> timers -> status, irq_n
//                  -> slot_en, slot: 36 slots, 2 clocks each
//     slot -> op -> opl3_op_regs -> opl3_operator -> opl3_mix -> A, B, C, D
//
//   A sample: sample_en; a clock later the 36 slots, in 72 clocks; the
//   last operator's output 6 clocks after its p0; valid and the four
//   outputs a clock after that. Then the chip waits for the next sample_en.
//
//   The clock enable: every flop and RAM write of the chip waits for ce.
//   Part 7 ties it to 1, one step a clock at 35 MHz. In eduSOC (part 8) it
//   comes every 4th clock of 108 MHz, and SAMPLE_CLKS counts those steps.
//   So each path inside the chip has 4 clocks: a multicycle path.
//==========================================================================

module opl3
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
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

  //--------------------------------------
  // The time base: a sample, and its 36 slots back to back
  //--------------------------------------
  logic  sample_en;
  logic  slot_en;
  slot_t slot;

  opl3_strobes #(
      .SAMPLE_CLKS (SAMPLE_CLKS),
      .SLOT_CLKS   (2)
  ) u_strobes (
      .clk       (clk),
      .srst_n    (ic_n),
      .ce        (ce),
      .sample_en (sample_en),
      .slot_en   (slot_en),
      .slot      (slot)
  );

  //--------------------------------------
  // The host bus, the registers, the timers
  //--------------------------------------
  opl3_reg_wr_t                           reg_wr;
  glb_regs_t                              glb;
  logic                                   irq_rst;
  ch_out_t      [BANKS-1:0][CHANNELS-1:0] ch_out;
  status_t                                status;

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
      .ch_out  (ch_out),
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
  // The slot's registers, its operator, the mix
  //--------------------------------------
  op_id_t   op;
  logic     op_en;
  op_regs_t regs;
  logic     op_nts;
  wave_t    out_p6;

  // The slot's operator, registered: slot_op() is off the path to the
  // note's RAM. The sweep runs a clock behind the slot counter
  always_ff @(negedge ic_n or posedge clk) begin : _op
    if (ic_n == 1'b0) begin
      op    <= '0;
      op_en <= 1'b0;
    end
    else if (ce == 1'b1) begin
      op    <= slot_op(slot);
      op_en <= slot_en;
    end
  end : _op

  opl3_op_regs u_op_regs (
      .clk    (clk),
      .srst_n (ic_n),
      .ce     (ce),
      .reg_wr (reg_wr),
      .newm   (glb.newm),
      .nts    (glb.nts),
      .conn   (glb.conn),
      .ch_out (ch_out),
      .op     (op),
      .regs   (regs),
      .op_nts (op_nts)
  );

  opl3_operator u_operator (
      .clk    (clk),
      .srst_n (ic_n),
      .ce     (ce),
      .op_en  (op_en),
      .op     (op),
      .regs   (regs),
      .nts    (op_nts),
      .bd     (glb.bd),
      .conn   (glb.conn),
      .out_p6 (out_p6)
  );

  opl3_mix u_mix (
      .clk    (clk),
      .srst_n (ic_n),
      .ce     (ce),
      .op_en  (op_en),
      .op     (op),
      .out_p6 (out_p6),
      .ch_out (ch_out),
      .conn   (glb.conn),
      .ryt    (glb.bd.ryt),
      .valid  (sample_valid),
      .out    (sample)
  );

endmodule : opl3
