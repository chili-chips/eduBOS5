// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A square wave for the I2S master, written into its FIFO in bursts, as
//   a CPU would: when the FIFO is down to LOW samples, it writes a sample a
//   clock until the FIFO is full.
//
//   The pitch: f Hz at R samples a second is a half period of R / 2f
//   samples, rarely a whole number (C4: 92.15). So each sample adds 2f to
//   acc; when acc reaches R, the wave flips and R comes off acc. What is
//   left over carries on to the next half period: runs of 92 and 93
//   samples, 92.15 on average. No rounding error piles up, the note is in
//   tune. f and R are in tenths of a Hz (note_dhz, RATE_DHZ).
//==========================================================================

module tone_source
  import i2s_pkg::*;
  import lab_14_pkg::*;
#(
    parameter int AW       = 5,       // the FIFO holds 2**AW samples
    parameter int LOW      = 16,      // refill at this level
    parameter int RATE_DHZ = 482_143  // the sample rate, tenths of a Hz
) (
    input  logic           clk,
    input  logic           srst_n,

    input  note_t          note,    // S1: which note
    input  vol_t           vol,     // S2: how loud

    input  logic    [AW:0] level,   // the FIFO
    input  logic           full,
    output logic           wr,
    output sample_t        wr_data
);

  localparam int ACC_W = $clog2(2 * RATE_DHZ);  // acc + step < 2R

  logic                    filling;  // a burst is on
  logic        [ACC_W-1:0] acc;  // the half period so far, in units of 2f
  logic        [ACC_W-1:0] step;  // 2f, a flop: the note changes seldom
  logic        [  ACC_W:0] sum;  // acc + 2f
  logic        [ACC_W+1:0] over;  // acc + 2f - R: not negative, the half period is over
  logic                    high;  // the wave's upper half
  logic signed [     15:0] amp;

  assign sum  = {1'b0, acc} + {1'b0, step};
  assign over = {1'b0, sum} - (ACC_W + 2)'(RATE_DHZ);
  assign amp  = amplitude(vol);
  assign wr   = filling & ~full;

  // the same sample left and right: the speaker plays the left one
  always_comb begin : _sample
    wr_data.left  = high ? amp : -amp;
    wr_data.right = wr_data.left;
  end : _sample

  always_ff @(negedge srst_n or posedge clk) begin : _burst
    if (srst_n == 1'b0) begin
      filling <= 1'b0;
    end
    else if (level <= (AW + 1)'(LOW)) begin
      filling <= 1'b1;
    end
    else if (full == 1'b1) begin
      filling <= 1'b0;
    end
  end : _burst

  always_ff @(negedge srst_n or posedge clk) begin : _step
    if (srst_n == 1'b0) begin
      step <= '0;
    end
    else begin
      step <= ACC_W'(2 * note_dhz(note));
    end
  end : _step

  always_ff @(negedge srst_n or posedge clk) begin : _wave
    if (srst_n == 1'b0) begin
      acc  <= '0;
      high <= 1'b1;
    end
    else if (wr == 1'b1) begin
      if (over[ACC_W+1] == 1'b0) begin  // R reached: flip, keep the rest
        acc  <= ACC_W'(over);
        high <= ~high;
      end
      else begin
        acc <= ACC_W'(sum);
      end
    end
  end : _wave

endmodule : tone_source

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------
