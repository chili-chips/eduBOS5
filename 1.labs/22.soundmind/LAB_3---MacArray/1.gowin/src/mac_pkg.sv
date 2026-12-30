// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 22, step 3: the MAC array's sizes, types and bus map.
//
//   A dense layer, one output (a row) at a time:
//     sum  = w[row][0] * x[0] + ... + w[row][cols-1] * x[cols-1]
//     out  = (sum * mul + bias) >> shift, rounded, then clamped to lo..hi
//   int8 weights and inputs, int32 sums and outputs, as step 1's C.
//   N lanes take N weights and N inputs a clock: a chunk.
//
//   The CPU's page 6, bits 18:16 pick the window, word addresses inside:
//     0x6000_0000  CSR  the registers (mac.rdl)
//     0x6001_0000  W    the weights, 8 KB, block RAM: rows of chunks,
//                       byte 0 of a word is its lowest lane; write only
//     0x6002_0000  P    each output's bias (even word) and mul (odd),
//                       64 entries; write only
//     0x6003_0000  X    the inputs, 160 bytes, int8; bytes or words;
//                       write only
//     0x6004_0000  R    the outputs, 64 words, int32; read only
//   The bus waits while a layer runs, except for a register read.
//==========================================================================

package mac_pkg;

  //--------------------------------------
  // Sizes
  //--------------------------------------
  localparam int W_BYTES  = 8192;  // the weights: the composer's 5 KB, in 4 block RAMs
  localparam int X_BYTES  = 160;   // the inputs: 128 in and 32 out
  localparam int ROWS_MAX = 64;    // outputs a layer; entries of P and R

  //--------------------------------------
  // Numbers
  //--------------------------------------
  typedef logic signed [7:0] q8_t;  // a weight or an input: int8

  typedef logic signed [31:0] acc_t;  // a sum or an output: int32

  typedef logic signed [15:0] mul_t;  // an output's scale

  typedef logic signed [47:0] scaled_t;  // a sum times its scale

  typedef logic signed [48:0] wide_t;  // and its bias: no overflow

  //--------------------------------------
  // Counts and addresses
  //--------------------------------------
  typedef logic [10:0] chunk_t;  // a chunk of W: N = 4 has 2048

  typedef logic [5:0] nchunks_t;  // chunks a row: 1 to 40

  typedef logic [6:0] nrows_t;  // rows a layer: 1 to 64

  typedef logic [5:0] row_t;  // a row, or an entry of P or R

  typedef logic [7:0] xaddr_t;  // a byte of X

  typedef logic [4:0] shift_t;

  typedef logic [31:0] clocks_t;  // the clocks layers ran

  //--------------------------------------
  // The bus map: bits 18:16 of the address
  //--------------------------------------
  typedef enum logic [2:0] {
    WIN_CSR = 3'd0,
    WIN_W   = 3'd1,
    WIN_P   = 3'd2,
    WIN_X   = 3'd3,
    WIN_R   = 3'd4
  } win_e;

  //--------------------------------------
  // A layer, as the registers hold it
  //--------------------------------------
  typedef struct packed {
    chunk_t   w_base;  // [115:105] its first row in W
    nrows_t   rows;    // [104:98] outputs
    nchunks_t chunks;  // [97:92] chunks a row
    xaddr_t   x_in;    // [91:84] its first input in X: a multiple of N
    xaddr_t   x_out;   // [83:76] its first output in X, when to_x
    logic     to_x;    // [75]    1: the outputs into X, int8; 0: into R, int32
    row_t     p_base;  // [74:69] its first output's entry in P
    shift_t   shift;   // [68:64]
    acc_t     lo;      // [63:32] the clamp
    acc_t     hi;      // [31:0]
  } layer_t;

  //--------------------------------------
  // The CPU's write into W, P or X: one word
  //--------------------------------------
  typedef struct packed {
    logic        w;     // [49]   into W
    logic        p;     // [48]   into P
    logic        x;     // [47]   into X
    logic [10:0] word;  // [46:36] inside that window
    logic [3:0]  be;    // [35:32] X: its bytes
    logic [31:0] data;  // [31:0]
  } mem_wr_t;

  //--------------------------------------
  // Step 6: X as a ring, for a sliding window (mac_array's RING)
  //--------------------------------------
  typedef struct packed {
    logic [3:0]  log2;  // [12:9] its bytes, log2: 0 off, else N to 128
    logic        push;  // [8]    one clock: a new sample in, then the layer runs
    q8_t sample;        // [7:0]  that sample
  } ring_t;

  //--------------------------------------
  // Step 7: each output as it leaves the array, for the draw
  //--------------------------------------
  typedef struct packed {
    logic vld;  // [38]
    row_t row;  // [37:32] its row in the layer
    acc_t y;    // [31:0] its value, as into R
  } out_t;

  //--------------------------------------
  // A chunk on its way down the pipeline
  //--------------------------------------
  typedef struct packed {
    logic vld;    // [8]
    logic first;  // [7]   its row's first chunk: the sum starts again
    logic last;   // [6]   its row's last: the sum is done
    row_t row;    // [5:0]
  } tag_t;

  // a row's output on its way: from clock 4 on
  typedef struct packed {
    logic vld;  // [6]
    row_t row;  // [5:0]
  } out_tag_t;

  //--------------------------------------
  // (m + bias) >> shift, rounded half up: half a step added first.
  // Rounded, not floored: a floor pulls every output down by half a step.
  // Wide enough for any m and bias: the same as the C, as long as its
  // int32 does not overflow. The bias with its half step, a clock before
  // the sum: one add, then the shift, each a clock of its own
  //--------------------------------------
  function automatic wide_t bias_round(acc_t bias, shift_t shift);
    wide_t half;
    half = '0;
    if (shift != '0) begin
      half = wide_t'(1) <<< (shift - 1'b1);
    end
    return wide_t'(bias) + half;
  endfunction

  // v, kept inside lo..hi
  function automatic acc_t clamp(wide_t v, acc_t lo, acc_t hi);
    acc_t out;
    if (v < wide_t'(lo)) begin
      out = lo;
    end
    else if (v > wide_t'(hi)) begin
      out = hi;
    end
    else begin
      out = acc_t'(v);
    end
    return out;
  endfunction

endpackage : mac_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
