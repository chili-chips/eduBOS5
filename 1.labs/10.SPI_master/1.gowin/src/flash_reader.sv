// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Reads the flash: its JEDEC ID, then 16 bytes from READ_ADDR. It tells
//   spi_master what to send, one byte at a time, and keeps what comes back.
//
//   Two commands, each framed by CS_n low:
//
//     S_ID    9f  00 00 00              <- the 3 ID bytes come back
//     S_GAP   CS_n high for a moment: the flash ends the command
//     S_READ  03  a2 a1 a0  00 x 16     <- 16 data bytes come back
//
//   SPI is full duplex: every byte out brings a byte in. While we send the
//   command and the address, what comes in means nothing. After them we
//   send dummy bytes (00), only to clock the answer in.
//
//   One byte with spi_master: pulse start, then wait until busy falls.
//   n counts the bytes of the command; the last one ends the state.
//==========================================================================

module flash_reader
  import lab_10_pkg::*;
#(
    parameter int GAP_CLKS = 8  // CS_n high between the commands: 74 ns
) (
    input  logic       clk,
    input  logic       srst_n,

    input  logic       go,         // one clock: read the flash
    output logic       idle,       // 1: ready for go
    output logic       done,       // one clock: got holds the new bytes
    output got_t       got,        // the ID (got[0..2]), then the data

    // to spi_master
    output logic       spi_cs,     // 1: CS_n low
    output logic       spi_start,  // one clock: send spi_tx
    output logic [7:0] spi_tx,
    input  logic [7:0] spi_rx,     // the byte that came in
    input  logic       spi_busy
);

  localparam int N_W   = $clog2(4 + N_DATA);  // n: up to 3 + N_DATA
  localparam int GAP_W = $clog2(GAP_CLKS);

  typedef enum logic [1:0] {
    S_IDLE,  // wait for go
    S_ID,    // 9f, then 3 bytes in
    S_GAP,   // CS_n high
    S_READ   // 03, the address, then N_DATA bytes in
  } state_t;

  state_t             state;
  logic   [  N_W-1:0] n;  // which byte of the command is on the wire
  logic   [GAP_W-1:0] gap;  // clocks of S_GAP
  logic               sent;  // the byte n has been started
  logic               busy_q;  // spi_busy, a clock ago
  logic               byte_done;  // the byte n is over: spi_rx holds its answer
  logic               last;  // n is the last byte of this command

  assign byte_done = busy_q & ~spi_busy;  // busy falls
  assign idle      = (state == S_IDLE);
  assign spi_cs    = (state == S_ID) | (state == S_READ);
  assign spi_start = spi_cs & ~sent;

  //--------------------------------------
  // What byte n sends, per state: the table of the two commands
  //--------------------------------------
  always_comb begin : _what_to_send
    spi_tx = 8'h00;  // a dummy byte: it only clocks the answer in
    last   = 1'b0;
    unique case (state)
      S_ID: begin
        if (n == '0) begin
          spi_tx = CMD_RDID;
        end
        last = (n == N_W'(N_ID));
      end
      S_READ: begin
        unique0 case (n)
          N_W'(0): spi_tx = CMD_READ;
          N_W'(1): spi_tx = READ_ADDR[23:16];
          N_W'(2): spi_tx = READ_ADDR[15:8];
          N_W'(3): spi_tx = READ_ADDR[7:0];
        endcase
        last = (n == N_W'(3 + N_DATA));
      end
      default: begin
      end
    endcase
  end : _what_to_send

  //--------------------------------------
  // The state machine
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _fsm
    if (srst_n == 1'b0) begin
      state  <= S_IDLE;
      n      <= '0;
      gap    <= '0;
      sent   <= 1'b0;
      busy_q <= 1'b0;
      done   <= 1'b0;
    end
    else begin
      busy_q <= spi_busy;
      done   <= 1'b0;
      if (spi_start) begin
        sent <= 1'b1;
      end

      unique case (state)
        S_IDLE: begin
          if (go) begin
            state <= S_ID;
            n     <= '0;
          end
        end
        S_ID: begin
          if (byte_done) begin
            sent <= 1'b0;
            n    <= n + 1'b1;
            if (last) begin
              state <= S_GAP;
              gap   <= '0;
            end
          end
        end
        S_GAP: begin
          gap <= gap + 1'b1;
          if (gap == GAP_W'(GAP_CLKS - 1)) begin
            state <= S_READ;
            n     <= '0;
          end
        end
        S_READ: begin
          if (byte_done) begin
            sent <= 1'b0;
            n    <= n + 1'b1;
            if (last) begin
              state <= S_IDLE;
              done  <= 1'b1;
            end
          end
        end
        default: begin
          state <= S_IDLE;
        end
      endcase
    end
  end : _fsm

  //--------------------------------------
  // Keep the answers: the ID bytes are bytes 1 to 3 of S_ID, the data
  // bytes come after the command and the address (bytes 4 on) of S_READ.
  // got is a shift register of bytes: each answer goes in at the top and
  // pushes the others down. After all 19, the first one is at got[0]
  //--------------------------------------
  logic keep;  // this byte is an answer

  assign keep = byte_done & (((state == S_ID) & (n != '0)) | ((state == S_READ) & (n >= N_W'(4))));

  always_ff @(posedge clk) begin : _keep
    if (keep) begin
      got <= {spi_rx, got[N_BYTES-1:1]};
    end
  end : _keep

endmodule : flash_reader

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 10: SPI master
// -----------------------------------------------------------------------------
