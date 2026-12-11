// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Seconds to HH:MM:SS, by long division: the paper method, in binary,
//   one bit per clock. Six divisions, one after the other, each through
//   the same 18-bit subtractor:
//
//     step  dividend              divisor  quotient    remainder
//     0     sec (64 bits)         86400    days        the time of day
//     1     the time of day        3600    hours       the rest
//     2     the rest                 60    minutes     seconds
//     3     hours                    10    h10         h1
//     4     minutes                  10    m10         m1
//     5     seconds                  10    s10         s1
//
//   One step, 64 clocks: the dividend shifts out of quo at the top, into
//   rem, one bit a clock. Each clock: does the divisor fit into rem? If
//   it does, take it away and shift a 1 into the quotient, else a 0.
//   After 64 clocks quo holds the quotient, rem the remainder. Every step
//   takes 64 clocks, short dividends too: 384 clocks, 3.6 us at 108 MHz,
//   for a job due once a second.
//==========================================================================

module sec_to_hms
  import clock_pkg::*;
(
    input  logic        clk,
    input  logic        srst_n,

    input  logic        start,   // one clock: convert sec
    input  logic [63:0] sec,
    output logic        done,    // one clock: hms and ss are ready
    output hms_t        hms,     // the time of day in digits
    output logic [ 5:0] ss       // its seconds in binary, 0..59
);

  localparam int RW = 17;  // rem < divisor <= 86400 < 2**17

  //--------------------------------------
  // The divisor of each step
  //--------------------------------------
  function automatic logic [RW-1:0] divisor(logic [2:0] step);
    unique case (step)
      3'd0:    return RW'(SEC_PER_DAY);
      3'd1:    return RW'(SEC_PER_HOUR);
      3'd2:    return RW'(SEC_PER_MIN);
      default: return RW'(10);
    endcase
  endfunction : divisor

  //--------------------------------------
  // One bit of long division
  //--------------------------------------
  logic          busy;
  logic [   2:0] step;
  logic [   5:0] cnt;  // the bit: 0..63
  logic [  63:0] quo;  // the dividend shifts out at the top, the quotient in at the bottom
  logic [RW-1:0] rem;
  logic [  RW:0] trial;  // rem and the next dividend bit
  logic          fits;  // the divisor fits into trial
  logic [  63:0] quo_n;  // after this clock
  logic [RW-1:0] rem_n;
  logic [RW-1:0] dvs;

  assign dvs   = divisor(step);
  assign trial = {rem, quo[63]};
  assign fits  = (trial >= {1'b0, dvs});
  assign rem_n = fits ? RW'(trial - {1'b0, dvs}) : trial[RW-1:0];
  assign quo_n = {quo[62:0], fits};

  //--------------------------------------
  // The steps
  //--------------------------------------
  logic [4:0] hh;  // the hours and minutes, binary, from steps 1 and 2
  logic [5:0] mm;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      busy <= 1'b0;
      step <= '0;
      cnt  <= '0;
      quo  <= '0;
      rem  <= '0;
      hh   <= '0;
      mm   <= '0;
      ss   <= '0;
      hms  <= '0;
      done <= 1'b0;
    end
    else begin
      done <= 1'b0;
      if (busy == 1'b0) begin
        if (start == 1'b1) begin
          busy <= 1'b1;
          step <= '0;
          cnt  <= '0;
          quo  <= sec;
          rem  <= '0;
        end
      end
      else if (cnt != 6'd63) begin
        cnt <= cnt + 1'b1;
        quo <= quo_n;
        rem <= rem_n;
      end
      else begin  // the last bit: quo_n, rem_n are the step's answer
        cnt  <= '0;
        step <= step + 1'b1;
        rem  <= '0;
        unique case (step)
          3'd0: begin  // the days go; the time of day is next
            quo <= 64'(rem_n);
          end
          3'd1: begin
            hh  <= quo_n[4:0];
            quo <= 64'(rem_n);
          end
          3'd2: begin
            mm  <= quo_n[5:0];
            ss  <= rem_n[5:0];
            quo <= 64'(hh);
          end
          3'd3: begin
            hms.h10 <= quo_n[3:0];
            hms.h1  <= rem_n[3:0];
            quo     <= 64'(mm);
          end
          3'd4: begin
            hms.m10 <= quo_n[3:0];
            hms.m1  <= rem_n[3:0];
            quo     <= 64'(ss);
          end
          default: begin  // 5: the last
            hms.s10 <= quo_n[3:0];
            hms.s1  <= rem_n[3:0];
            busy    <= 1'b0;
            done    <= 1'b1;
          end
        endcase
      end
    end
  end

endmodule : sec_to_hms

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: wall clock: the RTC's time in big digits on HDMI
// -----------------------------------------------------------------------------
