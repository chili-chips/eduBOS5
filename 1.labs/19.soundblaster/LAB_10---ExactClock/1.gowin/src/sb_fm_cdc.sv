// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 10: the OPL3 on its own clock, behind the card's ports on
//   108 MHz. Part 8's sb_fm as it is, and what crosses to it and back:
//
//     clk, 108 MHz                         clk_opl, 28.63636 MHz
//     wr, port, data --> async_fifo --> one at a time --> sb_fm: the OPL3
//     a, b, tick     <-- async_fifo <-- each sample  <----'
//     status         <-- 2 flops    <-- the timers' two flags
//
//   - The chip steps every 2nd clock, 14.31818 MHz, the YMF262's own.
//     288 steps a sample: 49 715.9 Hz
//   - A write is posted: the CPU goes on while it waits in the FIFO for
//     the chip's window. full: no room, the card holds the CPU
//   - pending: a write is not in the chip yet. A read of the status waits
//     for it, so the CPU reads what its last write did. A write leaves the
//     FIFO two clocks after the chip has taken it: its effect on the flags
//     always arrives first
//   - tick: a sample came. The mixer and the synth run on it, so the
//     audio clock sets the pace of the whole sound path
//   - While arst_n is 0 (no clock, or a wrong one) writes are dropped,
//     full and pending are 0, and no tick comes
//==========================================================================

module sb_fm_cdc #(
    parameter int SAMPLE_CLKS = 288,  // steps a sample

    // steps after a sample: a data write may start. Part 11's chip sweeps
    // 153 steps: 288 - 153 - 124 leaves 11 to the next sweep, as part 8
    parameter int WINDOW = 124
) (
    // the card's side
    input  logic               arst_n,      //i opl_clk_mon's fm_arst_n
    input  logic               clk,         //i
    input  logic               wr,          //i one clock: a CPU write
    input  logic        [ 1:0] port,        //i A1: the bank, A0: the data
    input  logic        [ 7:0] wr_data,     //i
    output logic               full,        //o
    output logic               pending,     //o
    output logic        [ 7:0] status,      //o the YMF262's status
    output logic signed [15:0] a,           //o the left output
    output logic signed [15:0] b,           //o the right output
    output logic               tick,        //o one clock: a, b are new

    // the audio side
    input  logic               opl_arst_n,  //i
    input  logic               clk_opl      //i
);

  //--------------------------------------
  // The writes, over
  //--------------------------------------
  typedef struct packed {
    logic [1:0] port;  // [9:8]
    logic [7:0] data;  // [7:0]
  } fm_wr_t;

  fm_wr_t w;
  logic drained, w_empty, w_take;

  async_fifo #(
      .DW ($bits(fm_wr_t)),
      .AW (4)
  ) u_wr_fifo (
      .wr_arst_n (arst_n),
      .wr_clk    (clk),
      .wr        (wr),
      .din       ({port, wr_data}),
      .full      (full),
      .drained   (drained),
      .rd_arst_n (opl_arst_n),
      .rd_clk    (clk_opl),
      .rd        (w_take),
      .dout      (w),
      .empty     (w_empty)
  );

  assign pending = ~drained;

  //--------------------------------------
  // The chip, a write at a time
  //--------------------------------------
  logic fm_wr, fm_busy, fresh;
  logic [2:0] busy_d;  // fm_busy, the last three clocks
  logic [1:0] fm_flags;  // the status: FT1, FT2
  logic [5:0] NC_fm_status;  // its IRQ bit is made below, the rest is 0
  logic signed [15:0] fm_a, fm_b;

  assign fm_wr  = ~w_empty & ~fm_busy & (busy_d == '0);
  assign w_take = (busy_d == 3'b100) & ~fm_busy;

  sb_fm #(
      .SAMPLE_CLKS (SAMPLE_CLKS),
      .WINDOW      (WINDOW),
      .CE_DIV      (2)
  ) u_fm (
      .arst_n  (opl_arst_n),
      .clk     (clk_opl),
      .wr      (fm_wr),
      .port    (w.port),
      .wr_data (w.data),
      .busy    (fm_busy),
      .status  ({NC_fm_status[5], fm_flags, NC_fm_status[4:0]}),
      .a       (fm_a),
      .b       (fm_b),
      .fresh   (fresh)
  );

  // The timers' flags, from flops, since logic would glitch into the
  // synchronizer. Between writes only: the chip's status bus shows them then
  logic [1:0] flags;

  always_ff @(negedge opl_arst_n or posedge clk_opl) begin : _opl
    if (opl_arst_n == 1'b0) begin
      busy_d <= '0;
      flags  <= '0;
    end
    else begin
      busy_d <= {busy_d[1:0], fm_busy};
      if (fm_busy == 1'b0) begin
        flags <= fm_flags;
      end
    end
  end : _opl

  //--------------------------------------
  // The samples, back
  //--------------------------------------
  logic        s_empty;
  logic [31:0] s;

  logic  s_rd;
  assign s_rd = ~s_empty;

  async_fifo #(
      .DW (32),
      .AW (2)
  ) u_sample_fifo (
      .wr_arst_n (opl_arst_n),
      .wr_clk    (clk_opl),
      .wr        (fresh),
      .din       ({fm_a, fm_b}),
      .full      (  /*LINT:OK*/),  // one a sample: taken long before the next
      .drained   (  /*LINT:OK*/),
      .rd_arst_n (arst_n),
      .rd_clk    (clk),
      .rd        (s_rd),
      .dout      (s),
      .empty     (s_empty)
  );

  logic [1:0] flags_s1, flags_s2;

  always_ff @(negedge arst_n or posedge clk) begin : _card
    if (arst_n == 1'b0) begin
      flags_s1 <= '0;
      flags_s2 <= '0;
      a        <= '0;
      b        <= '0;
      tick     <= 1'b0;
    end
    else begin
      flags_s1 <= flags;
      flags_s2 <= flags_s1;
      tick     <= ~s_empty;
      if (s_empty == 1'b0) begin
        {a, b} <= s;
      end
    end
  end : _card

  // bit 7, the IRQ, is the two flags' or: made here, it always fits them
  assign status = {|flags_s2, flags_s2, 5'b00000};

endmodule : sb_fm_cdc

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
