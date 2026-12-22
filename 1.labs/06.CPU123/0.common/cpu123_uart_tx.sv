// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The console of the CPU123 labs 13 to 16: a UART transmitter, 8N1, and
//   nothing more (lab 7 of the UART folder builds a whole UART, receiver
//   and FIFO too). The CPU writes a byte; the line sends a start bit (0),
//   the 8 data bits, LSB first, and a stop bit (1), each CLKS_PER_BIT
//   clocks long. busy is 1 from the clock after the write until the stop
//   bit ends: the program waits for 0 before it writes the next byte. A
//   write while busy is dropped.
//   On the Tang Nano 20K, pin 69 goes to the BL616, which makes it a USB
//   serial port: Tera Term, 115200 baud, 8N1. 54 MHz / 115200 = 468.75:
//   469 clocks a bit, 0.05% slow, well inside the 2% a UART tolerates.
//==========================================================================

module cpu123_uart_tx #(
    parameter int CLKS_PER_BIT = 469  // 54 MHz / 115200 baud
) (
    input  logic       clk,
    input  logic       srst_n,  // reset: on at once, off on clk
    input  logic       we,      // send data (dropped while busy)
    input  logic [7:0] data,
    output logic       busy,    // a byte is on its way
    output logic       tx       // the line: 1 when idle. A flop at the pin
);

  localparam int CNT_W = $clog2(CLKS_PER_BIT);

  logic [      8:0] shreg;  // the bits still to send, LSB first: data, then stop
  logic [      3:0] nbits;  // the bits still to send after this one
  logic [CNT_W-1:0] cnt;  // the clocks left of this bit

  always_ff @(negedge srst_n or posedge clk) begin : _tx
    if (srst_n == 1'b0) begin
      busy  <= 1'b0;
      tx    <= 1'b1;
      shreg <= '1;
      nbits <= '0;
      cnt   <= '0;
    end
    else if (busy == 1'b0) begin
      if (we == 1'b1) begin  // the start bit now, then data[0] ... stop
        busy  <= 1'b1;
        tx    <= 1'b0;
        shreg <= {1'b1, data};
        nbits <= 4'd9;
        cnt   <= CNT_W'(CLKS_PER_BIT - 1);
      end
    end
    else if (cnt != '0) begin
      cnt <= cnt - CNT_W'(1);
    end
    else if (nbits != '0) begin  // the next bit
      tx    <= shreg[0];
      shreg <= {1'b1, shreg[8:1]};
      nbits <= nbits - 4'd1;
      cnt   <= CNT_W'(CLKS_PER_BIT - 1);
    end
    else begin  // the stop bit has ended
      busy <= 1'b0;
    end
  end : _tx

endmodule : cpu123_uart_tx

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 labs 13 to 16: the console, a UART transmitter
// -----------------------------------------------------------------------------
