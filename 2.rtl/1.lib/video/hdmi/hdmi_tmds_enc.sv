// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   TMDS encoder (DVI 1.0, section 3.2): one channel, one symbol per pixel
//   clock, registered.
//    - visible (blank 0): the 8 data bits become a 10-bit symbol with few
//      transitions (XOR or XNOR chain, bit 8 says which), and bit 9 inverts
//      the symbol when that keeps the line DC balanced. dc_bias counts the
//      running disparity (ones minus zeros) in units of 2.
//    - blanking (blank 1): one of the four control symbols, from ctl
//      (channel 0: {vsync, hsync}; channels 1 and 2: 0), and dc_bias
//      starts again from 0.
//==========================================================================

module hdmi_tmds_enc
  import hdmi_pkg::*;
(
    input  logic         clk,
    input  logic         srst_n,
    input  logic         blank,
    input  logic   [1:0] ctl,
    input  color_t       dat,

    output tmds_t        tmds
);

  logic [8:0] xored;  // the XOR chain of dat, bit 8 = 1
  logic [8:0] xnord;  // the XNOR chain of dat, bit 8 = 0
  logic [3:0] num_ones;  // ones in dat
  logic [8:0] qm;  // the chain with fewer transitions
  logic [8:0] qm_n;
  logic [3:0] disparity;  // (ones - zeros) / 2 of qm[7:0], two's complement
  logic [3:0] dc_bias;  // the running disparity / 2, two's complement
  logic [3:0] dc_bias_plus;
  logic [3:0] dc_bias_minus;

  // q[0] = d[0], then q[i] = d[i] XOR q[i-1] (or XNOR)
  function automatic logic [7:0] chain(color_t d, logic use_xnor);
    logic [7:0] q;
    q[0] = d[0];
    for (int i = 1; i < 8; i++) begin
      q[i] = d[i] ^ q[i-1] ^ use_xnor;
    end
    return q;
  endfunction : chain

  always_comb begin
    xored    = {1'b1, chain(dat, 1'b0)};
    xnord    = {1'b0, chain(dat, 1'b1)};

    num_ones = '0;
    for (int i = 0; i < 8; i++) begin
      num_ones = num_ones + 4'(dat[i]);
    end

    if ((num_ones > 4'd4) || ((num_ones == 4'd4) && (dat[0] == 1'b0))) begin
      qm = xnord;
    end
    else begin
      qm = xored;
    end
    qm_n      = ~qm;

    disparity = 4'd12;  // -4: ones - 4 = (ones - zeros) / 2
    for (int i = 0; i < 8; i++) begin
      disparity = disparity + 4'(qm[i]);
    end

    dc_bias_plus  = dc_bias + disparity;
    dc_bias_minus = dc_bias - disparity;
  end

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      dc_bias <= '0;
      tmds    <= 10'b11_0101_0100;
    end
    else if (blank == 1'b1) begin
      dc_bias <= '0;
      unique case (ctl)  // the control symbols: 7 or 8 transitions, a data symbol at most 5
        2'd0: begin
          tmds <= 10'b11_0101_0100;
        end
        2'd1: begin
          tmds <= 10'b00_1010_1011;
        end
        2'd2: begin
          tmds <= 10'b01_0101_0100;
        end
        2'd3: begin
          tmds <= 10'b10_1010_1011;
        end
        default: begin
          tmds <= 10'b11_0101_0100;
        end
      endcase
    end
    else if ((dc_bias == '0) || (disparity == '0)) begin  // no bias yet, or a balanced byte
      if (qm[8] == 1'b1) begin
        tmds    <= {2'b01, qm[7:0]};
        dc_bias <= dc_bias_plus;
      end
      else begin
        tmds    <= {2'b10, qm_n[7:0]};
        dc_bias <= dc_bias_minus;
      end
    end
    else if (dc_bias[3] == disparity[3]) begin  // both the same sign: invert
      tmds    <= {1'b1, qm[8], qm_n[7:0]};
      dc_bias <= dc_bias_minus + 4'(qm[8]);
    end
    else begin
      tmds    <= {1'b0, qm};
      dc_bias <= dc_bias_plus - 4'(qm_n[8]);
    end
  end

endmodule : hdmi_tmds_enc

// -----------------------------------------------------------------------------
// Project:     eduBOS5 HDMI labs
// Description: HDMI video on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
