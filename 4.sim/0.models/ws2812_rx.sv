// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A WS2812 LED's input, decoded: each high pulse is a bit (0: about
// 0.35 us, 1: about 0.8 us), 24 bits a colour (green, red, blue, MSB
// first); a low of 50 us or more latches. The colours land in rgb[] as
// 0xRRGGBB, in order; bad_bits counts pulses of neither length, or a
// latch in the middle of a colour, first_bad says what the first one was.
// en: the pin is the design's (its reset has reached it); the edges before
// it are the simulator's start values, not the LED's input on a board.
// When en comes, the pin must be low (its reset value).
//==========================================================================

module ws2812_rx (
    input logic din,
    input logic en
);
  logic [23:0] rgb[$];
  int          bad_bits = 0;
  string       first_bad = "";
  logic [23:0] grb = '0;
  int          nbit = 0;
  realtime     t_rise = 0, t_fall = 0;
  bit          high = 1'b0;  // a rising edge came: the next fall ends a pulse

  task automatic bad(input string what);
    if (bad_bits == 0) begin
      first_bad = $sformatf("%0.3f us: %s", $realtime / 1us, what);
    end
    bad_bits++;
    if (bad_bits <= 5) begin
      $display("%t ws2812_rx: ERROR, %s", $realtime, what);
    end
  endtask

  always @(posedge en) begin
    if (din !== 1'b0) begin
      bad($sformatf("the pin %b at the reset, not 0", din));
    end
  end

  always @(posedge din) begin
    if (en) begin
      if (t_fall > 0 && $realtime - t_fall >= 50us && nbit != 0) begin
        bad($sformatf("colour %0d: a latch (low %0.3f us) after %0d of its 24 bits", rgb.size(),
                      ($realtime - t_fall) / 1us, nbit));
        nbit = 0;
      end
      t_rise = $realtime;
      high   = 1'b1;
    end
  end

  always @(negedge din) begin
    realtime w;  // not initialized here: a static variable takes its initializer once
    if (en) begin
      w      = $realtime - t_rise;
      t_fall = $realtime;
      if (!high) begin
        // a fall with no rise since en (the pin high at en: an error there)
      end
      else if (w > 200ns && w < 500ns) begin
        grb = {grb[22:0], 1'b0};
      end
      else if (w > 650ns && w < 950ns) begin
        grb = {grb[22:0], 1'b1};
      end
      else begin
        bad($sformatf("colour %0d, bit %0d of 24 (0: the first sent): high %0.3f us, %s",
                      rgb.size(), nbit, w / 1us, "not 0.2-0.5 or 0.65-0.95 us"));
      end
      if (high && ++nbit == 24) begin
        rgb.push_back({grb[15:8], grb[23:16], grb[7:0]});
        nbit = 0;
      end
      high = 1'b0;
    end
  end
endmodule : ws2812_rx

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
