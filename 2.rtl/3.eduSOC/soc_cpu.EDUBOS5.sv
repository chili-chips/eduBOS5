// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The CPU of eduSOC: eduBOS5 (RV32IM, Zicntr, 3-state) with its program
//   memory (IMEM). eduBOS5 is Harvard: it fetches on IMEM port A, which
//   answers in one clock. Its loads and stores go by address (soc_pkg):
//    - IMEM space: loads from IMEM port B (constants, the .data image);
//      stores are dropped (IMEM is written by the UART loader and the
//      cache's fills only)
//    - DMEM space: DMEM port A (soc_ram), direct, past the fabric
//    - the rest: the fabric (CSR, SDRAM, ...), which answers every address
//
//   The UART loader writes IMEM (imem_wr) while it holds the CPU in reset
//   (cpu_rst_n low); the CPU starts at address 0 when it lets go.
//
//   eduBOS5 options: the 3-state core (PLUS_3STG: 108 MHz on the
//   GW2AR-18; the 2-state core does not make it), RV32M with one 33x33 multiply
//   (a Gowin DSP), the Zicntr counters, stores that wait for their rdy (the
//   fabric takes several clocks). Firmware: -march=rv32im_zicsr_zicntr.
//   PLUS_RVC_BUILD (soc_pkg) adds RV32C: the firmware gets C too, and
//   IMEM holds halfwords, so the core fetches at any 2-byte address.
//   PLUS_RTOS (eduBOS5's PLUS_IRQ): the machine CSRs, ecall, mret and
//   the interrupts irq_timer (mtimer) and irq_ext, what FreeRTOS needs.
//   Any other SYSTEM instruction halts the core (halted): it stops for good,
//   until the next reset. PLUS_CFU: custom-0 instructions
//   go to a unit outside, on cfu_req and cfu_rsp (lab 22, step 4); without
//   it they halt the core too.
//
//   PLUS_ICACHE (soc_pkg's PLUS_ICACHE_BUILD): code in the SDRAM page runs
//   through an instruction cache (icache, lab 18 of CPU123). Its lines live
//   in IMEM's top ICACHE_KB, so the core fetches from IMEM alone: from the
//   SDRAM page, IMEM reads the line's slot, the cache its tag. A miss holds
//   the core (imem_rdy low) while the cache fills the line over the core's
//   own bus port, when the core has no request on it, and writes it into
//   IMEM, as the UART loader does. 0: no cache.
//
//   A debugger (fCAPZ: soc_fcapz) stops the core with halt and
//   sees halted, and watches fetch_addr, the address of the instruction
//   being fetched (a byte address). halt tied low: the core runs.
//==========================================================================

module soc_cpu
  import soc_pkg::*;
  import edubos5_pkg::*;  // cfu_req_t, cfu_rsp_t
#(
    parameter int NUM_WORDS_IMEM = IMEM_WORDS,
    parameter bit PLUS_RTOS      = PLUS_RTOS_BUILD,  // 1: traps and interrupts (FreeRTOS)
    parameter bit PLUS_CFU       = 1'b0,             // 1: custom-0 to a unit on cfu_req, cfu_rsp

    // 1: an instruction cache for the code in the SDRAM page; its size and line
    parameter bit PLUS_ICACHE = PLUS_ICACHE_BUILD,
    parameter int ICACHE_KB   = ICACHE_KB_BUILD,    // 1, 2, 4 or 8
    parameter int ICACHE_LINE = ICACHE_LINE_BUILD   // bytes: 8, 16 or 32
) (
           soc_if.MST bus,        // the fabric
           soc_if.MST dmem,       // DMEM port A
    input  imem_wr_t  imem_wr,    // the UART loader's IMEM writes
    input  logic      cpu_rst_n,  // 0: the UART loader holds the CPU in reset
    input  logic      irq_timer,  // PLUS_RTOS: mtime >= mtimecmp (mtimer)
    input  logic      irq_ext,    // PLUS_RTOS: a device asks; a level
    input  logic      halt,       // a debugger's request to stop (from a flop); 0: none
    output logic      halted,     // the core stopped: halt, or a SYSTEM instruction
    output soc_addr_t fetch_addr, // the address the core fetches, for a debugger

    // PLUS_CFU: a custom-0 instruction to the unit, and its answer
    output cfu_req_t cfu_req,
    input  cfu_rsp_t cfu_rsp = '0
);

  //--------------------------------------------------------
  // the core's ports
  //--------------------------------------------------------
  soc_addr_t        imem_addr;
  logic             imem_half;  // PLUS_RVC: the fetch from imem_addr's upper half
  soc_data_t        imem_rdat;  // IMEM port A's word: the core's
  logic             fetch_cache;  // the fetch is the cache's: IMEM reads its slot
  logic             fetch_rdy;  // the word is there
  logic             fetch_vld;  // the core takes it this clock
  logic      [31:0] dmem_addr;
  soc_we_t          dmem_we;
  soc_data_t        dmem_wdat;
  soc_data_t        dmem_rdat;
  logic             dmem_vld;
  logic             dmem_rdy;
  logic             cpu_arst_n;  // the core's reset
  logic      [ 1:0] NC_dmem_addr;  // the byte offset: dmem_we has it

  assign NC_dmem_addr = dmem_addr[1:0];

  //--------------------------------------------------------
  // data accesses, by address
  //--------------------------------------------------------
  logic is_imem, is_dmem;
  logic core_vld;  // the core's request on the fabric
  logic imem_load, imem_store;
  logic      imem_load_rdy;  // IMEM port B answers a clock after the load
  soc_data_t imem_load_rdat;

  assign is_imem    = is_page(dmem_addr[31:2], IMEM_PAGE);
  assign is_dmem    = is_page(dmem_addr[31:2], DMEM_PAGE);
  assign imem_load  = dmem_vld & is_imem & ~(|dmem_we);
  assign imem_store = dmem_vld & is_imem & (|dmem_we);  // dropped

  assign dmem.vld   = dmem_vld & is_dmem;
  assign dmem.addr  = dmem_addr[31:2];
  assign dmem.we    = dmem_we;
  assign dmem.wdat  = dmem_wdat;

  assign core_vld   = dmem_vld & ~is_imem & ~is_dmem;  // the fabric: bus below

  // the core holds a request until its rdy: a rdy counts only with it. The
  // address flops (the core's) hold through a load and pick its data
  assign dmem_rdy   = imem_load_rdy | imem_store | (dmem.rdy & dmem.vld) | (bus.rdy & core_vld);
  assign dmem_rdat  = is_imem ? imem_load_rdat : is_dmem ? dmem.rdat : bus.rdat;

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _imem_load
    if (bus.arst_n == 1'b0) begin
      imem_load_rdy <= 1'b0;
    end
    else begin
      imem_load_rdy <= imem_load & ~imem_load_rdy;
    end
  end : _imem_load

  //--------------------------------------------------------
  // the core's reset: the SoC reset, or the UART loader. A flop, not an
  // AND: logic on an asynchronous clear can glitch. It asserts at once with
  // the SoC reset, a clock after the loader's; it releases on the clock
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
  // eduBOS5
  //--------------------------------------------------------
`ifdef RISCV_FORMAL
  // RVFI: for a bench that watches the core; not used here
  logic NC_rvfi_valid, NC_rvfi_trap, NC_rvfi_halt, NC_rvfi_intr;
  logic [63:0] NC_rvfi_order;
  logic [31:0] NC_rvfi_insn, NC_rvfi_rs1_rdata, NC_rvfi_rs2_rdata, NC_rvfi_rd_wdata;
  logic [31:0] NC_rvfi_pc_rdata, NC_rvfi_pc_wdata, NC_rvfi_mem_addr;
  logic [31:0] NC_rvfi_mem_rdata, NC_rvfi_mem_wdata;
  logic [4:0] NC_rvfi_rs1_addr, NC_rvfi_rs2_addr, NC_rvfi_rd_addr;
  logic [3:0] NC_rvfi_mem_rmask, NC_rvfi_mem_wmask;
  logic [1:0] NC_rvfi_mode, NC_rvfi_ixl;
`endif

  edubos5 #(
      .PLUS_3STG      (1),              // 3-state: makes 108 MHz
      .TARGET_IS_ASIC (1'b0),           // x0 = 0 from the register file RAM's initial value
      .PLUS_COUNTERS  (1'b1),           // Zicntr: rdcycle, rdtime, rdinstret
      .PLUS_HW_MUL    (1'b1),           // RV32M, one 33x33 multiply: a Gowin MULT36X36
      .USE_BRAMRF     (1'b0),           // Gowin has LUT RAM
      .PLUS_IRQ       (PLUS_RTOS),
      .PLUS_CFU       (PLUS_CFU),
      .PLUS_RVC       (PLUS_RVC_BUILD)  // RV32C (soc_pkg)
  ) u_cpu (
      .clk           (bus.clk),
      .arst_n        (cpu_arst_n),
      .irq_timer     (irq_timer),
      .irq_ext       (irq_ext),
`ifdef RISCV_FORMAL
      .rvfi_valid     (NC_rvfi_valid),
      .rvfi_order     (NC_rvfi_order),
      .rvfi_insn      (NC_rvfi_insn),
      .rvfi_trap      (NC_rvfi_trap),
      .rvfi_halt      (NC_rvfi_halt),
      .rvfi_intr      (NC_rvfi_intr),
      .rvfi_mode      (NC_rvfi_mode),
      .rvfi_ixl       (NC_rvfi_ixl),
      .rvfi_rs1_addr  (NC_rvfi_rs1_addr),
      .rvfi_rs2_addr  (NC_rvfi_rs2_addr),
      .rvfi_rs1_rdata (NC_rvfi_rs1_rdata),
      .rvfi_rs2_rdata (NC_rvfi_rs2_rdata),
      .rvfi_rd_addr   (NC_rvfi_rd_addr),
      .rvfi_rd_wdata  (NC_rvfi_rd_wdata),
      .rvfi_pc_rdata  (NC_rvfi_pc_rdata),
      .rvfi_pc_wdata  (NC_rvfi_pc_wdata),
      .rvfi_mem_addr  (NC_rvfi_mem_addr),
      .rvfi_mem_rmask (NC_rvfi_mem_rmask),
      .rvfi_mem_wmask (NC_rvfi_mem_wmask),
      .rvfi_mem_rdata (NC_rvfi_mem_rdata),
      .rvfi_mem_wdata (NC_rvfi_mem_wdata),
`endif

      .imem_addr (imem_addr),
      .imem_half (imem_half),
      .imem_rdat (imem_rdat),
      .imem_rdy  (fetch_rdy),
      .imem_vld  (fetch_vld),

      .dmem_addr   (dmem_addr),
      .dmem_we     (dmem_we),
      .dmem_strobe (  /*LINT:OK*/),  // dmem_vld is the request
      .dmem_wdat   (dmem_wdat),
      .dmem_rdat   (dmem_rdat),
      .dmem_rdy    (dmem_rdy),
      .dmem_vld    (dmem_vld),

      .halt   (halt),
      .halted (halted),

      .cfu_req (cfu_req),
      .cfu_rsp (cfu_rsp)
  );

  assign fetch_addr = imem_addr;

  //--------------------------------------------------------
  // IMEM. Port B: a write (the UART's; PLUS_ICACHE: a fill's too), else the
  // CPU's data loads
  //--------------------------------------------------------
  // PLUS_ICACHE: IMEM's top words that hold the cache's lines
  localparam int ICACHE_WORDS = PLUS_ICACHE ? ICACHE_KB * 1024 / SOC_BYTES : 0;

  logic      imem_re;
  imem_wr_t  imem_w;  // the write: the UART's, or a fill's
  soc_addr_t imem_b_addr;

  assign imem_re     = ~halted;
  assign imem_b_addr = imem_w.we ? imem_w.addr : dmem_addr[31:2];

  imem #(
      .NUM_WORDS    (NUM_WORDS_IMEM),
      .PLUS_RVC     (PLUS_RVC_BUILD),  // halfwords: the fetch at any 2-byte address
      .ICACHE_WORDS (ICACHE_WORDS)
  ) u_imem (
      .clk    (bus.clk),
      .rvld   (imem_re),
      .raddr  (imem_addr),
      .rhalf  (imem_half),
      .rcache (fetch_cache),
      .rdat   (imem_rdat),
      .we     (imem_w.we),
      .lvld   (imem_load),      // PLUS_RVC: a load takes both ports
      .waddr  (imem_b_addr),
      .wdat   (imem_w.data),
      .wrdat  (imem_load_rdat)
  );

  //--------------------------------------------------------
  // The fetch: IMEM, with PLUS_ICACHE the cache's tags beside it. And the
  // fabric: the core's loads and stores, and the cache's fills
  //--------------------------------------------------------
  generate
    if (PLUS_ICACHE == 1'b1) begin : g_icache
      soc_if fill (  // the cache's line fills
          .arst_n (bus.arst_n),
          .clk    (bus.clk)
      );

      logic          cache_rdy;
      imem_wr_t      cache_wr;  // a fill's word into IMEM
      logic          fetch_sdram;  // the last read was in the SDRAM page: the cache's
      logic          cache_need;  // the core waits on a fetch from the SDRAM
      rvc_quadrant_t fetch_quad;  // the fetched word's low bits: 16 or 32 bits
      logic          store_stall;  // a store waits on the fabric
      logic          fetch_take;  // the core takes the fetched word this clock
      logic          fence_i;  // the core takes a fence.i (Zifencei): the lines go
      soc_we_t       NC_fill_we;  // a fill only reads
      soc_data_t     NC_fill_wdat;

      assign fetch_cache = is_page(imem_addr, SDRAM_PAGE);
      assign fetch_quad  = rvc_quadrant_t'(imem_rdat[1:0]);

      always_ff @(negedge cpu_arst_n or posedge bus.clk) begin : _fetch_sdram
        if (cpu_arst_n == 1'b0) begin
          fetch_sdram <= 1'b0;
        end
        else if (imem_re == 1'b1) begin
          fetch_sdram <= fetch_cache;
        end
      end : _fetch_sdram

      icache #(
          .ICACHE_KB      (ICACHE_KB),
          .ICACHE_LINE    (ICACHE_LINE),
          .PLUS_RVC       (PLUS_RVC_BUILD),
          .NUM_WORDS_IMEM (NUM_WORDS_IMEM)
      ) u_icache (
          .arst_n  (cpu_arst_n),
          .rvld    (imem_re),
          .raddr   (imem_addr),
          .rhalf   (imem_half),
          .rquad   (fetch_quad),
          .rrdy    (cache_rdy),
          .need    (cache_need),
          .flush   (fence_i),
          .line_wr (cache_wr),
          .mem     (fill)
      );

      // The core takes its fetch once: a store still on the fabric holds
      // WAIT4REGS with fetch_rdy high (edubos5's store_stall)
      assign store_stall = dmem_vld & (|dmem_we) & ~dmem_rdy;
      assign fetch_take = fetch_vld & fetch_rdy & ~store_stall;

      // fence.i: MISC-MEM, funct3 1; the core runs it as a NOP, its next fetch
      // comes after it, so the cache sweeps first, once
      assign fence_i = fetch_take & (imem_rdat[6:0] == 7'b0001111) & (imem_rdat[14:12] == 3'b001);
      assign cache_need = fetch_vld & fetch_sdram;
      assign fetch_rdy = ~fetch_sdram | cache_rdy;

      // IMEM's write: the UART's while it holds the CPU, a fill's while the
      // core waits; never both (the cache is reset with the CPU)
      assign imem_w = imem_wr.we ? imem_wr : cache_wr;

      // The core's request first. A fill starts only while the core waits
      // for its fetch, when it makes no new request: a store still on the
      // fabric then goes first, and the fill follows it
      assign bus.vld = core_vld | fill.vld;
      assign bus.addr = core_vld ? dmem_addr[31:2] : fill.addr;
      assign bus.we = core_vld ? dmem_we : '0;
      assign bus.wdat = dmem_wdat;
      assign fill.rdy = bus.rdy & ~core_vld;
      assign fill.rdat = bus.rdat;
      assign NC_fill_we = fill.we;
      assign NC_fill_wdat = fill.wdat;
    end : g_icache

    else begin : g_no_icache
      logic  NC_fetch_vld;  // the word is always there
      assign NC_fetch_vld = fetch_vld;
      assign fetch_cache  = 1'b0;
      assign fetch_rdy    = 1'b1;
      assign imem_w       = imem_wr;

      assign bus.vld      = core_vld;
      assign bus.addr     = dmem_addr[31:2];
      assign bus.we       = dmem_we;
      assign bus.wdat     = dmem_wdat;
    end : g_no_icache
  endgenerate

endmodule : soc_cpu

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
