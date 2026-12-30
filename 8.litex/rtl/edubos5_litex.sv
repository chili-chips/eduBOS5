// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   eduBOS5 as a LiteX CPU: the core, a one-word fetch buffer, and two
//   Wishbone masters, ibus for the fetches and dbus for loads and stores.
//
//   eduBOS5 expects its program memory to answer in one clock. A LiteX
//   bus takes several, so the fetch buffer stalls the core with halt:
//    - The buffer holds one word and its address. halt is high while the
//      address the core reads is not that one.
//    - halt makes the core wait in FETCH_TARGET, where it reads pc. Once
//      pc has held for a clock, the buffer fetches it on ibus.
//    - With the word in, halt drops and the core runs the instruction.
//   Each instruction costs a bus read: no cache. The core starts once the
//   word at address 0 is in; LiteX must put the reset address there.
//
//   Loads and stores go to dbus as they are: the core holds a request
//   until its rdy (STORE_WAITS_RDY).
//==========================================================================

module edubos5_litex
  import soc_pkg::*;
  import edubos5_pkg::*;
#(
    parameter int EN_WAIT4REGS = 1,     // 1: 3-state core; 0: 2-state
    parameter bit EN_COUNTERS  = 1'b1,  // Zicntr
    parameter bit USE_HW_MUL   = 1'b1,  // RV32M
    parameter bit MUL_33X33    = 1'b0,  // one 33x33 multiply, for a wide DSP
    parameter bit RF_SYNC_READ = 1'b0   // register file in block RAM
) (
    input  logic            clk,
    input  logic            rst,         // LiteX's reset, active high

    // ibus: Wishbone master, the fetches
    output soc_addr_t       ibus_adr,
    output soc_data_t       ibus_dat_w,
    input  soc_data_t       ibus_dat_r,
    output soc_we_t         ibus_sel,
    output logic            ibus_cyc,
    output logic            ibus_stb,
    input  logic            ibus_ack,
    output logic            ibus_we,
    output logic      [2:0] ibus_cti,
    output logic      [1:0] ibus_bte,
    input  logic            ibus_err,

    // dbus: Wishbone master, loads and stores
    output soc_addr_t       dbus_adr,
    output soc_data_t       dbus_dat_w,
    input  soc_data_t       dbus_dat_r,
    output soc_we_t         dbus_sel,
    output logic            dbus_cyc,
    output logic            dbus_stb,
    input  logic            dbus_ack,
    output logic            dbus_we,
    output logic      [2:0] dbus_cti,
    output logic      [1:0] dbus_bte,
    input  logic            dbus_err
);

  logic arst_n;  // the SoC reset
  logic cpu_arst_n;  // the core's reset: held until the first word is in

  assign arst_n = ~rst;

  soc_if ibus (
      .arst_n (arst_n),
      .clk    (clk)
  );
  soc_if dbus (
      .arst_n (arst_n),
      .clk    (clk)
  );

  //--------------------------------------------------------
  // the core's ports
  //--------------------------------------------------------
  cpu_pc_t         imem_addr;
  cpu_data_t       imem_rdat;
  cpu_addr_t       dmem_addr;
  we_bs_t          dmem_we;
  cpu_data_t       dmem_wdat;
  logic            dmem_vld;
  logic            halt;

  // no-connects: what LiteX does not use
  logic            NC_imem_vld;
  logic            NC_dmem_strobe;
  logic            NC_halted;
  cfu_req_t        NC_cfu_req;
  logic      [1:0] NC_dmem_addr;  // the byte offset: dmem_we has it

  assign NC_dmem_addr = dmem_addr[1:0];

  edubos5 #(
      .EN_WAIT4REGS    (EN_WAIT4REGS),
      .TARGET_IS_ASIC  (1'b0),          // x0 = 0 from the register file's initial value
      .STORE_WAITS_RDY (1'b1),          // a Wishbone write takes several clocks
      .EN_COUNTERS     (EN_COUNTERS),
      .USE_HW_MUL      (USE_HW_MUL),
      .USE_DSP48E1     (1'b0),          // plain RTL, for any FPGA
      .MUL_33X33       (MUL_33X33),
      .RF_SYNC_READ    (RF_SYNC_READ),
      .EN_PLUS_RTOS    (1'b0),          // no traps: the BIOS polls
      .EN_CFU          (1'b0)
  ) u_cpu (
      .clk       (clk),
      .arst_n    (cpu_arst_n),
      .irq_timer (1'b0),
      .irq_ext   (1'b0),

      .imem_addr (imem_addr),
      .imem_rdat (imem_rdat),
      .imem_rdy  (1'b1),        // not used: halt stalls the fetch
      .imem_vld  (NC_imem_vld),

      .dmem_addr   (dmem_addr),
      .dmem_we     (dmem_we),
      .dmem_strobe (NC_dmem_strobe),
      .dmem_wdat   (dmem_wdat),
      .dmem_rdat   (dbus.rdat),
      .dmem_rdy    (dbus.rdy),
      .dmem_vld    (dmem_vld),

      .halt   (halt),
      .halted (NC_halted),

      .cfu_req (NC_cfu_req),
      .cfu_rsp ('0)
  );

  //--------------------------------------------------------
  // loads and stores: straight to dbus
  //--------------------------------------------------------
  assign dbus.vld  = dmem_vld;
  assign dbus.addr = dmem_addr[31:2];
  assign dbus.we   = soc_we_t'(dmem_we);
  assign dbus.wdat = dmem_wdat;

  //--------------------------------------------------------
  // the fetch buffer
  //--------------------------------------------------------
  cpu_data_t ibuf;  // the word at ibuf_pc
  cpu_pc_t   ibuf_pc;
  logic      ibuf_ok;  // ibuf holds a word
  cpu_pc_t   addr_q;  // imem_addr a clock ago
  logic      hit;  // the core reads the word in ibuf
  logic      fetch;  // start a bus read of imem_addr

  // A RAM gives the word read a clock ago. ibuf changes only on a miss,
  // so on a hit it is that word.
  assign hit       = ibuf_ok & (ibuf_pc == imem_addr);
  assign halt      = ~hit;
  assign imem_rdat = ibuf;

  // Fetch only an address that held for a clock: not the guess of
  // FETCH_INSTR, which may be a jump's next word, or an I/O register.
  assign fetch     = ~hit & ~ibus.vld & (imem_addr == addr_q);

  assign ibus.we   = '0;
  assign ibus.wdat = '0;

  always_ff @(negedge arst_n or posedge clk) begin : _fetch_ctl
    if (arst_n == 1'b0) begin
      ibus.vld <= 1'b0;
      ibuf_ok  <= 1'b0;
      addr_q   <= '0;  // pc's reset value: the first fetch starts at once
    end
    else begin
      addr_q <= imem_addr;
      if (ibus.vld & ibus.rdy) begin
        ibus.vld <= 1'b0;
        ibuf_ok  <= 1'b1;
      end
      else if (fetch) begin
        ibus.vld <= 1'b1;
      end
    end
  end : _fetch_ctl

  always_ff @(posedge clk) begin : _fetch_dat
    if (fetch) begin
      ibus.addr <= imem_addr;
    end
    if (ibus.vld & ibus.rdy) begin
      ibuf    <= ibus.rdat;
      ibuf_pc <= ibus.addr;
    end
  end : _fetch_dat

  //--------------------------------------------------------
  // the core's reset: released on the first hit, the word at pc = 0.
  // A flop, not logic on the clear: it asserts at once and releases on
  // the clock
  //--------------------------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _cpu_rst
    if (arst_n == 1'b0) begin
      cpu_arst_n <= 1'b0;
    end
    else begin
      cpu_arst_n <= cpu_arst_n | hit;
    end
  end : _cpu_rst

  //--------------------------------------------------------
  // the Wishbone gaskets
  //--------------------------------------------------------
  soc_if2wb u_ibus (
      .bus      (ibus),
      .wb_adr   (ibus_adr),
      .wb_dat_w (ibus_dat_w),
      .wb_dat_r (ibus_dat_r),
      .wb_sel   (ibus_sel),
      .wb_cyc   (ibus_cyc),
      .wb_stb   (ibus_stb),
      .wb_ack   (ibus_ack),
      .wb_we    (ibus_we),
      .wb_cti   (ibus_cti),
      .wb_bte   (ibus_bte),
      .wb_err   (ibus_err)
  );

  soc_if2wb u_dbus (
      .bus      (dbus),
      .wb_adr   (dbus_adr),
      .wb_dat_w (dbus_dat_w),
      .wb_dat_r (dbus_dat_r),
      .wb_sel   (dbus_sel),
      .wb_cyc   (dbus_cyc),
      .wb_stb   (dbus_stb),
      .wb_ack   (dbus_ack),
      .wb_we    (dbus_we),
      .wb_cti   (dbus_cti),
      .wb_bte   (dbus_bte),
      .wb_err   (dbus_err)
  );

endmodule : edubos5_litex

// -----------------------------------------------------------------------------
// Project:     eduBOS5 in LiteX
// Description: the LiteX CPU top: eduBOS5, its fetch buffer, two Wishbone buses
// -----------------------------------------------------------------------------
