// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   One push button in, one clean pulse per press out. Three steps:
//
//     btn --> synchronizer --> debouncer --> edge detector --> press
//             two flops        debounce.sv   held -> once
//
//   - synchronizer: the pin changes whenever it likes, not on our clock.
//     The first flop may go metastable; the second gives it a clock to
//     settle.
//   - debouncer (2.rtl/1.lib/debounce.sv): a contact bounces for a few
//     ms. It samples the button at each tick (5 ms apart on the board) and
//     says "pressed" after three samples in a row, "released" at the
//     first one that is not. A bounce shorter than two ticks never gets
//     three samples.
//   - edge detector: "pressed now, not a clock ago" is one pulse. Hold
//     the button as long as you like: still one press.
//==========================================================================

module button_press #(
    // 1: the debouncer is in. 0: it is out, the synchronized pin goes
    // straight to the edge detector (challenge 2: watch the count go wrong).
    // Pros of 0: no delay (the debouncer adds 3 to 4 ticks). Cons: every
    // bounce is a press. Keep 1 on a real button.
    parameter bit DEBOUNCE = 1'b1
) (
    input  logic clk,
    input  logic srst_n,
    input  logic tick,    // sample the button now (debouncer)

    input  logic btn,     // the pin: 1 while pressed; asynchronous, bouncy
    output logic press    // one clock high per press
);

  //--------------------------------------
  // Synchronizer: two flops in a row
  //--------------------------------------
  logic btn_meta;  // may go metastable
  logic btn_sync;  // safe to use

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      btn_meta <= 1'b0;
      btn_sync <= 1'b0;
    end
    else begin
      btn_meta <= btn;
      btn_sync <= btn_meta;
    end
  end

  //--------------------------------------
  // Debouncer, or not
  //--------------------------------------
  logic btn_clean;  // 1 while pressed

  if (DEBOUNCE) begin : g_debounce
    debounce #(
        .ACTIVE (1'b1)
    ) u_debounce (
        .arst_n (srst_n),
        .clk    (clk),
        .tick   (tick),
        .inp    (btn_sync),
        .out    (btn_clean)
    );
  end
  else begin : g_no_debounce
    assign btn_clean = btn_sync;
  end

  //--------------------------------------
  // Edge detector: 1 now, 0 a clock ago
  //--------------------------------------
  logic btn_q;  // btn_clean, a clock ago

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      btn_q <= 1'b0;
      press <= 1'b0;
    end
    else begin
      btn_q <= btn_clean;
      press <= btn_clean & ~btn_q;
    end
  end

endmodule : button_press

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: GPIO lab 3: LED patterns and buttons
// -----------------------------------------------------------------------------
