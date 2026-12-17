// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The stream test (the bonus): how fast can the FPGA talk to the PC?
//   It hands uart_tx packets of 8 bytes (lab_7_pkg::packet_t), in bursts,
//   with idle line between them:
//
//     |<---- burst: B packets ---->|<- gap: G packets of idle ->|<-- burst
//     [pkt 0][pkt 1] ... [pkt B-1]  ‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾‾  [pkt B] ...
//
//   The packets of a burst go back to back. The line then rests for
//   G x 8 byte times, to the clock: on average the stream runs at
//   B / (B + G) of the line rate. G = 0: no gaps at all. B = 0 means 256.
//
//   start loads B and G and begins at packet 0. stop ends the stream at
//   the end of a packet, so the PC always gets whole packets.
//
//   STREAM_BUG plants a bug, for the bench only (0: none):
//     1: the gap forgets the frame still on the line: one byte too short
//==========================================================================

module uart_stream
  import lab_7_pkg::*;
#(
    parameter int BIT_CLKS   = 938,  // clocks per bit, as uart_tx's
    parameter int STREAM_BUG = 0     // the bench: a planted bug (1)
) (
    input  logic       clk,
    input  logic       srst_n,

    input  logic       start,   // 1 for one clock: begin, with burst and gap
    input  logic       stop,    // 1 for one clock: end after this packet
    input  logic [7:0] burst,   // B: packets a burst (0: 256)
    input  logic [7:0] gap,     // G: idle line after a burst, in packets

    output logic       valid,   // to uart_tx: a byte waits at data
    output logic [7:0] data,
    input  logic       take,    // uart_tx takes it

    output logic       active   // 1 while the stream owns the line
);

  localparam int SLOT_CLKS = 10 * BIT_CLKS;      // a byte time: 10 bits
  localparam int SLOT_W    = $clog2(SLOT_CLKS);

  typedef enum logic [1:0] {
    S_OFF,
    S_SEND,
    S_GAP
  } state_t;

  state_t               state;
  logic    [      31:0] seq;  // this packet's number
  logic    [       2:0] nbyte;  // which of its 8 bytes is next
  logic    [       7:0] left;  // packets left in this burst, minus one
  logic    [       7:0] burst_q;  // B and G, as start gave them
  logic    [       7:0] gap_q;
  logic    [SLOT_W-1:0] slot_cnt;  // clocks left in this byte time, minus one
  logic    [      10:0] slots;  // byte times left in the gap
  logic                 gap_done;  // the gap is over: the next burst may go
  logic                 stop_req;  // stop at the end of this packet
  logic                 took;  // uart_tx took a byte a clock ago
  logic                 pkt_end;  // ... and it was a packet's last
  logic    [       1:0] settle;  // 1s: seq or nbyte just changed, data not yet
  packet_t              fresh;  // this packet, made from seq now
  packet_t              pkt;  // the same, but its sum from sum_q
  logic    [       7:0] sum_q;  // the sum, a clock behind seq

  // take goes into one flop, took, and nothing else: all the rest works a
  // clock later. uart_tx is busy for a whole frame then, so valid may stay
  // up meanwhile
  always_comb begin
    pkt_end = took & (nbyte == 3'd7);
    fresh   = make_packet(seq);
    pkt     = fresh;
    pkt.sum = sum_q;
    valid   = ((state == S_SEND) & (settle == '0)) | ((state == S_GAP) & gap_done & ~stop_req);
    active  = (state != S_OFF);
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state    <= S_OFF;
      seq      <= '0;
      nbyte    <= '0;
      left     <= '0;
      burst_q  <= '0;
      gap_q    <= '0;
      slot_cnt <= '0;
      slots    <= '0;
      gap_done <= 1'b0;
      stop_req <= 1'b0;
      took     <= 1'b0;
    end
    else begin
      took <= take;
      if (stop) begin
        stop_req <= 1'b1;
      end
      if (took) begin
        nbyte <= nbyte + 1'b1;
      end
      if (pkt_end) begin
        seq <= seq + 1'b1;
      end

      unique case (state)
        S_OFF: begin
          if (start) begin
            state    <= S_SEND;
            seq      <= '0;
            nbyte    <= '0;
            burst_q  <= burst;
            gap_q    <= gap;
            left     <= burst - 1'b1;
            stop_req <= 1'b0;
          end
        end
        S_SEND: begin
          if (pkt_end) begin
            left <= left - 1'b1;
            if (stop_req) begin  // between packets: done
              state <= S_OFF;
            end
            else if ((left == '0) & (gap_q != '0)) begin  // the burst is over: rest
              state    <= S_GAP;
              left     <= burst_q - 1'b1;
              slot_cnt <= SLOT_W'(SLOT_CLKS - 2);  // took is a clock late
              // G x 8 byte times of idle, plus the frame now going out
              slots    <= {gap_q, 3'b000} + ((STREAM_BUG == 1) ? 11'd0 : 11'd1);
            end
            else if (left == '0) begin
              left <= burst_q - 1'b1;
            end
          end
        end
        S_GAP: begin
          if (took) begin  // the next burst has begun
            state    <= S_SEND;
            gap_done <= 1'b0;
          end
          else if (stop_req) begin
            state    <= S_OFF;
            gap_done <= 1'b0;
          end
          else if (gap_done) begin  // wait for uart_tx (S2 may pause it)
          end
          else if (slot_cnt != '0) begin
            slot_cnt <= slot_cnt - 1'b1;
            gap_done <= (slot_cnt == SLOT_W'(1)) & (slots == 11'd1);
          end
          else begin  // a byte time is over
            slot_cnt <= SLOT_W'(SLOT_CLKS - 1);
            slots    <= slots - 1'b1;
          end
        end
        default: begin
          state <= S_OFF;
        end
      endcase
    end
  end

  // the byte for uart_tx, from flops: the sum a clock after seq, the
  // byte a clock after that. Two clocks of wait (settle) after each byte
  // cost nothing, and keep the adders and the byte mux off uart_tx's path
  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      sum_q  <= '0;
      data   <= '0;
      settle <= '0;
    end
    else begin
      sum_q  <= fresh.sum;
      data   <= pkt[8*nbyte+:8];
      settle <= {settle[0], took | start};
    end
  end

endmodule : uart_stream

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 7: UART
// -----------------------------------------------------------------------------
