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
//   One 32-bit RAM with a write enable per byte. Gowin's block RAM has them:
//   a DPB of 1024 x 16 takes two (ADA[1:0], ADB[1:0]). So 4 KB fits in 2
//   DPB, where a RAM per byte lane takes 4, each half empty.
//   Write each byte as a part-select, mem[a][i*8+:8], as here: Gowin EDA
//   builds a packed array of bytes, mem[a][i], from flops.
//   Each port writes, or else reads (the GW2A dual port has no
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
//   in the hardware: DMEM is then 2 DPX9B. One always block for both
//   ports does not help. Gowin EDA and simulators ignore the attribute.
//   So the ports never meet on a word when one writes. An idle port reads
//   away from the other (addr_a, addr_b below). A CPU and a fabric request
//   on one word, one a write: the fabric waits (hold_b below).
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

  logic [AW-1:0] word_a, word_b;  // the words the requests name
  logic [AW-1:0] addr_a, addr_b;  // the words the ports read or write
  logic hold_b;  // the fabric waits this clock: the CPU is on its word
  logic go_b;  // port B serves the fabric's request
  logic write_a, write_b;  // the port writes
  logic rdy_rd_a, rdy_rd_b;  // a read's ready, a clock after its request
  soc_we_t we_a, we_b;

  // the word half the RAM away: never the one given
  function automatic logic [AW-1:0] far_word(input logic [AW-1:0] w);
    return {~w[AW-1], w[AW-2:0]};
  endfunction

  // A port reads in every clock it does not write, also with no request.
  // An idle read on the word the other port writes is the collision of the
  // BEWARE note, and such a clash can spoil more than the read data. So an
  // idle port reads the word half the RAM away from the other's request.
  // The CPU's address moves every clock, so port A needs it as much as B.
  assign word_a  = cpu.addr[AW+SOC_ADDRL-1:SOC_ADDRL];
  assign word_b  = fabric.addr[AW+SOC_ADDRL-1:SOC_ADDRL];

  // Both requests on one word, one a write: the BEWARE collision again.
  // The CPU goes first, as it cannot wait. The fabric waits: no write, no
  // ready, its port reads away as if idle. It keeps vld, so it retries next
  // clock. A read already done (its ready clock) still answers.
  assign hold_b  = cpu.vld & fabric.vld & (word_a == word_b) & ((|cpu.we) | (|fabric.we));
  assign go_b    = fabric.vld & ~hold_b;

  assign addr_a  = cpu.vld ? word_a : far_word(word_b);
  assign addr_b  = go_b    ? word_b : far_word(word_a);
  assign write_a = cpu.vld & (|cpu.we);
  assign write_b = go_b & (|fabric.we);
  assign we_a    = write_a ? cpu.we    : '0;
  assign we_b    = write_b ? fabric.we : '0;

  always_ff @(negedge cpu.arst_n or posedge cpu.clk) begin
    if (cpu.arst_n == 1'b0) begin
      rdy_rd_a <= 1'b0;
      rdy_rd_b <= 1'b0;
    end
    else begin
      rdy_rd_a <= cpu.vld & ~write_a & ~cpu.rdy;
      rdy_rd_b <= go_b & ~write_b & ~fabric.rdy;
    end
  end

  assign cpu.rdy    = write_a | rdy_rd_a;
  assign fabric.rdy = write_b | rdy_rd_b;

  // BEWARE (header): without no_rw_check, Yosys builds it from flops
  (* no_rw_check *)
  soc_data_t mem[NUM_WORDS];
  soc_data_t rdat_a, rdat_b;

  // a write: the bytes of we, as part-selects (header); else a read
  always @(posedge cpu.clk) begin : _port_a
    if (write_a == 1'b1) begin
      for (int i = 0; i < SOC_BYTES; i++) begin
        if (we_a[i] == 1'b1) begin
          mem[addr_a][i*8+:8] <= cpu.wdat[i*8+:8];
        end
      end
    end
    else begin
      rdat_a <= mem[addr_a];
    end
  end : _port_a

  always @(posedge cpu.clk) begin : _port_b
    if (write_b == 1'b1) begin
      for (int i = 0; i < SOC_BYTES; i++) begin
        if (we_b[i] == 1'b1) begin
          mem[addr_b][i*8+:8] <= fabric.wdat[i*8+:8];
        end
      end
    end
    else begin
      rdat_b <= mem[addr_b];
    end
  end : _port_b

  assign cpu.rdat    = rdat_a;
  assign fabric.rdat = rdat_b;

endmodule : soc_ram

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
