// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 22, step 3: N multiply-accumulate lanes. N int8 weights times N
//   int8 inputs, then their sum, two clocks later:
//     clock 1  N products, into flops (the DSP blocks' own)
//     clock 2  an adder tree: pairs, then pairs of pairs; log2(N) adds
//              deep, into flops
//   A sum of N products needs log2(N) more bits than one product. The
//   MAC array adds the chunks of a row; step 4's instruction reuses this
//   block with N = 4.
//   The operands' widths are parameters: 8 bits here; 16-bit samples,
//   or a complex I/Q pair's halves, are the same circuit, wider.
//==========================================================================

module mac_dot
  import mac_pkg::*;
#(
    parameter int N  = 8,  // lanes: products a clock
    parameter int WW = 8,  // a weight's bits
    parameter int WX = 8   // an input's bits
) (
    input  logic                 clk,
    input  logic [N-1:0][WW-1:0] w,    // N weights, signed
    input  logic [N-1:0][WX-1:0] x,    // N inputs, signed
    output acc_t                 sum   // their dot product, two clocks later
);

  typedef logic signed [WW+WX-1:0] prod_t;  // a weight x an input

  typedef logic signed [WW+WX-1+$clog2(N):0] tree_t;  // a sum of N of them

  prod_t [N-1:0] p;

  always_ff @(posedge clk) begin : _products
    for (int l = 0; l < N; l++) begin
      p[l] <= $signed(w[l]) * $signed(x[l]);
    end
  end : _products

  // level by level: lane l adds lane l + step, then the step doubles
  function automatic tree_t tree(prod_t [N-1:0] v);
    tree_t s[N];
    for (int l = 0; l < N; l++) begin
      s[l] = tree_t'(v[l]);
    end
    for (int step = 1; step < N; step = step * 2) begin
      for (int l = 0; l + step < N; l = l + 2 * step) begin
        s[l] = s[l] + s[l+step];
      end
    end
    return s[0];
  endfunction

  always_ff @(posedge clk) begin : _sum
    sum <= acc_t'(tree(p));
  end : _sum

endmodule : mac_dot

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
