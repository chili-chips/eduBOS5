// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Simulation-only view of the RTC (2.rtl/1.lib/rtc.sv) for WaveCrux: its
// CSR fields and its inner counters under short names, one signal each, in
// the order of lab 1 (1.labs/01.poor-student-RTC): the counters and their
// carries, the read that latches the seconds, the load that sets them all.
//
// The RTC bench (5.sim/3.blocks/tb_rtc.sv, WAVES=1: WAVES=1 bash
// 1.labs/01.poor-student-RTC/2.sim/run-sim.sh, or make rtc-waves in 5.sim)
// connects it (rtc_view) and dumps it to tb_rtc.fst.
//==========================================================================

module rtc_view (
    input logic        clk,
    input logic [ 6:0] frac,        // the leftover, in 1/108 ns
    input logic        frac_carry,  // frac passes 108: nsec takes 10 ns, not 9
    input logic [29:0] nsec,        // csr.rtc.nsec
    input logic        ns_carry,    // nsec passes 1 s: sec takes 1
    input logic [63:0] sec,         // the seconds, inside the RTC
    input logic        nsec_read,   // a read of csr.rtc.nsec (swacc)
    input logic [31:0] sec_lo,      // csr.rtc.sec_lo: the seconds of the last nsec read
    input logic [31:0] sec_hi,      // csr.rtc.sec_hi
    input logic        load,        // csr.rtc.ctrl.load: a clock long
    input logic [29:0] set_nsec,    // csr.rtc.set_*: what the load takes
    input logic [31:0] set_sec_lo,
    input logic [31:0] set_sec_hi
);

  logic        rtc_clk;
  logic [ 6:0] rtc_frac;
  logic        rtc_frac_carry;
  logic [29:0] rtc_nsec;
  logic        rtc_ns_carry;
  logic [63:0] rtc_sec;
  logic        rtc_nsec_read;
  logic [31:0] rtc_sec_lo;
  logic [31:0] rtc_sec_hi;
  logic        rtc_load;
  logic [29:0] rtc_set_nsec;
  logic [31:0] rtc_set_sec_lo;
  logic [31:0] rtc_set_sec_hi;

  assign rtc_clk        = clk;
  assign rtc_frac       = frac;
  assign rtc_frac_carry = frac_carry;
  assign rtc_nsec       = nsec;
  assign rtc_ns_carry   = ns_carry;
  assign rtc_sec        = sec;
  assign rtc_nsec_read  = nsec_read;
  assign rtc_sec_lo     = sec_lo;
  assign rtc_sec_hi     = sec_hi;
  assign rtc_load       = load;
  assign rtc_set_nsec   = set_nsec;
  assign rtc_set_sec_lo = set_sec_lo;
  assign rtc_set_sec_hi = set_sec_hi;

endmodule : rtc_view

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
