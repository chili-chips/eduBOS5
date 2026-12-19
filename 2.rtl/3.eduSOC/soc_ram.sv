// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   DMEM: the data memory, a dual-port block RAM.
//    - port A: the CPU's loads and stores (soc_cpu), direct
//    - port B: the fabric (soc_fabric), for the UART bus master
//   On each port a write is ready in its clock, a read a clock later.
//
//   One 8-bit RAM per byte lane, each with its own write enable: the
//   byte-write form of a 32-bit RAM does not map to Gowin block RAM in every
//   design. Each port writes, or else reads (the GW2A dual port has no
//   read-before-write); its read data are not looked at after a write.
//
//   A plain always per port, not always_ff: both write mem, and IEEE 1800
//   (9.2.2.4) allows only one always_ff to write a variable. It is Gowin's
//   dual-port template, normal mode (SUG949 p.54-56).
//
//   BEWARE: one port reading a word while the other writes it, in the same
//   clock, is not allowed in Gowin block RAM (UG285 p.6): the read data are
//   undefined. SystemVerilog says the read returns the old data, and Yosys
//   keeps that meaning: no block RAM of Gowin, ECP5 or GateMate promises it,
//   so without help synth_gowin (Apicula) builds DMEM from 32 Kbit of flops
//   (yosys#6687).
//   (* no_rw_check *) tells Yosys the collision result does not matter, as
//   in the hardware: each lane is then one DPX9B. One always block for both
//   ports does not help. Gowin EDA and simulators ignore the attribute.
//==========================================================================

module soc_ram
  import soc_pkg::*;
#(
    parameter int NUM_WORDS = DMEM_WORDS
) (
    soc_if.SLV cpu,    // port A
    soc_if.SLV fabric  // port B
);

  localparam int AW = $clog2(NUM_WORDS);

  logic [AW-1:0] addr_a, addr_b;
  logic write_a, write_b;  // the request is a write
  logic rdy_rd_a, rdy_rd_b;  // a read's ready, a clock after its request
  soc_we_t we_a, we_b;

  assign addr_a  = cpu.addr[AW+SOC_ADDRL-1:SOC_ADDRL];
  assign addr_b  = fabric.addr[AW+SOC_ADDRL-1:SOC_ADDRL];
  assign write_a = cpu.vld & (|cpu.we);
  assign write_b = fabric.vld & (|fabric.we);
  assign we_a    = write_a ? cpu.we    : '0;
  assign we_b    = write_b ? fabric.we : '0;

  always_ff @(negedge cpu.arst_n or posedge cpu.clk) begin
    if (cpu.arst_n == 1'b0) begin
      rdy_rd_a <= 1'b0;
      rdy_rd_b <= 1'b0;
    end
    else begin
      rdy_rd_a <= cpu.vld & ~write_a & ~cpu.rdy;
      rdy_rd_b <= fabric.vld & ~write_b & ~fabric.rdy;
    end
  end

  assign cpu.rdy    = write_a | rdy_rd_a;
  assign fabric.rdy = write_b | rdy_rd_b;

  for (genvar i = 0; i < SOC_BYTES; i++) begin : g_lane
    // BEWARE (header): without no_rw_check, Yosys builds it from flops
    (* no_rw_check *)
    logic [7:0] mem    [NUM_WORDS];
    logic [7:0] rdat_a;
    logic [7:0] rdat_b;

    always @(posedge cpu.clk) begin : _port_a
      if (we_a[i] == 1'b1) begin
        mem[addr_a] <= cpu.wdat[i*8+:8];
      end
      else begin
        rdat_a <= mem[addr_a];
      end
    end : _port_a

    always @(posedge cpu.clk) begin : _port_b
      if (we_b[i] == 1'b1) begin
        mem[addr_b] <= fabric.wdat[i*8+:8];
      end
      else begin
        rdat_b <= mem[addr_b];
      end
    end : _port_b

    assign cpu.rdat[i*8+:8]    = rdat_a;
    assign fabric.rdat[i*8+:8] = rdat_b;
  end : g_lane

endmodule : soc_ram

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
