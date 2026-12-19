// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 5: the OPL3 chip, on one clock. Derived from opl3_fpga's
//   opl3.sv (Greg Taylor). Ours, from 0.common/opl3:
//
//     host bus -> opl3_host_if -> opl3_regs -> glb, ch_out -> channels
//                     ^                     -> timers -> status, irq_n
//     opl3_strobes -> sample_en -> channels, timers
//                  -> slot_en, slot: for the parts to come
//
//   channels and control_operators are upstream's, taking their registers
//   from opl3_regs. The operator below them takes its phase from
//   opl3_phase (part 3), its waveform and tables from opl3_wave (part 4),
//   its envelope from opl3_env (part 5); the rest of it is upstream's.
//==========================================================================

module opl3
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
#(
    parameter int SAMPLE_CLKS = CLK_DIV_COUNT  // clocks a sample: 704 at 35 MHz
) (
    input  logic                               clk,
    input  logic                               ic_n,          // reset, synchronous to clk

    // the YMF262's host bus
    input  logic                               cs_n,
    input  logic                               wr_n,
    input  logic        [                 1:0] address,
    input  logic        [                 7:0] din,
    output logic        [                 7:0] dout,
    output logic                               irq_n,

    output logic                               sample_valid,
    output logic signed [DAC_OUTPUT_WIDTH-1:0] sample_l,
    output logic signed [DAC_OUTPUT_WIDTH-1:0] sample_r,
    output logic        [                 3:0] led           // key-on, channels 0 to 3
);

  //--------------------------------------
  // Upstream's blocks take an active-high reset
  //--------------------------------------
  logic reset;

  reset_sync u_reset (
      .clk    (clk),
      .arst_n (ic_n),
      .reset  (reset)
  );

  //--------------------------------------
  // The time base
  //--------------------------------------
  logic sample_en;

  opl3_strobes #(
      .SAMPLE_CLKS (SAMPLE_CLKS)
  ) u_strobes (
      .clk       (clk),
      .srst_n    (ic_n),
      .ce        (1'b1),
      .sample_en (sample_en),
      .slot_en   (  /*LINT:OK*/),  // the operator slots: from part 3 on
      .slot      (  /*LINT:OK*/)
  );

  //--------------------------------------
  // The host bus, the registers, the timers
  //--------------------------------------
  opl3_reg_wr_t                            reg_wr;
  glb_regs_t                               glb;
  logic                                    irq_rst;
  ch_out_t      [BANKS-1:0][CHANNELS-1:0] ch_out;
  status_t                                 status;

  opl3_host_if u_host (
      .clk     (clk),
      .srst_n  (ic_n),
      .ce      (1'b1),
      .cs_n    (cs_n),
      .wr_n    (wr_n),
      .address (address),
      .din     (din),
      .dout    (dout),
      .status  (status),
      .reg_wr  (reg_wr)
  );

  opl3_regs u_regs (
      .clk     (clk),
      .srst_n  (ic_n),
      .ce      (1'b1),
      .reg_wr  (reg_wr),
      .glb     (glb),
      .irq_rst (irq_rst),
      .ch_out  (ch_out),
      .kon_led (led)
  );

  opl3_timers u_timers (
      .clk       (clk),
      .srst_n    (ic_n),
      .ce        (1'b1),
      .sample_en (sample_en),
      .regs      (glb.timer),
      .irq_rst   (irq_rst),
      .status    (status),
      .irq_n     (irq_n)
  );

  //--------------------------------------
  // The operators and the mix: upstream's
  //--------------------------------------
  channels u_channels (
      .clk           (clk),
      .reset         (reset),
      .opl3_reg_wr   (reg_wr),
      .glb           (glb),
      .ch_out        (ch_out),
      .sample_clk_en (sample_en),
      .sample_valid  (sample_valid),
      .sample_l      (sample_l),
      .sample_r      (sample_r)
  );

endmodule : opl3
