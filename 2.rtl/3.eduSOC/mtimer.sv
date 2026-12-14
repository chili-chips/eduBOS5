// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The RISC-V machine timer (eduSOC_top's PLUS_RTOS): mtime and mtimecmp,
//   64 bits each, and the timer interrupt, mtime >= mtimecmp, the core's
//   irq_timer. What FreeRTOS's RISC-V port needs for its tick, no more.
//
//   mtime counts microseconds (tick_1us), not clocks: the rate the firmware
//   sees stays 1 MHz whatever the clock (108 MHz with Gowin EDA, less with
//   Apicula), 2**64 us never wrap, and mtime changes once in CLK_MHZ
//   clocks. It is read only: FreeRTOS never writes it. mtimecmp is in the
//   CSR (csr.mtimer), all ones at reset: no interrupt until the firmware
//   sets it.
//
//   For 108 MHz, nothing 64 bits wide happens in one clock:
//    - mtime counts in two 32-bit halves: lo + 1 each microsecond, hi + 1
//      when lo is all ones, found by a 32-input AND, not by lo's carry. Two
//      32-bit incrementers side by side, no 64-bit carry chain
//    - the compare takes two clocks: first each half, a 32-bit compare into
//      a flop (halves), then the 64-bit answer from those three flops
//   So irq_timer follows a change of mtime or mtimecmp 2 clocks later (and
//   the core registers it once more, in mip). A handler's last write to
//   mtimecmp is many clocks before its mret: the request is low by then.
//==========================================================================

module mtimer
  import csr_pkg::*;
(
    input  logic             arst_n,
    input  logic             clk,
    input  logic             tick_1us,  // high one clock in each microsecond

    input  csr__out_t        from_csr,
    output csr__mtimer__in_t to_csr,

    output logic             irq_timer  // mtime >= mtimecmp, from a flop: to the core
);

  // a 64-bit time on a 32-bit bus: two registers each
  typedef struct packed {
    logic [31:0] hi;  // [63:32]
    logic [31:0] lo;  // [31:0]
  } time64_t;

  // the compare's first clock: each half on its own
  typedef struct packed {
    logic hi_above;    // [2]   mtime.hi >  mtimecmp.hi
    logic hi_equal;    // [1]   mtime.hi == mtimecmp.hi
    logic lo_reached;  // [0]   mtime.lo >= mtimecmp.lo
  } halves_cmp_t;

  time64_t     mtime;
  time64_t     mtimecmp;
  halves_cmp_t halves;

  assign mtimecmp = '{
          hi: from_csr.mtimer.mtimecmp_hi.cmp.value,
          lo: from_csr.mtimer.mtimecmp_lo.cmp.value
      };

  //--------------------------------------------------------
  // mtime: microseconds since reset
  //--------------------------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _mtime
    if (arst_n == 1'b0) begin
      mtime <= '0;
    end
    else if (tick_1us == 1'b1) begin
      mtime.lo <= mtime.lo + 32'd1;
      if (mtime.lo == '1) begin
        mtime.hi <= mtime.hi + 32'd1;
      end
    end
  end : _mtime

  //--------------------------------------------------------
  // the interrupt: mtime >= mtimecmp, in two clocks
  //--------------------------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _compare
    if (arst_n == 1'b0) begin
      halves    <= '0;
      irq_timer <= 1'b0;
    end
    else begin
      halves.hi_above   <= (mtime.hi > mtimecmp.hi);
      halves.hi_equal   <= (mtime.hi == mtimecmp.hi);
      halves.lo_reached <= (mtime.lo >= mtimecmp.lo);

      irq_timer         <= halves.hi_above | (halves.hi_equal & halves.lo_reached);
    end
  end : _compare

  assign to_csr.mtime_lo.count.next = mtime.lo;
  assign to_csr.mtime_hi.count.next = mtime.hi;

endmodule : mtimer

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
