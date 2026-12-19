// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// An I2S receiver, as the MAX98357A sees the bus: DIN taken on each rising
// BCLK edge; LRCLK low the left word, high the right; a word starts a BCLK
// after its LRCLK edge, MSB first. At an LRCLK edge the bit just taken is
// the last one of the word before. The left words land in left[], the
// right ones in right[] (while PA_EN is high).
//==========================================================================

module i2s_rx (
    input logic bclk,
    input logic lrclk,
    input logic din,
    input logic pa_en
);
  logic signed [15:0] left[$];
  logic signed [15:0] right[$];
  logic        [31:0] sh = '0;
  logic               lr_d = 1'b0;
  int                 bclks = 0;  // in the current frame

  always @(posedge bclk) begin
    sh = {sh[30:0], din};
    if (lrclk !== lr_d) begin
      if (lr_d == 1'b0 && pa_en === 1'b1) begin  // the left word is complete
        left.push_back(sh[15:0]);
      end
      else if (lr_d == 1'b1 && pa_en === 1'b1 && right.size() < left.size()) begin  // its right
        right.push_back(sh[15:0]);
      end
      lr_d = lrclk;
    end
    bclks++;
  end
endmodule : i2s_rx

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
