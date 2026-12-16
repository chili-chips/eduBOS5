// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 14, the I2S master: the numbers of the lab.
//
//   The sample rate comes from the 108 MHz clock by counting: a BCLK period
//   is 2 x BCLK_HALF clocks, a frame (one sample, left and right) is 32
//   BCLKs. 48 kHz would need BCLK_HALF = 35.156; it must be whole, so 35:
//
//     108 000 000 / (64 x 35) = 48 214.29 Hz, 0.45 % above 48 kHz
//
//   The tone source knows the true rate (rate_dhz), so its notes are in
//   tune all the same.
//==========================================================================

package lab_14_pkg;

  localparam int CLK_HZ  = 108_000_000;  // the system clock, fpga_pll's
  localparam int RATE_HZ = 48_000;       // the sample rate we ask for

  // clocks in half a BCLK period, the nearest whole number: 35
  function automatic int bclk_half(int clk_hz, int rate_hz);
    return (clk_hz + 32 * rate_hz) / (64 * rate_hz);
  endfunction

  // the sample rate we get, in tenths of a Hz, rounded: 482 143
  function automatic int rate_dhz(int clk_hz, int half);
    return (10 * clk_hz + 32 * half) / (64 * half);
  endfunction

  localparam int I2S_HALF = bclk_half(CLK_HZ, RATE_HZ);  // 35

  // one sample: 16 bits, two's complement, left and right. Packed left first,
  // so bit 31 is the left word's MSB: the first bit of a frame on the wire
  typedef struct packed {
    logic [15:0] left;   // [31:16]
    logic [15:0] right;  // [15:0]
  } sample_t;

  // the notes S1 steps through: C major, C4 to C5, in tenths of a Hz
  typedef logic [2:0] note_t;

  function automatic int note_dhz(input note_t n);
    int f;
    unique case (n)
      3'd0:    f = 2616;  // C4 (261.63 Hz)
      3'd1:    f = 2937;  // D4
      3'd2:    f = 3296;  // E4
      3'd3:    f = 3492;  // F4
      3'd4:    f = 3920;  // G4
      3'd5:    f = 4400;  // A4, the tuning fork: 440 Hz
      3'd6:    f = 4939;  // B4
      default: f = 5233;  // C5
    endcase
    return f;
  endfunction

  // the loudness S2 steps through: each step doubles the swing (+6 dB)
  typedef logic [1:0] vol_t;
  localparam vol_t VOL_START = 2'd1;

  function automatic logic signed [15:0] amplitude(input vol_t v);
    return 16'sd1024 <<< v;  // 1024, 2048, 4096, 8192: 3 % to 25 % of full scale
  endfunction

endpackage : lab_14_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------
