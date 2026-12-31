// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 14, bench: the I2S rules, checked at the pins, and the frames they
// carry. It samples the pins at each rising edge of the master's clock
// (clk), so it counts in clocks:
//   - BCLK: each half period exactly BCLK_HALF clocks
//   - LRCK and DATA change only together with a falling BCLK edge (the
//     receiver takes them on the rising one)
//   - LRCK: 16 BCLKs low, 16 high; a frame exactly 64 x BCLK_HALF clocks
//   - each word: 16 bits, MSB first, starting one BCLK after its LRCK
//     edge (I2S); decoded into frames[$], {left, right}, in order
// errors counts what breaks a rule; the first few are printed.
//==========================================================================

module i2s_check
  import i2s_pkg::*;
  import lab_14_pkg::*;
#(
    parameter int BCLK_HALF = 35
) (
    input logic clk,
    input logic rst_n,  // 0: the master is in reset; nothing checked before the first
    input logic bclk,
    input logic lrck,
    input logic sdata
);

  sample_t     frames  [$];  // decoded: left and right
  int          errors = 0;
  int          n_frames = 0;

  logic        b_q = 1'b0;  // the pins at the clock before
  logic        l_q = 1'b0;
  logic        d_q = 1'b0;
  logic        l_rise = 1'b0;  // LRCK at the last rising BCLK edge
  logic [31:0] sh = '0;  // the bits so far, the last at bit 0
  logic [15:0] left = '0;
  int          bits = 0;  // bits since the last word ended
  bit          have_left = 1'b0;  // a whole left word in this frame
  int          half = -1;  // clocks since the last BCLK edge (-1: none yet)
  int          rises = -1;  // rising BCLK edges since the last LRCK edge
  int          frame = -1;  // clocks since the last LRCK fall
  bit          on = 1'b0;  // the first BCLK edge was seen
  bit          was_reset = 1'b0;  // rst_n seen low: before it, power-up noise

  function automatic void fail(input string what);
    errors++;
    if (errors <= 5) begin
      $display("ERROR %t: i2s_check: %s", $realtime, what);
    end
  endfunction

  always @(posedge clk) begin : _pins
    logic b, l, d;
    b = bclk;
    l = lrck;
    d = sdata;
    was_reset = was_reset | (rst_n === 1'b0);
    if ((rst_n !== 1'b1) || !was_reset) begin
      half = -1;
      rises = -1;
      frame = -1;
      on = 1'b0;
      bits = 0;
      have_left = 1'b0;
      l_rise = l;
      b_q = b;  // no edge seen in the reset
      l_q = l;
      d_q = d;
    end
    if (half >= 0) begin
      half++;
    end
    if (frame >= 0) begin
      frame++;
    end

    // BCLK: the half period
    if (b !== b_q) begin
      if (on && (half != BCLK_HALF)) begin
        fail($sformatf("a BCLK half period of %0d clocks, want %0d", half, BCLK_HALF));
      end
      half = 0;
      on   = 1'b1;
    end

    // LRCK and DATA: change only with BCLK's fall
    if (on && ((l !== l_q) || (d !== d_q)) && !((b_q === 1'b1) && (b === 1'b0))) begin
      fail($sformatf("%s changed, but BCLK did not fall (BCLK %b -> %b)",
                     (l !== l_q) ? "LRCK" : "DATA", b_q, b));
    end

    // LRCK: 16 BCLKs a word, 32 a frame
    if (on && (l !== l_q)) begin
      if ((rises >= 0) && (rises != 16)) begin
        fail($sformatf("LRCK steady for %0d BCLKs, want 16", rises));
      end
      rises = 0;
      if (l === 1'b0) begin
        if ((frame >= 0) && (frame != 64 * BCLK_HALF)) begin
          fail($sformatf("a frame of %0d clocks, want %0d", frame, 64 * BCLK_HALF));
        end
        frame = 0;
      end
    end

    // a rising edge: take the bit. When LRCK has changed since the last
    // rising edge, this bit is the last of the word before
    if ((b === 1'b1) && (b_q === 1'b0)) begin
      if (rises >= 0) begin
        rises++;
      end
      sh = {sh[30:0], d === 1'b1};
      bits++;
      if (l !== l_rise) begin
        if (l === 1'b1) begin  // the left word is complete
          left      = sh[15:0];
          // the first one: from the reset, LRCK low; also the BCLK before it
          have_left = (bits == 16) || ((n_frames == 0) && (bits == 17));
        end
        else begin  // the right word: the frame is complete
          if (have_left && (bits == 16)) begin
            frames.push_back({left, sh[15:0]});
            n_frames++;
          end
          else if (n_frames > 0) begin
            fail($sformatf("a word of %0d bits, want 16", bits));
          end
          have_left = 1'b0;
        end
        bits = 0;
      end
      l_rise = l;
    end

    b_q = b;
    l_q = l;
    d_q = d;
  end : _pins

endmodule : i2s_check

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------
