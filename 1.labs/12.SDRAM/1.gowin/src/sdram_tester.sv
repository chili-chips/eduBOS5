// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The memory test of lab 12: write every word, read every word back,
//   count the words that came back wrong, and time it all in ms.
//
//     S_IDLE  --go-->  S_WRITE  -- N_WORDS writes -->  S_READ
//             -- N_WORDS reads -->  S_LAST (the last compare)  --> S_IDLE
//
//   It is a master on sdram_ctrl's bus: vld with addr, we and wdat, held
//   until rdy. The address is a counter; the word is the lab's pattern
//   (lab_12_pkg::pattern_word). A read's word comes with rdy; it is taken
//   into flops first, and compared one clock later.
//==========================================================================

module sdram_tester
  import lab_12_pkg::*;
  import sdram_pkg::*;
#(
    parameter int N_WORDS = 2 ** ADDR_WIDTH  // the words tested: all 2M (8 MB)
) (
    input  logic              clk,
    input  logic              srst_n,

    input  logic              go,       // one clock: run a test (ignored while busy)
    input  logic        [1:0] pattern,  // the seed of this run
    output logic              busy,
    output logic              done,     // one clock: errors and ms hold the result
    output decimal_t          errors,   // words that came back wrong
    output decimal_t          ms,       // the time it took

    // to sdram_ctrl
    output logic              vld,
    output core_addr_t        addr,
    output sdram_dqm_t        we,
    output sdram_data_t       wdat,
    input  logic              rdy,
    input  sdram_data_t       rdat
);

  localparam int LAST = N_WORDS - 1;
  localparam int MS_W = $clog2(MS_CLKS);

  typedef enum logic [1:0] {
    S_IDLE,
    S_WRITE,  // write word a, a from 0 to LAST
    S_READ,   // read it back
    S_LAST    // the last word's compare
  } state_t;

  state_t            state;
  logic   [     1:0] seed;  // pattern, kept for the run
  logic   [    20:0] a;  // the word on the bus
  logic              wrong;  // the word just read is not the one written
  logic   [MS_W-1:0] tick_cnt;  // clocks in this ms
  logic              ms_tick;  // one clock: a ms has passed

  assign busy = (state != S_IDLE);
  assign vld  = (state == S_WRITE) | (state == S_READ);
  assign addr = a;
  assign we   = (state == S_WRITE) ? '1 : '0;
  assign wdat = pattern_word(seed, a);

  //--------------------------------------
  // Write them all, then read them all
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _fsm
    if (srst_n == 1'b0) begin
      state <= S_IDLE;
      seed  <= '0;
      a     <= '0;
      done  <= 1'b0;
    end
    else begin
      done <= 1'b0;
      unique case (state)
        S_IDLE: begin
          if (go) begin
            state <= S_WRITE;
            seed  <= pattern;
            a     <= '0;
          end
        end
        S_WRITE, S_READ: begin
          if (rdy) begin
            if (a == 21'(LAST)) begin
              state <= (state == S_WRITE) ? S_READ : S_LAST;
              a     <= '0;
            end
            else begin
              a <= a + 1'b1;
            end
          end
        end
        default: begin  // S_LAST: its compare is in this clock
          state <= S_IDLE;
          done  <= 1'b1;
        end
      endcase
    end
  end : _fsm

  //--------------------------------------
  // Compare: the word read (in rdat with rdy) against the word written,
  // into a flop; the count one clock later
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _check
    if (srst_n == 1'b0) begin
      wrong  <= 1'b0;
      errors <= '0;
    end
    else begin
      wrong <= rdy & (state == S_READ) & (rdat != pattern_word(seed, a));
      if (go && (state == S_IDLE)) begin
        errors <= '0;
      end
      else if (wrong) begin
        errors <= decimal_inc(errors);
      end
    end
  end : _check

  //--------------------------------------
  // The time: ms counts up once every MS_CLKS clocks of a run
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _time
    if (srst_n == 1'b0) begin
      tick_cnt <= '0;
      ms_tick  <= 1'b0;
      ms       <= '0;
    end
    else if (go && (state == S_IDLE)) begin
      tick_cnt <= '0;
      ms_tick  <= 1'b0;
      ms       <= '0;
    end
    else begin
      ms_tick <= 1'b0;
      if (busy) begin
        if (tick_cnt == MS_W'(MS_CLKS - 1)) begin
          tick_cnt <= '0;
          ms_tick  <= 1'b1;
        end
        else begin
          tick_cnt <= tick_cnt + 1'b1;
        end
      end
      if (ms_tick) begin
        ms <= decimal_inc(ms);  // a clock after the tick: a short path to each
      end
    end
  end : _time

endmodule : sdram_tester

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 12: SDRAM
// -----------------------------------------------------------------------------
