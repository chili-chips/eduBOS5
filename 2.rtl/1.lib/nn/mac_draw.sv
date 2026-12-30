// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 22, step 7: the draw, in the MAC array's output stage. The
//   Gumbel-max trick: each output (a logit in 1/16 bits) gets random
//   noise, and the largest wins. Its row is the drawn code: no weights,
//   no sum, no search, so the CPU reads one number, not 30.
//
//     clock 1  an output in: its noise from the ROM, by a random u
//     clock 2  16 x logit + noise against the best so far
//
//   u: xorshift32, a step an output. The CPU seeds it; the rng holds the
//   next u, so the noise reads it at once. gumbel.py makes the ROM
//   (gumbel_pkg); its C twin (composer_gumbel.c) draws the same rows.
//==========================================================================

module mac_draw
  import mac_pkg::*;
  import gumbel_pkg::*;  // entry(), noise(): from gumbel.py
(
    input  logic        arst_n,
    input  logic        clk,
    input  out_t        out,      // the array's outputs into R, one a clock at most
    input  logic        en,       // 1: draw from each layer into R
    input  logic        seed_we,  // one clock: a new seed
    input  logic [31:0] seed,     // never 0
    output logic        busy,     // an output still on its way
    output row_t        pick      // the drawn row of the last layer
);

  typedef logic signed [36:0] score_t;  // 16 x an int32 logit, plus noise

  //--------------------------------------
  // u, and its entry of the ROM
  //--------------------------------------
  function automatic logic [31:0] xorshift(logic [31:0] x);
    logic [31:0] y;
    y = x ^ (x << 13);
    y = y ^ (y >> 17);
    return y ^ (y << 5);
  endfunction

  logic   [31:0] rng;  // the next u
  logic          take;  // an output to draw from
  entry_t        addr;  // its noise in the ROM

  assign take = out.vld & en;
  assign addr = entry(rng);

  always_ff @(negedge arst_n or posedge clk) begin : _rng
    if (arst_n == 1'b0) begin
      rng <= xorshift(32'd1);
    end
    else if (seed_we == 1'b1) begin
      rng <= xorshift(seed);
    end
    else if (take == 1'b1) begin
      rng <= xorshift(rng);
    end
  end : _rng

  //--------------------------------------
  // Clock 1: the noise, and the output beside it
  //--------------------------------------
  noise_t g1  /* synthesis syn_romstyle = "block_rom" */;
  acc_t   y1;
  row_t   row1;
  logic   v1;

  // a ROM, a block RAM; its output register has a reset
  always_ff @(negedge arst_n or posedge clk) begin : _out1
    if (arst_n == 1'b0) begin
      g1   <= '0;
      y1   <= '0;
      row1 <= '0;
      v1   <= 1'b0;
    end
    else begin
      g1   <= noise(addr);
      y1   <= out.y;
      row1 <= out.row;
      v1   <= take;
    end
  end : _out1

  //--------------------------------------
  // Clock 2: the largest so far; the first row starts again
  //--------------------------------------
  score_t score;
  score_t best;

  assign score = (score_t'(y1) <<< 4) + score_t'(g1);
  assign busy  = v1;

  always_ff @(negedge arst_n or posedge clk) begin : _best
    if (arst_n == 1'b0) begin
      best <= '0;
      pick <= '0;
    end
    else if (v1 == 1'b1) begin
      if ((row1 == '0) || (score > best)) begin
        best <= score;
        pick <= row1;
      end
    end
  end : _best

endmodule : mac_draw

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
