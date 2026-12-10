// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A sound source for the models' example: a square wave on an I2S bus, as
// an amplifier like the MAX98357A takes it.
//   - BCLK: clk / 2; a frame of 32 BCLKs, a 16-bit slot a channel
//   - LRCLK low the left word, high the right; both words the same (mono)
//   - each word MSB first, a BCLK after its LRCLK edge; DOUT and LRCLK
//     change on BCLK's falling edge, the amplifier takes DOUT on its rising
//   - the tone: +LEVEL for HALF samples, then -LEVEL for HALF samples, so
//     clk / 64 / (2 x HALF) Hz
//==========================================================================

module tone_i2s #(
    parameter int          HALF  = 10,       // samples a half period, 2 or more
    parameter logic [15:0] LEVEL = 16'd4000  // the amplitude
) (
    input  logic clk,
    input  logic arst_n,
    output logic bclk,
    output logic lrclk,
    output logic dout
);

  localparam int HW = $clog2(HALF);

  logic [   4:0] bit_n;  // the BCLK of the frame, from its LRCLK falling edge
  logic [   4:0] bit_nx;
  logic [HW-1:0] smp;  // samples in this half period
  logic          neg;  // the low half of the wave
  logic [  15:0] sh;  // the word, still to send

  assign bit_nx = bit_n + 5'd1;

  // BCLK, the frame's bit count, the wave; all on BCLK's falling edge
  always_ff @(negedge arst_n or posedge clk) begin : _ctl
    if (arst_n == 1'b0) begin
      bclk  <= 1'b0;
      lrclk <= 1'b0;
      bit_n <= '0;
      smp   <= '0;
      neg   <= 1'b0;
    end
    else begin
      bclk <= ~bclk;
      if (bclk == 1'b1) begin
        bit_n <= bit_nx;
        lrclk <= bit_nx[4];
        if (bit_nx == 5'd0) begin  // a new frame: the next sample
          if (smp == HW'(HALF - 1)) begin
            smp <= '0;
            neg <= ~neg;
          end
          else begin
            smp <= smp + HW'(1);
          end
        end
      end
    end
  end : _ctl

  // the data: the word's MSB a BCLK after LRCLK changes, then the rest
  always_ff @(posedge clk) begin : _data
    if (bclk == 1'b1) begin
      if (bit_nx[3:0] == 4'd1) begin
        {dout, sh} <= {(neg == 1'b1) ? -LEVEL : LEVEL, 1'b0};
      end
      else begin
        {dout, sh} <= {sh, 1'b0};
      end
    end
  end : _data

endmodule : tone_i2s

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
