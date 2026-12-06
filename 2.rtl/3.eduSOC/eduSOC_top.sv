// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   eduSOC on the Sipeed Tang Nano 20K (GW2AR-18): the base system.
//
//     clk_rst_gen  27 MHz -> 108 MHz, the reset, strobe_54, tick_1us
//     soc_cpu      eduBOS5 (RV32IM, Zicntr, 3-stage) and IMEM (16 KB)
//     soc_ram      DMEM (4 KB): port A the CPU, port B the fabric
//     soc_fabric   masters: the UART (first), the CPU;
//                  slaves: DMEM, the CSR, the SDRAM
//     soc_csr      the registers (5.build/csr_build/csr.rdl)
//     uart         the console, the IMEM loader, the bus master of a PC
//     soc_sdram    the 8 MB SDRAM in the package
//     gpio         LED0, LED1; buttons S1, S2, debounced
//     rtc          seconds and nanoseconds
//
//   The pins are in 5.build/eduSOC.cst. The SDRAM ports keep the names
//   Gowin gives the SDRAM inside the package (O_sdram_*, IO_sdram_dq).
//   The planned peripherals (README.md) join as CSR clients and pins.
//==========================================================================

module eduSOC_top
  import soc_pkg::*;
  import csr_pkg::*;
#(
    parameter int KEY_SAMPLE_US     = 5000,  // gpio: between two button samples
    parameter int UART_TIMEOUT_LOG2 = 21     // uart: the bus-master timeout, 2**N us
) (
    input  logic        clk_27,         // 27 MHz oscillator

    input  logic [1:0]  btn,            // S2, S1: high while pressed
    output logic [1:0]  led_n,          // LED1, LED0: low lights

    input  logic        uart_rx,        // from the BL616 USB-UART
    output logic        uart_tx,        // to the BL616 USB-UART

    output logic        O_sdram_clk,
    output logic        O_sdram_cke,
    output logic        O_sdram_cs_n,
    output logic        O_sdram_ras_n,
    output logic        O_sdram_cas_n,
    output logic        O_sdram_wen_n,
    output logic [ 1:0] O_sdram_ba,
    output logic [10:0] O_sdram_addr,
    output logic [ 3:0] O_sdram_dqm,
    inout  wire  [31:0] IO_sdram_dq
);

  //--------------------------------------------------------
  // clock, reset, time base
  //--------------------------------------------------------
  logic clk, srst_n, strobe_54, tick_1us;

  clk_rst_gen u_clk_rst_gen (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .clk_108   (clk),
      .srst_n    (srst_n),
      .strobe_54 (strobe_54),
      .tick_1us  (tick_1us)
  );

  //--------------------------------------------------------
  // the buses
  //--------------------------------------------------------
  soc_if bus_cpu (  // the CPU, to the fabric
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_uart (  // the UART bus master, to the fabric
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_dmem_cpu (  // DMEM port A: the CPU, direct
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_dmem (  // DMEM port B: the fabric
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_csr (
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_sdram (
      .arst_n (srst_n),
      .clk    (clk)
  );

  csr__out_t from_csr;
  csr__in_t  to_csr;

  //--------------------------------------------------------
  // CPU, memories, fabric, CSR
  //--------------------------------------------------------
  imem_wr_t  imem_wr;
  logic      cpu_rst_n;

  soc_cpu u_cpu (
      .bus       (bus_cpu),
      .dmem      (bus_dmem_cpu),
      .imem_wr   (imem_wr),
      .cpu_rst_n (cpu_rst_n),
      .halted    (  /*LINT:OK*/)  // for a debugger, later
  );

  soc_ram u_dmem (
      .cpu    (bus_dmem_cpu),
      .fabric (bus_dmem)
  );

  soc_fabric u_fabric (
      .uart  (bus_uart),
      .cpu   (bus_cpu),
      .dmem  (bus_dmem),
      .csr   (bus_csr),
      .sdram (bus_sdram)
  );

  soc_csr u_csr (
      .bus      (bus_csr),
      .hwif_in  (to_csr),
      .hwif_out (from_csr)
  );

  //--------------------------------------------------------
  // peripherals
  //--------------------------------------------------------
  uart #(
      .TIMEOUT_LOG2 (UART_TIMEOUT_LOG2)
  ) u_uart (
      .arst_n         (srst_n),
      .clk            (clk),
      .tick_1us       (tick_1us),
      .uart_rx        (uart_rx),
      .uart_tx        (uart_tx),
      .from_csr       (from_csr),
      .to_csr         (to_csr.uart),
      .imem_cpu_rst_n (cpu_rst_n),
      .imem_wr        (imem_wr),
      .bus            (bus_uart)
  );

  gpio #(
      .SAMPLE_US (KEY_SAMPLE_US)
  ) u_gpio (
      .arst_n   (srst_n),
      .clk      (clk),
      .tick_1us (tick_1us),
      .btn      (btn),
      .led_n    (led_n),
      .from_csr (from_csr),
      .to_csr   (to_csr.gpio)
  );

  rtc u_rtc (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.rtc)
  );

  soc_sdram u_sdram (
      .sdram_clk    (O_sdram_clk),
      .sdram_cke    (O_sdram_cke),
      .sdram_cs_n   (O_sdram_cs_n),
      .sdram_ras_n  (O_sdram_ras_n),
      .sdram_cas_n  (O_sdram_cas_n),
      .sdram_wen_n  (O_sdram_wen_n),
      .sdram_ba     (O_sdram_ba),
      .sdram_addr   (O_sdram_addr),
      .sdram_dqm    (O_sdram_dqm),
      .sdram_dq     (IO_sdram_dq),
      .bus          (bus_sdram),
      .ce           (strobe_54),
      .tick_1us     (tick_1us),
      .tick_cca15us (  /*LINT:OK*/)   // the SDRAM's own refresh tick: not used outside
  );

endmodule : eduSOC_top

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
