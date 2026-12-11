// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The time crosses from the system clock (A, 108 MHz) to the pixel
//   clock (B, 60.48 MHz): a handshake, a letter and its receipt.
//
//     A  send: hold the digits in hold_a, and flip req_a
//     B  req_a through two flops (the first may go metastable, the second
//        gives it a clock to settle); a flip seen: take hold_a into hms_b,
//        new_b for one clock
//     A  the flip comes back as the receipt (ack), through two flops of A:
//        busy until then
//
//   24 bits cross, but none is ever sampled while it changes: hold_a
//   changes only at a send, a send only when the last one is back, and B
//   takes hold_a two clocks after the flip it follows. Only req_a and its
//   receipt cross bit by bit, each through two flops.
//==========================================================================

module hms_sync
  import clock_pkg::*;
(
    // A: the system clock
    input  logic clk_a,
    input  logic srst_a_n,
    input  logic send,      // one clock: take hms_a (only while busy is 0)
    input  hms_t hms_a,
    output logic busy,      // the last send is not back yet

    // B: the pixel clock
    input  logic clk_b,
    input  logic srst_b_n,
    output hms_t hms_b,     // the digits, held
    output logic new_b      // one clock: hms_b is new
);

  //--------------------------------------
  // A: hold the digits, flip the request
  //--------------------------------------
  hms_t       hold_a;
  logic       req_a;
  logic [1:0] ack_a;  // the receipt, B's req_b[2], through two flops
  logic [2:0] req_b;  // B: [0] may go metastable, [1] settled, [2] a clock ago

  always_ff @(negedge srst_a_n or posedge clk_a) begin
    if (srst_a_n == 1'b0) begin
      hold_a <= '0;
      req_a  <= 1'b0;
      ack_a  <= '0;
    end
    else begin
      ack_a <= {ack_a[0], req_b[2]};
      if (send == 1'b1) begin
        hold_a <= hms_a;
        req_a  <= ~req_a;
      end
    end
  end

  assign busy = req_a ^ ack_a[1];

  //--------------------------------------
  // B: two flops, then the flip, then take the digits
  //--------------------------------------
  always_ff @(negedge srst_b_n or posedge clk_b) begin
    if (srst_b_n == 1'b0) begin
      req_b <= '0;
      hms_b <= '0;
      new_b <= 1'b0;
    end
    else begin
      req_b <= {req_b[1:0], req_a};
      new_b <= req_b[2] ^ req_b[1];
      if (req_b[2] != req_b[1]) begin
        hms_b <= hold_a;
      end
    end
  end

endmodule : hms_sync

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: wall clock: the RTC's time in big digits on HDMI
// -----------------------------------------------------------------------------
