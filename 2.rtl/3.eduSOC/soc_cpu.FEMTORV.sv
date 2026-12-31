// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The CPU of eduSOC, the FemtoRV build: FemtoRV32 "electron" (RV32IM,
//   Bruno Levy and Matthias Koch: 2.rtl/1.lib/femtorv) in eduBOS5's place.
//   It is module soc_cpu with soc_cpu.EDUBOS5.sv's ports, so a build takes one file
//   or the other: CPU=femtorv (lab 8's bonus, 1.labs/08.TetriSaraj-Bare).
//
//   FemtoRV has one memory port for fetches, loads and stores, and takes
//   3 clocks or more an instruction. Its port:
//    - a request is a strobe for one clock: mem_rstrb for a read,
//      mem_wmask (the byte enables) for a write
//    - mem_addr and mem_wdata hold until the core moves on
//    - from the next clock, the core waits while mem_rbusy or mem_wbusy
//   Its accesses go by address (soc_pkg), as eduBOS5's do:
//    - IMEM space: fetches and loads on IMEM port A, the word a clock
//      later; stores are dropped (the UART loader writes IMEM)
//    - DMEM space: DMEM port A, past the fabric
//    - the rest: the fabric (CSR, video, SDRAM, ...)
//   The strobe lasts a clock, but soc_if wants vld and we held until rdy:
//   pending and we_q hold them. Each read answers a clock after its strobe
//   or later, so its word is on rdat in the clock busy drops.
//
//   FemtoRV reads its cycle counter on any SYSTEM instruction: rdcycle
//   works, and bare-metal firmware needs no more. It has no interrupts,
//   traps, halt or custom-0: irq_timer, irq_ext, halt and cfu_rsp go
//   unused, halted stays 0. FreeRTOS (lab 9) needs eduBOS5.
//
//   Simulation: define BENCH, FemtoRV's own view. It starts x0 and the
//   cycle counter at 0, as the FPGA's configuration does.
//==========================================================================

module soc_cpu
  import soc_pkg::*;
  import edubos5_pkg::*;  // cfu_req_t, cfu_rsp_t
#(
    parameter int NUM_WORDS_IMEM = IMEM_WORDS,
    parameter bit PLUS_RTOS      = PLUS_RTOS_BUILD,  // eduBOS5 only: unused here
    parameter bit PLUS_CFU       = 1'b0,             // eduBOS5 only: must be 0
    parameter bit PLUS_ICACHE    = 1'b0              // eduBOS5 only: must be 0
) (
           soc_if.MST bus,        // the fabric
           soc_if.MST dmem,       // DMEM port A
    input  imem_wr_t  imem_wr,    // the UART loader's IMEM writes
    input  logic      cpu_rst_n,  // 0: the UART loader holds the CPU in reset
    input  logic      irq_timer,  // unused: FemtoRV has no interrupts
    input  logic      irq_ext,    // unused
    input  logic      halt,       // unused: FemtoRV does not stop
    output logic      halted,     // 0
    output soc_addr_t fetch_addr, // the core's address: its PC while it fetches

    // PLUS_CFU: none on FemtoRV
    output cfu_req_t cfu_req,
    input  cfu_rsp_t cfu_rsp = '0
);

  if (PLUS_CFU == 1'b1) begin : g_no_cfu
    $error("soc_cpu (FemtoRV): no custom-0 unit; PLUS_CFU needs eduBOS5");
  end : g_no_cfu
  if (PLUS_ICACHE == 1'b1) begin : g_no_icache
    $error("soc_cpu (FemtoRV): no instruction cache; PLUS_ICACHE needs eduBOS5");
  end : g_no_icache

  //--------------------------------------------------------
  // the core's port
  //--------------------------------------------------------
  logic      [31:0] mem_addr;
  soc_data_t        mem_wdata;
  soc_we_t          mem_wmask;
  soc_data_t        mem_rdata;
  logic             mem_rstrb;
  logic             mem_busy;  // the access is not done: rbusy and wbusy
  logic             cpu_arst_n;  // the core's reset
  logic      [ 1:0] NC_mem_addr;  // the byte offset: mem_wmask has it

  assign NC_mem_addr = mem_addr[1:0];

  //--------------------------------------------------------
  // an access, by address. mem_addr holds through it, so the
  // decode needs no flop
  //--------------------------------------------------------
  logic is_imem, is_dmem, is_bus;
  logic      start;  // the core's strobe: an access begins
  logic      pending;  // after the strobe, until its rdy
  logic      req;  // the access, from its strobe to its rdy
  soc_we_t   we_q;  // the strobe's byte enables, held
  soc_we_t   req_we;
  logic      imem_read;  // a fetch or a load from IMEM
  logic      imem_rdy;  // IMEM's word, a clock after the read
  logic      imem_store;  // dropped
  logic      rdy;
  soc_data_t imem_rdat;

  assign is_imem    = is_page(mem_addr[31:2], IMEM_PAGE);
  assign is_dmem    = is_page(mem_addr[31:2], DMEM_PAGE);
  assign is_bus     = ~is_imem & ~is_dmem;

  // FemtoRV's state is set on a clock edge (a synchronous reset), so
  // nothing goes out while it is in reset
  assign start      = (mem_rstrb | (|mem_wmask)) & cpu_arst_n;
  assign req        = start | pending;
  assign req_we     = start ? mem_wmask : we_q;
  assign imem_read  = start & is_imem & mem_rstrb;
  assign imem_store = start & is_imem & (|mem_wmask);

  assign dmem.vld   = req & is_dmem;
  assign dmem.addr  = mem_addr[31:2];
  assign dmem.we    = req_we;
  assign dmem.wdat  = mem_wdata;

  assign bus.vld    = req & is_bus;
  assign bus.addr   = mem_addr[31:2];
  assign bus.we     = req_we;
  assign bus.wdat   = mem_wdata;

  // a rdy counts only with its request
  assign rdy        = imem_rdy | imem_store | (dmem.vld & dmem.rdy) | (bus.vld & bus.rdy);
  assign mem_busy   = pending & ~rdy;

  always_comb begin : _rdata
    if (is_imem) begin
      mem_rdata = imem_rdat;
    end
    else if (is_dmem) begin
      mem_rdata = dmem.rdat;
    end
    else begin
      mem_rdata = bus.rdat;
    end
  end : _rdata

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _access
    if (bus.arst_n == 1'b0) begin
      pending  <= 1'b0;
      imem_rdy <= 1'b0;
      we_q     <= '0;
    end
    else begin
      pending  <= req & ~rdy;
      imem_rdy <= imem_read;
      if (start == 1'b1) begin
        we_q <= mem_wmask;
      end
    end
  end : _access

  //--------------------------------------------------------
  // the core's reset: the SoC reset, or the UART loader. A flop, as in
  // soc_cpu.EDUBOS5.sv: it asserts at once with the SoC reset, a clock after the
  // loader's; it releases on the clock
  //--------------------------------------------------------
  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _cpu_rst
    if (bus.arst_n == 1'b0) begin
      cpu_arst_n <= 1'b0;
    end
    else begin
      cpu_arst_n <= cpu_rst_n;
    end
  end : _cpu_rst

  //--------------------------------------------------------
  // FemtoRV32 electron, as upstream has it
  //--------------------------------------------------------
  FemtoRV32 #(
      .RESET_ADDR (32'h0000_0000),  // IMEM's first word, as eduBOS5
      .ADDR_WIDTH (32)              // the whole map: its default 24 drops the page
  ) u_cpu (
      .clk       (bus.clk),
      .mem_addr  (mem_addr),
      .mem_wdata (mem_wdata),
      .mem_wmask (mem_wmask),
      .mem_rdata (mem_rdata),
      .mem_rstrb (mem_rstrb),
      .mem_rbusy (mem_busy),
      .mem_wbusy (mem_busy),
      .reset     (cpu_arst_n)  // active low
  );

  assign fetch_addr = mem_addr[31:2];
  assign halted     = 1'b0;
  assign cfu_req    = '0;

  //--------------------------------------------------------
  // IMEM. Port A: the core's reads; port B: the UART's writes
  //--------------------------------------------------------
  imem #(
      .NUM_WORDS (NUM_WORDS_IMEM)
  ) u_imem (
      .clk   (bus.clk),
      .rvld  (imem_read),
      .raddr (mem_addr[31:2]),
      .rhalf (1'b0),            // words only: FemtoRV has no RV32C
      .rdat  (imem_rdat),
      .we    (imem_wr.we),
      .lvld  (1'b0),
      .waddr (imem_wr.addr),
      .wdat  (imem_wr.data),
      .wrdat (  /*LINT:OK*/)    // port B only writes here
  );

endmodule : soc_cpu

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
