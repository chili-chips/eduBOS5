// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   WS2812 RGB LED chain driver (csr.ws2812). Each write of csr.ws2812.rgb
//   puts one LED's colour into an 8-deep FIFO; the driver sends it as 24
//   bits, green, red, blue, most significant bit first, each bit a high
//   pulse then low, 1.25 us in all:
//     0: high T0H_NS (350 ns), then low      1: high T1H_NS (800 ns)
//   When the FIFO runs empty it keeps the line low RES_US (300 us, which
//   newer WS2812B parts need): the LEDs take their colours (latch). The
//   first LED keeps the first 24 bits and passes the rest on, so N writes
//   colour a chain of N. The Tang Nano 20K has one LED, on pin 79.
//==========================================================================

module ws2812
  import csr_pkg::*;
  import soc_pkg::*;
#(
    parameter int T0H_NS = 350,   // high time of a 0
    parameter int T1H_NS = 800,   // high time of a 1
    parameter int BIT_NS = 1250,  // one bit
    parameter int RES_US = 300    // the latch pause
) (
    input  logic             arst_n,
    input  logic             clk,

    input  csr__out_t        from_csr,
    output csr__ws2812__in_t to_csr,

    output logic             dout       // pin: to the first LED's DIN
);

  // the bit times in clocks, rounded to the nearest: 38, 86, 135 at 108 MHz
  localparam int            CW   = 16;                                    // the time counter
  localparam logic [CW-1:0] T0H  = CW'((T0H_NS * CLK_MHZ + 500) / 1000);
  localparam logic [CW-1:0] T1H  = CW'((T1H_NS * CLK_MHZ + 500) / 1000);
  localparam logic [CW-1:0] TBIT = CW'((BIT_NS * CLK_MHZ + 500) / 1000);
  localparam logic [CW-1:0] TRES = CW'(RES_US * CLK_MHZ);

  if (RES_US * CLK_MHZ >= 2 ** CW) begin : g_bad_res
    $error("ws2812: RES_US too long for the %0d-bit counter", CW);
  end

  typedef enum logic [1:0] {
    IDLE  = 2'd0,
    BITS  = 2'd1,  // the 24 bits of a colour
    LATCH = 2'd2   // low for TRES: the LEDs take their colours
  } state_t;

  state_t          state;
  logic   [CW-1:0] cnt;  // clocks into the bit, or into the latch pause
  logic   [   4:0] nbit;  // bits still to send, 24 to 1
  logic   [  23:0] grb;  // the colour, next bit at the top
  logic            dout_int;  // the pin's value, a clock early

  // the colour FIFO: {r, g, b} as written
  logic   [  23:0] fifo_dout;
  logic fifo_empty, fifo_full, fifo_re;

  sync_fifo_ram #(
      .DWIDTH (24),
      .AWIDTH (3)
  ) u_fifo (
      .arst_n (arst_n),
      .clk (clk),
      .din ({
        from_csr.ws2812.rgb.red.value,
        from_csr.ws2812.rgb.green.value,
        from_csr.ws2812.rgb.blue.value
      }),
      .we (from_csr.ws2812.rgb_trigger.write.value),
      .re (fifo_re),
      .empty (fifo_empty),
      .full (fifo_full),
      .dout_comb (fifo_dout)
  );

  // take the next colour: from IDLE, or at the end of the last bit
  logic next_led;
  logic last_clk;  // the last clock of a bit

  assign last_clk = (cnt == TBIT - CW'(1));
  assign next_led = ~fifo_empty & ((state == IDLE) | ((state == BITS) & last_clk & (nbit == 5'd1)));
  assign fifo_re = next_led;

  always_ff @(negedge arst_n or posedge clk) begin : _fsm
    if (arst_n == 1'b0) begin
      state    <= IDLE;
      cnt      <= '0;
      nbit     <= '0;
      grb      <= '0;
      dout_int <= 1'b0;
    end
    else begin
      if (next_led == 1'b1) begin  // r, g, b in; g, r, b out
        state    <= BITS;
        cnt      <= '0;
        nbit     <= 5'd24;
        grb      <= {fifo_dout[15:8], fifo_dout[23:16], fifo_dout[7:0]};
        dout_int <= 1'b1;
      end
      else begin
        unique case (state)
          BITS: begin
            cnt <= cnt + CW'(1);
            if (cnt == (grb[23] ? T1H : T0H) - CW'(1)) begin
              dout_int <= 1'b0;
            end
            if (last_clk == 1'b1) begin
              cnt <= '0;
              if (nbit == 5'd1) begin
                state <= LATCH;  // no next colour: latch
              end
              else begin
                nbit     <= nbit - 5'd1;
                grb      <= {grb[22:0], 1'b0};
                dout_int <= 1'b1;
              end
            end
          end

          LATCH: begin
            cnt <= cnt + CW'(1);
            if (cnt == TRES - CW'(1)) begin
              state <= IDLE;
            end
          end

          default: begin  // IDLE, nothing to send
          end
        endcase
      end
    end
  end : _fsm

  // the pin: its own flop
  always_ff @(negedge arst_n or posedge clk) begin : _pin
    if (arst_n == 1'b0) begin
      dout <= 1'b0;
    end
    else begin
      dout <= dout_int;
    end
  end : _pin

  assign to_csr.status.busy.next = (state != IDLE) | ~fifo_empty;
  assign to_csr.status.full.next = fifo_full;

endmodule : ws2812

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
