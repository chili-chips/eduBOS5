// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 1: memory with preloaded patterns. A ROM holds 32 LED
//   patterns; a counter walks it, one pattern every 0.23 s. The slow
//   clock comes from two Gowin IP blocks, made with the IP Core Generator:
//
//     27 MHz -> Gowin_rPLL: CLKOUT 4.5 MHz (27 / 6), CLKOUTD 35.156 kHz
//               (CLKOUT / 128), lock
//            -> Gowin_CLKDIV: clk = 35.156 kHz / 4 = 8.789 kHz
//     clk: reset until the PLL locks, S1 -> synchronizer
//     counter -> ROM address (its top 5 bits) -> ROM -> LEDs
//==========================================================================

module cpu123_lab1 #(
    parameter int PATTERN_BITS = 11  // a pattern lasts 2**PATTERN_BITS clocks: 0.23 s (bench: 1)
) (
    input  logic       clk_27,   // 27 MHz oscillator
    input  logic       rst_btn,  // S1: 1 while pressed, restarts the patterns
    output logic [5:0] led_n     // LED0..LED5: 0 lights
);

  //-------------------------------------------------
  // Clocks: the PLL's divided output, divided again
  //-------------------------------------------------
  logic clk_pll;  // 35.156 kHz
  logic clk;  // 8.789 kHz: everything runs on it
  logic pll_lock;

  Gowin_rPLL u_pll (
      .clkout  (  /*LINT:OK*/),  // 4.5 MHz: not used
      .lock    (pll_lock),
      .clkoutd (clk_pll),
      .clkin   (clk_27)
  );

  Gowin_CLKDIV u_clkdiv (
      .clkout (clk),
      .hclkin (clk_pll),
      .resetn (1'b1)
  );

  //-------------------------------------------------
  // Reset: on at once when the PLL is not locked, off two clocks after it
  // locks; and while S1 is pressed, through a synchronizer
  //-------------------------------------------------
  logic no_lock;
  logic srst_n_pipe, srst_n;
  logic [1:0] s1_sync;
  logic       srst;

  assign no_lock = ~pll_lock;

  always_ff @(posedge no_lock or posedge clk) begin : _rst_sync
    if (no_lock == 1'b1) begin
      srst_n_pipe <= 1'b0;
      srst_n      <= 1'b0;
    end
    else begin
      srst_n_pipe <= 1'b1;
      srst_n      <= srst_n_pipe;
    end
  end : _rst_sync

  always_ff @(posedge clk) begin : _s1_sync
    if (srst_n == 1'b0) begin
      s1_sync <= '1;  // as if pressed: the reset holds until S1 is seen let go
    end
    else begin
      s1_sync <= {s1_sync[0], rst_btn};
    end
  end : _s1_sync

  assign srst = ~srst_n | s1_sync[1];

  //-------------------------------------------------
  // The counter: its top 5 bits are the ROM address
  //-------------------------------------------------
  logic [PATTERN_BITS+4:0] cnt;
  logic [             4:0] rom_addr;
  logic [             5:0] pattern;

  always_ff @(posedge clk) begin : _cnt
    if (srst == 1'b1) begin
      cnt <= '0;
    end
    else begin
      cnt <= cnt + 1'b1;
    end
  end : _cnt

  assign rom_addr = cnt[PATTERN_BITS+:5];

  ROM u_patterns (
      .clk    (clk),
      .ad_i   (rom_addr),
      .dout_o (pattern)
  );

  //-------------------------------------------------
  // LEDs: a flop at each pin
  //-------------------------------------------------
  always_ff @(posedge clk) begin : _led_pins
    if (srst == 1'b1) begin
      led_n <= '1;
    end
    else begin
      led_n <= ~pattern;
    end
  end : _led_pins

endmodule : cpu123_lab1

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 1: memory with preloaded patterns
// -----------------------------------------------------------------------------
