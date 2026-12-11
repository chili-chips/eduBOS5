// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The transmitter. One frame, 8N1, LSB first:
//
//     idle  start  D0  D1  D2  D3  D4  D5  D6  D7  stop  idle
//     ‾‾‾‾‾|_____|=== === === === === === === ===|‾‾‾‾‾|‾‾‾‾‾
//            0      the byte, bit 0 first           1
//
//   Every bit lasts BIT_CLKS clocks: a down-counter, cnt, says when the
//   bit is over. A shift register hands out the data bits, bit 0 first.
//   The pin comes straight from a flop (tx), so it never glitches.
//
//   valid/take: a byte waits at data while valid is 1. The transmitter
//   takes it (take = 1 for one clock) when it is idle, or in the very last
//   clock of a stop bit: back to back bytes, no gap.
//==========================================================================

module uart_tx #(
    parameter int BIT_CLKS = 938  // clocks per bit (lab_7_pkg::bit_clks)
) (
    input  logic       clk,
    input  logic       srst_n,

    input  logic       valid,   // a byte waits at data
    input  logic [7:0] data,
    output logic       take,    // 1: the byte is taken now

    output logic       tx       // the pin: 1 when idle
);

  localparam int CNT_W = $clog2(BIT_CLKS);

  typedef enum logic [1:0] {
    S_IDLE,
    S_START,
    S_DATA,
    S_STOP
  } state_t;

  state_t             state;
  logic   [CNT_W-1:0] cnt;  // clocks left in this bit, minus one
  logic   [      2:0] nbit;  // which data bit is on the pin
  logic   [      7:0] shift;  // the data bits still to send, next one at bit 0
  logic               bit_end;

  always_comb begin
    bit_end = (cnt == '0);
    take    = valid & ((state == S_IDLE) | ((state == S_STOP) & bit_end));
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state <= S_IDLE;
      cnt   <= '0;
      nbit  <= '0;
      tx    <= 1'b1;
    end
    else begin
      if (bit_end) begin
        cnt <= CNT_W'(BIT_CLKS - 1);
      end
      else begin
        cnt <= cnt - 1'b1;
      end

      if (take) begin  // a new frame: the start bit, 0
        state <= S_START;
        tx    <= 1'b0;
        cnt   <= CNT_W'(BIT_CLKS - 1);
      end
      else begin
        unique case (state)
          S_IDLE: begin
            cnt <= '0;
          end
          S_START: begin
            if (bit_end) begin
              state <= S_DATA;
              nbit  <= '0;
              tx    <= shift[0];
            end
          end
          S_DATA: begin
            if (bit_end) begin
              if (nbit == 3'd7) begin
                state <= S_STOP;
                tx    <= 1'b1;
              end
              else begin
                nbit <= nbit + 1'b1;
                tx   <= shift[1];
              end
            end
          end
          S_STOP: begin
            if (bit_end) begin
              state <= S_IDLE;
            end
          end
          default: begin
            state <= S_IDLE;
          end
        endcase
      end
    end
  end

  // the data bits: loaded with the byte, shifted right after each one
  always_ff @(posedge clk) begin
    if (take) begin
      shift <= data;
    end
    else if ((state == S_DATA) & bit_end) begin
      shift <= shift >> 1;
    end
  end

endmodule : uart_tx

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------
