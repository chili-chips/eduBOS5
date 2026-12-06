// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   IMEM: the program memory, a dual-port block RAM, loaded at build time
//   (imem.INIT.vh, from the firmware build: 5.build/Makefile) and at run
//   time over the UART (uart.sv, 5.build/imem.UART.py).
//    - port A: the instruction fetch. Reads while rvld; the word comes a
//      clock after its address, as eduBOS5 expects
//    - port B: a UART write (we), or else a CPU data load from IMEM space
//      (constants, the initial .data image): its word on wrdat a clock later
//   The UART writes only while the CPU is held in reset (soc_cpu), and port
//   A does not read in a clock of a write: the two ports never meet.
//
//   A plain always, not always_ff: the initial block that loads the
//   program writes mem too (IEEE 1800, 9.2.2.4); the vendor RAM templates
//   have the same form.
//==========================================================================

module imem
  import soc_pkg::*;
#(
    parameter int NUM_WORDS = IMEM_WORDS
) (
    input  logic      clk,
    // port A: the fetch
    input  logic      rvld,
    input  soc_addr_t raddr,
    output soc_data_t rdat,
    // port B: a UART write, else a CPU data load
    input  logic      we,
    input  soc_addr_t waddr,
    input  soc_data_t wdat,
    output soc_data_t wrdat
);

  localparam int AW = $clog2(NUM_WORDS);

  soc_data_t          mem     [NUM_WORDS];
  logic      [AW-1:0] raddr_w;
  logic      [AW-1:0] waddr_w;
  logic [SOC_ADDRW-1-AW-SOC_ADDRL:0] NC_raddr, NC_waddr;  // beyond IMEM

  assign {NC_raddr, raddr_w} = raddr;
  assign {NC_waddr, waddr_w} = waddr;

  initial begin
    `include "imem.INIT.vh"
  end

  // no fetch in a clock of a UART write (the CPU is in reset then): the two
  // ports never meet, and the block RAM needs no logic for it
  always @(posedge clk) begin : _port_a
    if ((rvld == 1'b1) && (we == 1'b0)) begin
      rdat <= mem[raddr_w];
    end
  end : _port_a

  always @(posedge clk) begin : _port_b
    if (we == 1'b1) begin
      mem[waddr_w] <= wdat;
    end
    else begin
      wrdat <= mem[waddr_w];
    end
  end : _port_b

endmodule : imem

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
