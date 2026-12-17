// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The receiver. No clock comes with the data, so it makes its own
//   timing, from the falling edge of the start bit:
//
//     rx  ‾‾‾‾‾|_____|=== === === === === === === ===|‾‾‾‾‾|
//                 ^     ^   ^   ^   ^   ^   ^   ^   ^     ^
//                 |     sample each data bit in its middle |
//            half a bit: still 0? a real start     the stop bit: 1?
//
//   1. a synchronizer: the pin changes whenever the PC likes, not on our
//      clock. The first flop may go metastable; the second gives it a
//      clock to settle.
//   2. S_IDLE: wait for the line to go low: a start edge.
//   3. S_START: wait half a bit. Still low: a real start bit. High: it was
//      a glitch, back to S_IDLE.
//   4. S_DATA: every BIT_CLKS clocks from there, one sample, in the middle
//      of a data bit: eight of them, bit 0 first.
//   5. S_STOP: one more sample, in the middle of the stop bit. 1: the byte
//      is good (valid). 0: a framing error (ferr), the byte is dropped,
//      and S_BREAK waits for the line to go high again.
//
//   After the stop sample it looks for the next start edge at once, half a
//   bit early. That half bit is the room a sender a little too fast needs.
//==========================================================================

module uart_rx #(
    parameter int BIT_CLKS = 938  // clocks per bit (lab_7_pkg::bit_clks)
) (
    input  logic       clk,
    input  logic       srst_n,

    input  logic       rx,      // the pin: 1 when idle; asynchronous

    output logic [7:0] data,    // the byte, while valid
    output logic       valid,   // 1 for one clock: a good byte
    output logic       ferr,    // 1 for one clock: a framing error, stop bit 0
    output logic       sample   // 1: rx_sync is sampled now (for the bench and waves)
);

  localparam int CNT_W = $clog2(BIT_CLKS);

  typedef enum logic [2:0] {
    S_IDLE,
    S_START,
    S_DATA,
    S_STOP,
    S_BREAK
  } state_t;

  //--------------------------------------
  // Synchronizer: two flops in a row
  //--------------------------------------
  logic rx_meta;  // may go metastable
  logic rx_sync;  // safe to use

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      rx_meta <= 1'b1;
      rx_sync <= 1'b1;
    end
    else begin
      rx_meta <= rx;
      rx_sync <= rx_meta;
    end
  end

  //--------------------------------------
  // The FSM, and its bit timer
  //--------------------------------------
  state_t             state;
  logic   [CNT_W-1:0] cnt;  // clocks to the next sample, minus one
  logic   [      2:0] nbit;  // which data bit comes next
  logic   [      7:0] shift;  // the data bits so far; the newest at bit 7

  always_comb begin
    sample = (cnt == '0) & ((state == S_START) | (state == S_DATA) | (state == S_STOP));
    data   = shift;
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state <= S_IDLE;
      cnt   <= '0;
      nbit  <= '0;
      valid <= 1'b0;
      ferr  <= 1'b0;
    end
    else begin
      valid <= 1'b0;
      ferr  <= 1'b0;
      if (cnt != '0) begin
        cnt <= cnt - 1'b1;
      end

      unique case (state)
        S_IDLE: begin
          if (rx_sync == 1'b0) begin  // a start edge: wait half a bit
            state <= S_START;
            cnt   <= CNT_W'(BIT_CLKS / 2 - 1);
          end
        end
        S_START: begin
          if (sample) begin
            if (rx_sync == 1'b0) begin  // the middle of the start bit
              state <= S_DATA;
              nbit  <= '0;
              cnt   <= CNT_W'(BIT_CLKS - 1);
            end
            else begin  // high again: a glitch, not a start bit
              state <= S_IDLE;
            end
          end
        end
        S_DATA: begin
          if (sample) begin
            cnt  <= CNT_W'(BIT_CLKS - 1);
            nbit <= nbit + 1'b1;
            if (nbit == 3'd7) begin
              state <= S_STOP;
            end
          end
        end
        S_STOP: begin
          if (sample) begin
            if (rx_sync == 1'b1) begin
              state <= S_IDLE;
              valid <= 1'b1;
            end
            else begin  // the stop bit is 0: a framing error
              state <= S_BREAK;
              ferr  <= 1'b1;
            end
          end
        end
        S_BREAK: begin  // wait for the line to go idle (1) again
          if (rx_sync == 1'b1) begin
            state <= S_IDLE;
          end
        end
        default: begin
          state <= S_IDLE;
        end
      endcase
    end
  end

  // the data bits: each sample goes in at the top, so bit 0, the first
  // one, ends at the bottom after eight. A reset too: the byte steers the
  // lab's commands, so it must never be X
  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      shift <= '0;
    end
    else if ((state == S_DATA) & sample) begin
      shift <= {rx_sync, shift[7:1]};
    end
  end

endmodule : uart_rx

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------
