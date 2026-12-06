// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A WS2812 LED's input, decoded: each high pulse is a bit (0: about
// 0.35 us, 1: about 0.8 us), 24 bits a colour (green, red, blue, MSB
// first); a low of 50 us or more latches. The colours land in rgb[] as
// 0xRRGGBB, in order; bad_bits counts pulses of neither length, or a
// latch in the middle of a colour.
//==========================================================================

module ws2812_rx (
    input logic din
);
  logic [23:0] rgb[$];
  int          bad_bits = 0;
  logic [23:0] grb = '0;
  int          nbit = 0;
  realtime     t_rise = 0, t_fall = 0;
  bit          high = 1'b0;  // a rising edge came: the next fall ends a pulse

  always @(posedge din) begin
    if (t_fall > 0 && $realtime - t_fall >= 50us && nbit != 0) begin
      bad_bits++;  // a latch in the middle of a colour
      nbit = 0;
    end
    t_rise = $realtime;
    high   = 1'b1;
  end

  always @(negedge din) begin
    realtime w;  // not initialized here: a static variable takes its initializer once
    w      = $realtime - t_rise;
    t_fall = $realtime;
    if (!high) begin
      // a fall with no rise before it: the pin's start value (SEED) going to
      // its reset value, no pulse
    end
    else if (w > 200ns && w < 500ns) begin
      grb = {grb[22:0], 1'b0};
    end
    else if (w > 650ns && w < 950ns) begin
      grb = {grb[22:0], 1'b1};
    end
    else begin
      bad_bits++;
      $display("%t ws2812_rx: ERROR, a pulse of %0.3f us", $realtime, w / 1us);
    end
    if (high && ++nbit == 24) begin
      rgb.push_back({grb[15:8], grb[23:16], grb[7:0]});
      nbit = 0;
    end
    high = 1'b0;
  end
endmodule : ws2812_rx

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
