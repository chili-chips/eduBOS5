// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The RTC's reader (no CPU): a hardware FSM that plays the CPU's part
//   for the RTC of the RTC lab, 01 (2.rtl/1.lib/rtc.sv), through the same CSR
//   ports a CPU would drive. On the system clock (108 MHz).
//
//     S_LOAD      after reset: set the RTC to START_SEC, START_NSEC
//     S_WAIT      wait for the poll tick (every POLL_CLKS clocks: 1 ms)
//     S_READ      read nsec first: the RTC copies its seconds of this
//                 same clock into sec_lo, sec_hi (no torn read)
//     S_READ_SEC  read sec_lo, sec_hi
//     S_CHECK     a button press waiting? S_SET. A new second? S_CONV.
//                 Else back to S_WAIT
//     S_SET       load the time read + 1 hour or + 1 minute, all at once
//     S_CONV      start sec_to_hms (conv_start, one clock) and wait for it
//     S_SEND      hand the digits to the pixel clock (hms_sync) and wait
//                 until it is free
//
//   A press is like turning a clock's hands: + 1 minute at 59 also moves
//   the hour on. The load takes the nsec of the read, so the press costs
//   the clock the 4 clocks from the read to the load (37 ns).
//==========================================================================

module clock_reader
  import csr_pkg::*;
  import clock_pkg::*;
#(
    parameter int          POLL_CLKS  = 108_000,  // clocks between two reads: 1 ms at 108 MHz
    parameter logic [63:0] START_SEC  = '0,       // the time at power-up: 00:00:00
    parameter logic [29:0] START_NSEC = '0
) (
    input  logic                 clk,
    input  logic                 srst_n,

    input  logic                 add_hour,    // one clock per press
    input  logic                 add_min,

    // the RTC, through its CSR ports
    output csr__out_t            to_rtc,      // the RTC's from_csr: only the rtc fields
    input  csr__rtc__in_t        from_rtc,    // the RTC's to_csr

    // the conversion to digits, and the hand-over to the pixel clock
    output logic                 conv_start,
    output logic          [63:0] conv_sec,
    input  logic                 conv_done,
    output logic                 send,
    input  logic                 send_busy
);

  localparam int PW = $clog2(POLL_CLKS);

  typedef enum logic [2:0] {
    S_LOAD     = 3'd0,
    S_WAIT     = 3'd1,
    S_READ     = 3'd2,
    S_READ_SEC = 3'd3,
    S_CHECK    = 3'd4,
    S_SET      = 3'd5,
    S_CONV     = 3'd6,
    S_SEND     = 3'd7
  } state_e;

  //--------------------------------------
  // The poll tick: one clock every POLL_CLKS clocks
  //--------------------------------------
  logic [PW-1:0] poll_cnt;
  logic          tick;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      poll_cnt <= '0;
      tick     <= 1'b0;
    end
    else begin
      tick <= (poll_cnt == PW'(POLL_CLKS - 1));
      if (poll_cnt == PW'(POLL_CLKS - 1)) begin
        poll_cnt <= '0;
      end
      else begin
        poll_cnt <= poll_cnt + 1'b1;
      end
    end
  end

  //--------------------------------------
  // The FSM
  //--------------------------------------
  state_e        state;
  logic   [29:0] nsec_q;  // the time read
  logic   [63:0] sec_q;
  logic   [63:0] shown;  // the second last sent to the screen
  logic          shown_ok;  // 0: none sent yet
  logic          hour_pend;  // a press waits for S_CHECK
  logic          min_pend;
  logic   [63:0] set_sec;  // what S_LOAD and S_SET load
  logic   [29:0] set_nsec;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state      <= S_LOAD;
      nsec_q     <= '0;
      sec_q      <= '0;
      shown      <= '0;
      shown_ok   <= 1'b0;
      hour_pend  <= 1'b0;
      min_pend   <= 1'b0;
      set_sec    <= START_SEC;
      set_nsec   <= START_NSEC;
      conv_start <= 1'b0;
    end
    else begin
      conv_start <= 1'b0;
      // a press waits here until S_CHECK takes it; a new press wins
      if (add_hour == 1'b1) begin
        hour_pend <= 1'b1;
      end
      else if ((state == S_CHECK) && (hour_pend == 1'b1)) begin
        hour_pend <= 1'b0;
      end
      if (add_min == 1'b1) begin
        min_pend <= 1'b1;
      end
      else if ((state == S_CHECK) && (hour_pend == 1'b0) && (min_pend == 1'b1)) begin
        min_pend <= 1'b0;
      end

      unique case (state)
        S_LOAD: begin
          state <= S_WAIT;
        end

        S_WAIT: begin
          if (tick == 1'b1) begin
            state <= S_READ;
          end
        end

        S_READ: begin  // nsec now; the RTC latches its seconds at this edge
          nsec_q <= from_rtc.nsec.nsec.next;
          state  <= S_READ_SEC;
        end

        S_READ_SEC: begin  // the seconds of the same clock as nsec_q
          sec_q <= {from_rtc.sec_hi.sec.next, from_rtc.sec_lo.sec.next};
          state <= S_CHECK;
        end

        S_CHECK: begin
          if (hour_pend == 1'b1) begin
            set_sec  <= sec_q + 64'(SEC_PER_HOUR);
            set_nsec <= nsec_q;
            state    <= S_SET;
          end
          else if (min_pend == 1'b1) begin
            set_sec  <= sec_q + 64'(SEC_PER_MIN);
            set_nsec <= nsec_q;
            state    <= S_SET;
          end
          else if ((shown_ok == 1'b0) || (sec_q != shown)) begin
            shown      <= sec_q;
            shown_ok   <= 1'b1;
            conv_start <= 1'b1;  // a flop: the 64-bit compare stays in this clock
            state      <= S_CONV;
          end
          else begin
            state <= S_WAIT;
          end
        end

        S_SET: begin  // the next read shows the new time
          state <= S_WAIT;
        end

        S_CONV: begin
          if (conv_done == 1'b1) begin
            state <= S_SEND;
          end
        end

        S_SEND: begin
          if (send_busy == 1'b0) begin
            state <= S_WAIT;
          end
        end

        default: begin
          state <= S_LOAD;
        end
      endcase
    end
  end

  //--------------------------------------
  // The outputs: what each state does
  //--------------------------------------
  assign conv_sec = sec_q;
  assign send     = (state == S_SEND) & ~send_busy;

  always_comb begin
    to_rtc                          = '0;
    to_rtc.rtc.nsec.nsec.swacc      = (state == S_READ);  // read nsec: latch the seconds
    to_rtc.rtc.set_sec_lo.sec.value = set_sec[31:0];
    to_rtc.rtc.set_sec_hi.sec.value = set_sec[63:32];
    to_rtc.rtc.set_nsec.nsec.value  = set_nsec;
    to_rtc.rtc.ctrl.load.value      = (state == S_LOAD) | (state == S_SET);  // all at once
  end

endmodule : clock_reader

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: wall clock: the RTC's time in big digits on HDMI
// -----------------------------------------------------------------------------
