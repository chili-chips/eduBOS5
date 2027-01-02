// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 4: a room, by Schroeder (1962). Four combs side by side,
// each an echo of 30 to 44 ms fed back; then two all-passes in a row, 5.0
// and 1.7 ms, which multiply the echoes and keep the loudness of every
// pitch. The delays have no common divisor to speak of: the echoes of one
// fall between those of the others.
//
//   comb      v = x / 4 + g v[-D];   out: v[-D]
//   all-pass  v = x + g v[-D];       out: v[-D] - g v
//
// One memory, one multiplier, one delay after the other. Each product
// rounds towards 0, so the tail ends in silence.
//==========================================================================

module effect_reverb
  import effects_pkg::*;
(
    input  logic    clk,
    input  logic    srst_n,
    output logic    ready,

    input  logic    vld,
    input  sample_t x,
    output logic    done,    // one clock: y is new
    output sample_t y
);

  localparam int AW = 12;

  // R_READ to R_STORE for each delay; the last two for the all-passes only
  typedef enum logic [2:0] {
    R_IDLE  = 3'd0,
    R_READ  = 3'd1,  // the memory reads v[-D]
    R_MUL   = 3'd2,  // g x v[-D]
    R_ADD   = 3'd3,  // v
    R_STORE = 3'd4,  // v into the memory; g x v
    R_OUT   = 3'd5   // v[-D] - g v
  } state_t;

  state_t               state;
  logic        [   2:0] k;  // the delay
  sample_t              q;  // v[-D]
  sample_t              o;  // the same, kept
  sample_t              v;
  sample_t              in;  // the all-passes' input
  logic signed [  19:0] sum;  // of the combs
  logic signed [  15:0] a;  // the multiplier
  logic signed [  31:0] prod;
  sample_t              gv;  // the product / 32768, towards 0
  logic                 ap;  // an all-pass
  logic        [AW-1:0] base;

  logic          line_we;
  logic [AW-1:0] rd_tap;
  assign         line_we = state == R_STORE;
  assign         rd_tap  = base + AW'(REV_D[k]);

  delay_line #(
      .AW (AW)
  ) u_line (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (ready),
      .next   (vld),
      .we     (line_we),
      .wr_tap (base),
      .wdat   (v),
      .rd_tap (rd_tap),
      .rdat   (q)
  );

  assign ap   = (k >= 3'd4);
  assign base = AW'(REV_B[k]);
  assign a    = (state == R_MUL) ? q : v;
  assign gv   = sample_t'((prod + (prod[31] ? 32'sd32767 : 32'sd0)) >>> 15);

  always_ff @(negedge srst_n or posedge clk) begin : _reverb
    if (srst_n == 1'b0) begin
      state <= R_IDLE;
      k     <= '0;
      o     <= '0;
      v     <= '0;
      in    <= '0;
      sum   <= '0;
      prod  <= '0;
      done  <= 1'b0;
      y     <= '0;
    end
    else begin
      done <= 1'b0;
      if ((state == R_MUL) || (state == R_STORE)) begin
        prod <= a * REV_G[k];
      end
      unique case (state)
        R_IDLE: begin
          k   <= '0;
          sum <= '0;
          if (vld == 1'b1) begin
            state <= R_READ;
          end
        end
        R_READ: state <= R_MUL;
        R_MUL:  state <= R_ADD;
        R_ADD: begin
          // x / 4, floor: under 1 LSB low, once, outside the loop
          v     <= clip((ap ? 20'(in) : 20'(x >>> 2)) + 20'(gv));
          state <= R_STORE;
        end
        R_STORE: begin
          o     <= q;
          sum   <= sum + 20'(q);
          state <= R_OUT;
        end
        default: begin  // R_OUT
          // the combs' sum / 2, floor: into the all-passes, not fed back
          in    <= ap ? clip(20'(o) - 20'(gv)) : clip(sum >>> 1);
          k     <= k + 1'b1;
          state <= R_READ;
          if (k == 3'(REV_N - 1)) begin  // the room and half of the sound itself
            // x / 2, floor: under 1 LSB low, once
            y     <= clip(20'(x >>> 1) + 20'(o) - 20'(gv));
            k     <= '0;  // k stays a delay: 0 to REV_N - 1
            done  <= 1'b1;
            state <= R_IDLE;
          end
        end
      endcase
    end
  end : _reverb

endmodule : effect_reverb

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
