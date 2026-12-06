// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Real-time clock: 64-bit seconds and nanoseconds, counting on the system
//   clock (CLK_MHZ of soc_pkg). Exact for a whole number of MHz: each clock
//   adds 1000 / CLK_MHZ ns, and the 1000 % CLK_MHZ ns left over in a
//   microsecond are spread over it (at 108 MHz: 9 ns a clock, 10 ns in 28
//   clocks of 108). 0 at reset; csr.rtc.ctrl.load sets it from csr.rtc.set_*.
//   Its accuracy is the board oscillator's.
//
//   An atomic read: reading csr.rtc.nsec latches the seconds of the same
//   clock into csr.rtc.sec_lo and sec_hi, which the firmware reads after.
//==========================================================================

module rtc
  import csr_pkg::*;
  import soc_pkg::*;
(
    input  logic          arst_n,
    input  logic          clk,

    input  csr__out_t     from_csr,
    output csr__rtc__in_t to_csr
);

  localparam int          NS_STEP  = 1000 / CLK_MHZ;     // whole ns a clock
  localparam int          NS_FRAC  = 1000 % CLK_MHZ;     // ns left over in a microsecond
  localparam int          FW       = $clog2(CLK_MHZ);
  localparam int          FW1      = FW + 1;
  localparam logic [29:0] NS_PER_S = 30'd1_000_000_000;

  logic [  63:0] sec;
  logic [  29:0] nsec;
  logic [FW-1:0] frac;  // the leftover, in 1/CLK_MHZ ns
  logic [  63:0] sec_rd;  // sec at the last read of csr.rtc.nsec

  logic [  FW:0] frac_sum;
  logic          frac_carry;
  logic [  30:0] ns_sum;
  logic          ns_carry;

  assign frac_sum   = FW1'(frac) + FW1'(NS_FRAC);
  assign frac_carry = (frac_sum >= FW1'(CLK_MHZ));
  assign ns_sum     = 31'(nsec) + 31'(NS_STEP) + 31'(frac_carry);
  assign ns_carry   = (ns_sum >= 31'(NS_PER_S));

  always_ff @(negedge arst_n or posedge clk) begin
    if (arst_n == 1'b0) begin
      sec    <= '0;
      nsec   <= '0;
      frac   <= '0;
      sec_rd <= '0;
    end
    else begin
      if (from_csr.rtc.ctrl.load.value == 1'b1) begin
        sec  <= {from_csr.rtc.set_sec_hi.sec.value, from_csr.rtc.set_sec_lo.sec.value};
        nsec <= from_csr.rtc.set_nsec.nsec.value;
        frac <= '0;
      end
      else begin
        frac <= frac_carry ? FW'(frac_sum - FW1'(CLK_MHZ)) : frac_sum[FW-1:0];
        nsec <= ns_carry ? 30'(ns_sum - 31'(NS_PER_S)) : ns_sum[29:0];
        sec  <= sec + 64'(ns_carry);
      end

      if (from_csr.rtc.nsec.nsec.swacc == 1'b1) begin
        sec_rd <= sec;
      end
    end
  end

  assign to_csr.nsec.nsec.next  = nsec;
  assign to_csr.sec_lo.sec.next = sec_rd[31:0];
  assign to_csr.sec_hi.sec.next = sec_rd[63:32];

endmodule : rtc

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
