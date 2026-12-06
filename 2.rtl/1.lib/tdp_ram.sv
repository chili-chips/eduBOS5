// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   True Dual-Port RAM
//==========================================================================

module tdp_ram #(
    parameter int DATA_WIDTH = 32,
    parameter int ADDR_WIDTH = 8,
    parameter int DEPTH      = (1 << ADDR_WIDTH)
) (
    input  logic                  clk,

    input  logic                  we_a,
    input  logic [ADDR_WIDTH-1:0] addr_a,
    input  logic [DATA_WIDTH-1:0] din_a,
    output logic [DATA_WIDTH-1:0] dout_a,

    input  logic                  we_b,
    input  logic [ADDR_WIDTH-1:0] addr_b,
    input  logic [DATA_WIDTH-1:0] din_b,
    output logic [DATA_WIDTH-1:0] dout_b
);
  logic [DATA_WIDTH-1:0] mem[DEPTH];

  // One plain always per port, not always_ff, by design (our RAM rule):
  // IEEE 1800-2017 9.2.2.4 forbids two processes to write a variable that
  // an always_ff writes, and a true dual-port RAM has two write ports. One
  // always_ff for both ports is legal, but Vivado then cannot infer a block
  // RAM and builds the whole array from flip-flops (Synth 8-4767: 32k flops
  // for 1k x 32). Two plain always blocks are the legal form, and the one in
  // the Vivado and Yosys true dual-port templates. Standalone slang (LintCrux)
  // rejects two always_ff; read_slang and simulators let them pass, so do not
  // "fix" this back.

  // Port A
  always @(posedge clk) begin
    if (we_a) begin
      mem[addr_a] <= din_a;
    end

    dout_a <= mem[addr_a];
  end

  // Port B
  always @(posedge clk) begin
    if (we_b) begin
      mem[addr_b] <= din_b;
    end

    dout_b <= mem[addr_b];
  end
endmodule

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
