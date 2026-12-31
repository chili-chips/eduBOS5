// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// soc_cpu for the co-simulation: VProc (wyvernSemi) in place of eduBOS5,
// with the ports of 2.rtl/3.eduSOC/soc_cpu.EDUBOS5.sv. run-soc.sh (CPU=native or
// iss) puts this file in the RTL file list instead of that one; nothing
// else changes.
//
// VProc node 0 runs a program on the PC, and each of its loads and stores
// is a cycle on the buses here:
//   native  the firmware itself, compiled for the PC (native/cosim_hal.cpp)
//   iss     the rv32 ISS running the RV32IM firmware that IMEM holds
//           (iss/VUserMain0.cpp)
//
// Accesses go by address, as eduBOS5's do (soc_cpu.EDUBOS5.sv):
//   IMEM   reads: IMEM port B, a clock later; writes: dropped
//   DMEM   DMEM port A (dmem)
//   0xF    this model's own: the CPU's cycle counter, the clocks since the
//          CPU reset (+0 low, +4 high word); what rdcycle reads on eduBOS5
//   other  the fabric (bus)
//
// IMEM is the RTL's imem: the bench loads its program there, the UART
// loader writes it. At each release of the CPU reset this model copies it
// into the ISS's memory (edusoc_cosim_imem): the ISS runs what eduBOS5
// would.
//
// The CPU reset (the SoC's, or the UART loader's: cpu_rst_n) is VProc's
// interrupt bit 3: the ISS starts again at address 0, the native program
// at its main().
//
// VProc holds WE or RD until it takes the ack at a rising edge, and drops
// them at the next one: 'done' masks that clock, so an access is never
// made twice. The acks are formed at the falling edge, once the slaves'
// answers have settled (wireguard-fpga's soc_cpu.VPROC.sv).
//==========================================================================

module soc_cpu
  import soc_pkg::*;
  import edubos5_pkg::*;  // cfu_req_t, cfu_rsp_t
#(
    parameter int NUM_WORDS_IMEM = IMEM_WORDS,
    parameter int NODE           = 0,  // the VProc node: VUserMain<NODE>
    parameter bit PLUS_RTOS      = PLUS_RTOS_BUILD, // as soc_cpu.EDUBOS5.sv's; VProc takes no interrupts
    parameter bit PLUS_CFU       = 1'b0,            // VProc runs no custom-0: must be 0
    parameter bit PLUS_ICACHE    = 1'b0             // VProc fetches nothing: no cache
) (
    soc_if.MST       bus,        // the fabric
    soc_if.MST       dmem,       // DMEM port A
    input  imem_wr_t imem_wr,    // the UART loader's IMEM writes
    input  logic     cpu_rst_n,  // 0: the UART loader holds the CPU in reset
    input  logic     irq_timer,  // VProc takes no interrupts: not used
    input  logic     irq_ext,    // the same
    input  logic     halt,       // a debugger's request: VProc does not stop for it
    output logic     halted,     // VProc never halts
    output soc_addr_t fetch_addr,// VProc fetches no instructions: 0

    // PLUS_CFU: none on VProc
    output cfu_req_t cfu_req,
    input  cfu_rsp_t cfu_rsp = '0
);

  if (PLUS_CFU == 1'b1) begin : g_no_cfu
    $error("soc_cpu (VProc): no custom-0 unit; PLUS_CFU needs eduBOS5");
  end : g_no_cfu

  cfu_rsp_t NC_cfu_rsp;  // no unit: its answer is not used

  assign cfu_req    = '0;
  assign NC_cfu_rsp = cfu_rsp;

  import "DPI-C" function void edusoc_cosim_app(input string name);
  import "DPI-C" function void edusoc_cosim_imem(input int addr, input int data);

  localparam logic [3:0] CNT_PAGE = 4'hF;

  //--------------------------------------------------------
  // the CPU's reset, as in soc_cpu.EDUBOS5.sv: a flop, asserts at once with the SoC
  // reset, a clock after the loader's
  //--------------------------------------------------------
  logic cpu_arst_n;

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _cpu_rst
    if (bus.arst_n == 1'b0) begin
      cpu_arst_n <= 1'b0;
    end
    else begin
      cpu_arst_n <= cpu_rst_n;
    end
  end : _cpu_rst

  logic NC_halt;  // VProc runs on: no halt

  assign NC_halt    = halt;
  assign halted     = 1'b0;
  assign fetch_addr = '0;

  //--------------------------------------------------------
  // VProc's bus, decoded by address
  //--------------------------------------------------------
  logic        vp_we, vp_rd, vp_wack, vp_rack;
  logic [ 3:0] vp_be;
  logic [31:0] vp_addr, vp_wdat, vp_rdat;
  logic        done;  // the clock after an ack
  logic        acc;  // an access in progress
  logic is_imem, is_dmem, is_cnt, is_bus;

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _done
    if (bus.arst_n == 1'b0) begin
      done <= 1'b0;
    end
    else begin
      done <= vp_wack | vp_rack;
    end
  end : _done

  // no request while the CPU is in reset, as eduBOS5 (an access the
  // program had in flight is acked at once: the program then sees the reset)
  assign acc       = (vp_we | vp_rd) & ~done & cpu_arst_n;
  assign is_imem   = is_page(vp_addr[31:2], IMEM_PAGE);
  assign is_dmem   = is_page(vp_addr[31:2], DMEM_PAGE);
  assign is_cnt    = is_page(vp_addr[31:2], CNT_PAGE);
  assign is_bus    = ~is_imem & ~is_dmem & ~is_cnt;

  assign bus.vld   = acc & is_bus;
  assign bus.addr  = vp_addr[31:2];
  assign bus.we    = vp_be & {4{vp_we}};
  assign bus.wdat  = vp_wdat;

  assign dmem.vld  = acc & is_dmem;
  assign dmem.addr = vp_addr[31:2];
  assign dmem.we   = vp_be & {4{vp_we}};
  assign dmem.wdat = vp_wdat;

  //--------------------------------------------------------
  // IMEM reads and the counter: the answer a clock later
  //--------------------------------------------------------
  logic        loc_rdy;
  logic [63:0] cycle;
  soc_data_t   imem_rdat;

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _loc
    if (bus.arst_n == 1'b0) begin
      loc_rdy <= 1'b0;
    end
    else begin
      loc_rdy <= acc & vp_rd & (is_imem | is_cnt) & ~loc_rdy;
    end
  end : _loc

  always_ff @(negedge cpu_arst_n or posedge bus.clk) begin : _cycle
    if (cpu_arst_n == 1'b0) begin
      cycle <= '0;
    end
    else begin
      cycle <= cycle + 64'd1;
    end
  end : _cycle

  // the acks and the read data, once the answers have settled
  always @(negedge bus.clk) begin : _ack
    vp_wack = vp_we & ~done & (~cpu_arst_n | (is_bus & bus.rdy) | (is_dmem & dmem.rdy) |
                               is_imem | is_cnt);
    vp_rack = vp_rd & ~done & (~cpu_arst_n | (is_bus & bus.rdy) | (is_dmem & dmem.rdy) |
                               ((is_imem | is_cnt) & loc_rdy));
    vp_rdat = is_imem ? imem_rdat :
              is_cnt  ? (vp_addr[2] ? cycle[63:32] : cycle[31:0]) :
              is_dmem ? dmem.rdat : bus.rdat;
  end : _ack

  //--------------------------------------------------------
  // VProc
  //--------------------------------------------------------
  logic [3:0] vp_irq;

  assign vp_irq = {~cpu_arst_n, 3'b000};  // bit 3: the CPU reset

  VProc #(
      .INT_WIDTH     (4),
      .DISABLE_DELTA (1)
  ) u_vproc (
      .Clk            (bus.clk),
      .Addr           (vp_addr),
      .DataOut        (vp_wdat),
      .WE             (vp_we),
      .WRAck          (vp_wack),
      .BE             (vp_be),
      .DataIn         (vp_rdat),
      .RD             (vp_rd),
      .RDAck          (vp_rack),
      .Interrupt      (vp_irq),
      .Update         (  /*LINT:OK*/),  // no delta cycles
      .UpdateResponse (1'b0),
      .Node           (4'(NODE))
  );

  // the bench's +APP: the program the native CPU runs
  initial begin
    static string app = "main";
    void'($value$plusargs("APP=%s", app));
    edusoc_cosim_app(app);
  end

  //--------------------------------------------------------
  // IMEM, as in soc_cpu.EDUBOS5.sv: port B takes the UART loader's writes, else
  // this model's reads. Port A, the fetch, is not used
  //--------------------------------------------------------
  soc_addr_t imem_b_addr;
  soc_data_t NC_imem_rdat;

  assign imem_b_addr = imem_wr.we ? imem_wr.addr : vp_addr[31:2];

  imem #(
      .NUM_WORDS (NUM_WORDS_IMEM)
  ) u_imem (
      .clk   (bus.clk),
      .rvld  (1'b0),
      .raddr ('0),
      .rhalf (1'b0),          // words only: no RV32C here
      .rdat  (NC_imem_rdat),
      .we    (imem_wr.we),
      .lvld  (1'b0),
      .waddr (imem_b_addr),
      .wdat  (imem_wr.data),
      .wrdat (imem_rdat)
  );

  // the ISS runs what IMEM holds when the CPU reset lets go
  always @(posedge cpu_arst_n) begin : _imem_to_iss
    for (int i = 0; i < NUM_WORDS_IMEM; i++) begin
      edusoc_cosim_imem(i * 4, u_imem.mem[i]);
    end
  end : _imem_to_iss

  if (PLUS_ICACHE == 1'b1) begin : g_no_icache
    $error("soc_cpu (VProc): no instruction cache; PLUS_ICACHE needs eduBOS5");
  end : g_no_icache

endmodule : soc_cpu

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
