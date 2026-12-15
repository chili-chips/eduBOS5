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
//     S_CALC      PIPE_CHECK = 1 only (part 2): the time + 1 hour, + 1
//                 minute, and "a new second?", into flops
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
//
//   PIPE_CHECK (the lab's two parts, README):
//     0  part 1: S_CHECK adds and compares 64 bits, and chooses, in one
//        clock
//     1  part 2: a pipeline stage. S_CALC adds and compares, S_CHECK only
//        chooses. The load comes a clock later, so its nsec gets one
//        clock more (9 ns), with a carry into the seconds past 1 s: a
//        press still costs 4 clocks
//   SHIFT_BUG plants a bug of part 2, for the bench only (0: none):
//     1  the nsec not corrected: a press costs 5 clocks
//     2  the press flags read in S_CALC, but still cleared in S_CHECK:
//        a press that comes in the S_CALC clock is lost
//==========================================================================

module clock_reader
  import csr_pkg::*;
  import clock_pkg::*;
  import soc_pkg::*;
#(
    parameter int          POLL_CLKS  = 108_000,  // clocks between two reads: 1 ms at 108 MHz
    parameter logic [63:0] START_SEC  = '0,       // the time at power-up: 00:00:00
    parameter logic [29:0] START_NSEC = '0,
    parameter bit          PIPE_CHECK = 1'b0,     // 1: part 2, a pipeline stage before S_CHECK
    parameter int          SHIFT_BUG  = 0         // the bench: a planted bug of part 2 (1, 2)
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

  localparam int          PW       = $clog2(POLL_CLKS);
  localparam logic [29:0] NS_PER_S = 30'd1_000_000_000;
  // part 2: the nsec one clock on, as the RTC counts it (9 ns at 108 MHz)
  localparam logic [29:0] NS_FIX   = (SHIFT_BUG == 1) ? 30'd0 : 30'(1000 / CLK_MHZ);

  typedef enum logic [3:0] {
    S_LOAD     = 4'd0,
    S_WAIT     = 4'd1,
    S_READ     = 4'd2,
    S_READ_SEC = 4'd3,
    S_CHECK    = 4'd4,
    S_SET      = 4'd5,
    S_CONV     = 4'd6,
    S_SEND     = 4'd7,
    S_CALC     = 4'd8   // PIPE_CHECK = 1 only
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

  // what S_CHECK chooses from: part 1 computes it in S_CHECK, part 2 in S_CALC
  logic   [63:0] sum_hour;  // the time read + 1 hour, + 1 minute
  logic   [63:0] sum_min;
  logic          is_new;  // a second not shown yet
  logic   [29:0] load_nsec;  // the nsec to load
  logic          hour_go;  // S_CHECK takes the hour press, the minute press
  logic          min_go;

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
          state <= PIPE_CHECK ? S_CALC : S_CHECK;
        end

        S_CALC: begin  // part 2: g_pipe adds and compares in this clock
          state <= S_CHECK;
        end

        S_CHECK: begin
          if (hour_go == 1'b1) begin
            set_sec  <= sum_hour;
            set_nsec <= load_nsec;
            state    <= S_SET;
          end
          else if (min_go == 1'b1) begin
            set_sec  <= sum_min;
            set_nsec <= load_nsec;
            state    <= S_SET;
          end
          else if (is_new == 1'b1) begin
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
  // The adds and the compare: in S_CHECK (part 1), or a clock before, in
  // S_CALC (part 2)
  //--------------------------------------
  if (PIPE_CHECK) begin : g_pipe
    logic [11:0] inc_hour;  // the seconds to add: 3600 or 3601, 60 or 61
    logic [ 5:0] inc_min;
    logic [29:0] nsec_fix;  // nsec_q one clock on
    logic        take_hour;  // SHIFT_BUG 2: the press flags as S_CALC saw them
    logic        take_min;

    always_ff @(negedge srst_n or posedge clk) begin
      if (srst_n == 1'b0) begin
        inc_hour  <= '0;
        inc_min   <= '0;
        nsec_fix  <= '0;
        sum_hour  <= '0;
        sum_min   <= '0;
        is_new    <= 1'b0;
        take_hour <= 1'b0;
        take_min  <= 1'b0;
      end
      else begin
        // the load comes a clock later than in part 1: one clock more of
        // nsec, and past 1 s, a second more
        if (state == S_READ_SEC) begin
          if (nsec_q >= NS_PER_S - NS_FIX) begin
            nsec_fix <= nsec_q + NS_FIX - NS_PER_S;
            inc_hour <= 12'(SEC_PER_HOUR + 1);
            inc_min  <= 6'(SEC_PER_MIN + 1);
          end
          else begin
            nsec_fix <= nsec_q + NS_FIX;
            inc_hour <= 12'(SEC_PER_HOUR);
            inc_min  <= 6'(SEC_PER_MIN);
          end
        end
        if (state == S_CALC) begin
          sum_hour  <= sec_q + 64'(inc_hour);
          sum_min   <= sec_q + 64'(inc_min);
          is_new    <= ~shown_ok | (sec_q != shown);
          take_hour <= hour_pend;
          take_min  <= min_pend;
        end
      end
    end

    assign load_nsec = nsec_fix;
    // the press flags: read in S_CHECK, the clock that clears them
    assign hour_go   = (SHIFT_BUG == 2) ? take_hour : hour_pend;
    assign min_go    = (SHIFT_BUG == 2) ? take_min  : min_pend;
  end
  else begin : g_flat
    assign sum_hour  = sec_q + 64'(SEC_PER_HOUR);
    assign sum_min   = sec_q + 64'(SEC_PER_MIN);
    assign is_new    = ~shown_ok | (sec_q != shown);
    assign load_nsec = nsec_q;
    assign hour_go   = hour_pend;
    assign min_go    = min_pend;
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
