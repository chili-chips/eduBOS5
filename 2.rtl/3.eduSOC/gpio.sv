// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The board's LEDs and buttons, through the CSR (csr.gpio):
//    - led0, led1: csr.gpio.led. The Tang Nano 20K LEDs light on a low pin
//    - s1, s2: csr.gpio.btn, 1 while pressed (high pin). Each pin goes
//      through a two-flop synchronizer, then a debouncer that samples it
//      every SAMPLE_US microseconds, on its own tick: from clk_rst_gen's
//      tick_1us, not shared with any other block
//    - btn_dbg: a debugger's virtual buttons (fCAPZ's EIO, on clk), ORed
//      with the synchronized pins; tied low without one
//   Every pin has its flop at the pin, so it can sit in the I/O block.
//==========================================================================

module gpio
  import csr_pkg::*;
#(
    parameter int SAMPLE_US = 5000  // between two debounce samples: 3 x 5 ms
) (
    input  logic                 arst_n,
    input  logic                 clk,
    input  logic                 tick_1us,

    input  logic           [1:0] btn,       // S2, S1: high while pressed
    input  logic           [1:0] btn_dbg,   // S2, S1 from a debugger: 1 presses
    output logic           [1:0] led_n,     // LED1, LED0: low lights

    input  csr__out_t            from_csr,
    output csr__gpio__in_t       to_csr
);

  localparam int SW = $clog2(SAMPLE_US + 1);

  // the debounce sample tick: every SAMPLE_US ticks of tick_1us
  logic [SW-1:0] cnt_us;
  logic          tick_sample;

  always_ff @(negedge arst_n or posedge clk) begin : _sample
    if (arst_n == 1'b0) begin
      cnt_us      <= '0;
      tick_sample <= 1'b0;
    end
    else begin
      tick_sample <= 1'b0;
      if (tick_1us == 1'b1) begin
        if (cnt_us == SW'(SAMPLE_US - 1)) begin
          cnt_us      <= '0;
          tick_sample <= 1'b1;
        end
        else begin
          cnt_us <= cnt_us + SW'(1);
        end
      end
    end
  end : _sample

  // the pins: the first flop takes the pin, the second resolves it
  logic [1:0] btn_pin, btn_sync, btn_deb;

  always_ff @(negedge arst_n or posedge clk) begin : _pins
    if (arst_n == 1'b0) begin
      btn_pin  <= '0;
      btn_sync <= '0;
      led_n    <= '1;
    end
    else begin
      btn_pin  <= btn;
      btn_sync <= btn_pin;
      led_n    <= ~{from_csr.gpio.led.led1.value, from_csr.gpio.led.led0.value};
    end
  end : _pins

  // a button is down on its pin or from the debugger
  logic [1:0] btn_in;

  assign btn_in = btn_sync | btn_dbg;

  for (genvar i = 0; i < 2; i++) begin : g_btn
    debounce #(
        .ACTIVE (1'b1)
    ) u_debounce (
        .arst_n (arst_n),
        .clk    (clk),
        .tick   (tick_sample),
        .inp    (btn_in[i]),
        .out    (btn_deb[i])
    );
  end : g_btn

  assign to_csr.btn.s1.next = btn_deb[0];
  assign to_csr.btn.s2.next = btn_deb[1];

endmodule : gpio

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
