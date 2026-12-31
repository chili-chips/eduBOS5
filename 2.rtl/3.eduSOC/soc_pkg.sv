// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   eduSOC's common declarations: the clock, the bus types, the memory
//   sizes and the address map. One place for each: 6.build/Makefile reads
//   IMEM_BYTES and DMEM_BYTES from here for the linker script.
//
//   Address map (soc_cpu, soc_fabric), decoded by address bits [31:28]:
//     0x0000_0000  IMEM   code and constants; the CPU's own port
//     0x1000_0000  DMEM   data; the CPU direct (port A), the fabric (port B)
//     0x2000_0000  CSR    control and status registers (csr.rdl)
//     0x3000_0000  video  frame buffer: cells, and at 0x3001_0000 glyphs
//     0x4000_0000  SDRAM  8 MB
//   Any other address: the fabric answers at once, with UNMAPPED_RDAT.
//   Inside a page only the low address bits count: IMEM repeats every
//   IMEM_BYTES, DMEM every DMEM_BYTES, the SDRAM every 8 MB; the CSR block
//   answers 0 above its registers (soc_csr).
//
//   The build's video output: VIDEO_OUT_BUILD, HDMI by default. make
//   hw_all VIDEO_OUT=LCD builds a copy of this file with VIDEO_LCD
//   (6.build/Makefile); a bench or the lint set eduSOC's VIDEO_OUT.
//   FreeRTOS's support: PLUS_RTOS_BUILD, on (eduSOC's PLUS_RTOS). On-chip
//   debug: eduSOC's FCAPZ, set by eduSOC_fcapz_top (make hw_all FCAPZ=1).
//   The 16-bit instructions: PLUS_RVC_BUILD (eduBOS5's PLUS_RVC); the
//   firmware then builds with -march=rv32imc.
//==========================================================================

package soc_pkg;

  //--------------------------------------
  // The one system clock: 27 MHz x 4 (clk_rst_gen)
  //--------------------------------------
  localparam int CLK_MHZ       = 108;

  localparam int CNT_1US_WIDTH = $clog2(CLK_MHZ);  // a counter of the clocks in 1 us

  typedef logic [CNT_1US_WIDTH-1:0] cnt_1us_t;

  //--------------------------------------
  // The bus (soc_if)
  //--------------------------------------
  localparam int SOC_ADDRW = 32;
  localparam int SOC_DATAW = 32;
  localparam int SOC_BYTES = SOC_DATAW / 8;      // 4
  localparam int SOC_ADDRL = $clog2(SOC_BYTES);  // 2

  typedef logic [SOC_ADDRW-1:SOC_ADDRL] soc_addr_t;  // a word address

  typedef logic [SOC_BYTES-1:0] soc_we_t;  // byte write enables; none: a read

  typedef logic [SOC_DATAW-1:0] soc_data_t;

  // a write into the program memory (IMEM): the UART loader's, while the CPU
  // is held in reset
  typedef struct packed {
    logic      we;    // [62]
    soc_addr_t addr;  // [61:32]
    soc_data_t data;  // [31:0]
  } imem_wr_t;

  //--------------------------------------
  // Memories: block RAM (GW2AR-18: 46 x 2 KB). Multiples of 2 KB
  //--------------------------------------
  localparam int              IMEM_BYTES      = 32 * 1024;
  localparam int              DMEM_BYTES      = 4 * 1024;
  localparam int              IMEM_WORDS      = IMEM_BYTES / SOC_BYTES;
  localparam int              DMEM_WORDS      = DMEM_BYTES / SOC_BYTES;
  localparam int              SDRAM_BYTES     = 8 * 1024 * 1024;         // off the chip (lab 12)

  //--------------------------------------
  // Address map
  //--------------------------------------
  localparam logic      [3:0] IMEM_PAGE       = 4'h0;
  localparam logic      [3:0] DMEM_PAGE       = 4'h1;
  localparam logic      [3:0] CSR_PAGE        = 4'h2;
  localparam logic      [3:0] VIDEO_PAGE      = 4'h3;
  localparam logic      [3:0] SDRAM_PAGE      = 4'h4;

  localparam soc_data_t       UNMAPPED_RDAT   = 32'hDEAD_BEEF;

  //--------------------------------------
  // Video: HDMI or the RGB LCD, one per build (they share pins 33-40)
  //--------------------------------------
  localparam int              VIDEO_LCD       = 0;                       // 800x480 RGB565
  localparam int              VIDEO_HDMI      = 1;                       // 1280x720p60
  localparam int              VIDEO_OUT_BUILD = VIDEO_HDMI;

  //--------------------------------------
  // On-chip debug (lab 5): what eduSOC gives soc_fcapz (FCAPZ = 1)
  //--------------------------------------
  localparam int              IMEM_PC_W       = $clog2(IMEM_BYTES);      // the PC's bits in IMEM

  // what a debugger watches, on clk: fCAPZ's 64 probe bits, field by field as
  // 6.build/eduSOC.fcapz.prob names them; the trigger sees bits 31:0
  typedef struct packed {
    logic [15:0]          wdat;       // [63:48] the CPU's store data, low half
    logic [15:0]          addr;       // [47:32] the CPU's bus: the page, the word, 2'b00
    logic [4:0]           nsec_hi;    // [31:27] the RTC: floored, 33.6 ms steps
    logic                 cpu_rst_n;  // [26]   the UART loader holds the CPU
    logic                 s2;         // [25]   the buttons, debounced
    logic                 s1;         // [24]
    logic                 led1;       // [23]   the LEDs as the CSR sets them
    logic                 led0;       // [22]
    logic                 uart_vld;   // [21]   the UART bus master's request
    logic                 write;      // [20]   the CPU's bus: any byte enable set
    logic                 bus_rdy;    // [19]
    logic                 bus_vld;    // [18]
    logic                 dmem_vld;   // [17]   DMEM port A: the CPU direct
    logic                 halted;     // [16]   the CPU stopped
    logic                 halt;       // [15]   the debugger's request
    logic [IMEM_PC_W-1:0] pc;         // [14:0] the fetch address in IMEM, a byte address
  } soc_probe_t;

  // what it drives, on clk; all 0: nothing
  typedef struct packed {
    logic [1:0] btn;   // [2:1] S2, S1: 1 presses
    logic       halt;  // [0]   stop the CPU (from a flop)
  } soc_dbg_t;

  //--------------------------------------
  // FreeRTOS: eduBOS5's PLUS_RTOS (traps, interrupts) and the machine timer
  // (mtimer). On: lab 9 runs FreeRTOS on the same bitstream as the rest,
  // for about 3% of the LUTs. eduSOC's PLUS_RTOS = 0 builds without
  //--------------------------------------
  localparam bit PLUS_RTOS_BUILD = 1'b1;

  //--------------------------------------
  // RV32C: eduBOS5's PLUS_RVC, the 16-bit compressed instructions. On:
  // 6.build/Makefile reads this line and builds the firmware with C
  // (-march=rv32imc_zicsr_zicntr), for eduBOS5 only (FemtoRV has none),
  // and the benches' imem.hex in halfwords
  //--------------------------------------
  localparam bit PLUS_RVC_BUILD  = 1'b0;

  // IMEM as the build holds it: words, or halfwords with PLUS_RVC_BUILD
  // (imem.sv). A bench keeps a copy of the image in this form
  localparam int IMEM_ROW_BITS   = PLUS_RVC_BUILD ? 16 : SOC_DATAW;

  typedef logic [IMEM_ROW_BITS-1:0] imem_img_t[IMEM_WORDS*SOC_DATAW/IMEM_ROW_BITS];

  //--------------------------------------
  // The instruction cache (soc_cpu's PLUS_ICACHE, lab 18 of CPU123): code
  // in the SDRAM page runs through it. Off: no cache, eduSOC as without it.
  // Its size, 1 to 8 KB, and its line, 8 to 32 bytes (icache.sv): 8, as
  // the SDRAM reads a word an access, and a short line fills the fastest
  //--------------------------------------
  localparam bit PLUS_ICACHE_BUILD = 1'b0;
  localparam int ICACHE_KB_BUILD   = 4;
  localparam int ICACHE_LINE_BUILD = 8;

  // verilator lint_off UNUSEDSIGNAL
  function automatic logic is_page(soc_addr_t addr, logic [3:0] page);
    return addr[31:28] == page;
  endfunction
  // verilator lint_on UNUSEDSIGNAL

endpackage : soc_pkg

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
