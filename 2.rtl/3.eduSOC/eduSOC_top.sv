// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   eduSOC on the Sipeed Tang Nano 20K (GW2AR-18).
//
//     clk_rst_gen  27 MHz -> 108 MHz, the reset, strobe_54, tick_1us
//     soc_cpu      eduBOS5 (RV32IM, Zicntr, 3-stage) and IMEM (32 KB)
//     soc_ram      DMEM (4 KB): port A the CPU, port B the fabric
//     soc_fabric   masters: the UART (first), the CPU;
//                  slaves: DMEM, the CSR, the video frame buffer, the SDRAM
//     soc_csr      the registers (6.build/csr_build/csr.rdl)
//     uart         the console, the IMEM loader, the bus master of a PC
//     soc_sdram    the 8 MB SDRAM in the package
//     gpio         LED0, LED1; buttons S1, S2, debounced
//     rtc          seconds and nanoseconds
//     i2c_master   I2C on the HDMI DDC lines: the monitor's EDID
//     spi_master   the SPI flash (u_spi)
//     gamepad_port the DS2 gamepad, or the 5-way rocker module on its pins
//     sd_card      microSD: SPI mode or the native 4-bit SD bus (SD_BUS)
//     ws2812       the RGB LED
//     i2s_audio    the MAX98357A amplifier and its speaker
//     synth_audio  the synthesizer: 4 voices and a filter into the I2S
//                  samples (labs 15, 16)
//     hspi         the link to the BL616
//     video        HDMI 1280x720p60 or the 5" RGB LCD (VIDEO_OUT): text and
//                  tiles from a frame buffer, on its own pixel clock
//     mtimer       PLUS_RTOS: the machine timer, mtime in microseconds, its
//                  interrupt; the UART's received byte is the external one
//
//   The pins are in 6.build/eduSOC.cst (and eduSOC.video_*.cst, by
//   VIDEO_OUT). The SDRAM ports keep the names Gowin gives the SDRAM
//   inside the package (O_sdram_*, IO_sdram_dq).
//
//   FCAPZ = 1: on-chip debug (lab 5), fCAPZ (2.rtl/1.lib/fpgacapZero) on
//   the FPGA's JTAG port: a logic analyzer (ELA) on clk, and virtual I/O
//   (EIO): the CPU's halt, buttons S1, S2; halted, the LEDs and buttons
//   read back. The jtag_* ports are the FPGA's dedicated JTAG pins: GW_JTAG
//   takes them (no IO_LOC); with FCAPZ = 0 nothing uses them, and Gowin
//   drops them from the build.
//==========================================================================

module eduSOC_top
  import soc_pkg::*;
  import csr_pkg::*;
  import video_pkg::*;
#(
    parameter int KEY_SAMPLE_US = 5000,  // gpio, gamepad_port: between two key samples
    parameter int UART_TIMEOUT_LOG2 = 21,  // uart: the bus-master timeout, 2**N us
    parameter int I2C_KHZ = 100,  // i2c_master: 100 or 400 kHz
    parameter bit SD_BUS = 1'b0,  // sd_card: 0 SPI mode, 1 the SD bus
    parameter int VIDEO_OUT = VIDEO_OUT_BUILD,  // VIDEO_HDMI or VIDEO_LCD
    parameter bit FCAPZ = FCAPZ_BUILD,  // 1: fCAPZ, the on-chip debug
    parameter bit PLUS_RTOS = PLUS_RTOS_BUILD  // 1: traps, interrupts, mtimer (FreeRTOS)
) (
    input  logic        clk_27,         // 27 MHz oscillator

    input  logic        jtag_tck,       // the JTAG pins 6, 5, 7, 8: FCAPZ only
    input  logic        jtag_tms,
    input  logic        jtag_tdi,
    inout  wire         jtag_tdo,       // an inout: left open without FCAPZ

    input  logic [1:0]  btn,            // S2, S1: high while pressed
    output logic [1:0]  led_n,          // LED1, LED0: low lights

    input  logic        uart_rx,        // from the BL616 USB-UART
    output logic        uart_tx,        // to the BL616 USB-UART

    inout  wire         edid_scl,       // HDMI DDC (I2C), open drain
    inout  wire         edid_sda,

    output logic        flash_sck,      // the SPI flash (MSPI pins)
    output logic        flash_cs_n,
    output logic        flash_mosi,
    input  logic        flash_miso,

    output logic        sd_clk,         // microSD
    inout  wire         sd_cmd,
    inout  wire  [3:0]  sd_dat,

    output logic        ws2812,         // the RGB LED's DIN

    output logic        i2s_bclk,       // the MAX98357A amplifier
    output logic        i2s_lrck,
    output logic        i2s_din,
    output logic        pa_en,

    inout  wire         pad_clk,        // DS2 gamepad, or the rocker's MID, SET, RST
    inout  wire         pad_att_n,      // (on LED2-LED5's pins): gamepad_port
    inout  wire         pad_cmd,
    input  logic        pad_dat,
    input  logic [3:0]  rocker_n,       // the rocker's RHT, LET, DWN, UP: low pressed

    input  logic        hspi_sclk,      // the BL616 link
    input  logic        hspi_csn,
    input  logic        hspi_dir,
    inout  wire         hspi_dat,

    output logic [3:0]  vid_p,          // HDMI pairs, or LCD bits (video.sv)
    output logic [3:0]  vid_n,
    output logic [1:0]  lcd_r_lo,       // the LCD: R4, R3
    output logic        lcd_g7,
    output logic [4:0]  lcd_b,          // B7 to B3
    output logic        lcd_de,
    output logic        lcd_clk,
    output logic        lcd_bl,
    inout  wire         lcd_hs,         // HDMI: CEC
    inout  wire         lcd_vs,         // HDMI: hot plug detect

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
  soc_if bus_video (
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
  logic      cpu_halt;  // the debugger's request (FCAPZ)
  logic      cpu_halted;

  // the address the CPU fetches: IMEM's bits (PC_W), the rest is the page
  localparam int PC_W = $clog2(IMEM_BYTES);

  logic [        PC_W-1:2] cpu_pc;
  logic [SOC_ADDRW-1:PC_W] NC_fetch_hi;

  logic irq_timer, irq_ext;  // PLUS_RTOS: the interrupts (below)

  soc_cpu #(
      .PLUS_RTOS (PLUS_RTOS)
  ) u_cpu (
      .bus        (bus_cpu),
      .dmem       (bus_dmem_cpu),
      .imem_wr    (imem_wr),
      .cpu_rst_n  (cpu_rst_n),
      .irq_timer  (irq_timer),
      .irq_ext    (irq_ext),
      .halt       (cpu_halt),
      .halted     (cpu_halted),
      .fetch_addr ({NC_fetch_hi, cpu_pc}),
      .cfu_req    (  /*LINT:OK*/)           // no custom-0 unit (PLUS_CFU)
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
      .video (bus_video),
      .sdram (bus_sdram)
  );

  soc_csr u_csr (
      .bus      (bus_csr),
      .hwif_in  (to_csr),
      .hwif_out (from_csr)
  );

  //--------------------------------------------------------
  // the base peripherals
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

  logic [1:0] btn_dbg;  // S2, S1 pressed by the debugger (FCAPZ)

  gpio #(
      .SAMPLE_US (KEY_SAMPLE_US)
  ) u_gpio (
      .arst_n   (srst_n),
      .clk      (clk),
      .tick_1us (tick_1us),
      .btn      (btn),
      .btn_dbg  (btn_dbg),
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

  //--------------------------------------------------------
  // PLUS_RTOS: the interrupts. The timer: mtimer, mtime >= mtimecmp. The
  // external one: the UART holds a received byte (csr.uart.rx.valid), a
  // level the firmware clears by reading the bytes. Both are levels on clk,
  // and the core registers them again (mip). Without PLUS_RTOS: no timer,
  // csr.mtimer.mtime reads 0
  //--------------------------------------------------------
  if (PLUS_RTOS == 1'b1) begin : g_mtimer
    mtimer u_mtimer (
        .arst_n    (srst_n),
        .clk       (clk),
        .tick_1us  (tick_1us),
        .from_csr  (from_csr),
        .to_csr    (to_csr.mtimer),
        .irq_timer (irq_timer)
    );

    assign irq_ext = to_csr.uart.rx.valid.next;
  end : g_mtimer

  else begin : g_no_mtimer
    assign to_csr.mtimer = '0;
    assign irq_timer     = 1'b0;
    assign irq_ext       = 1'b0;
  end : g_no_mtimer

  soc_sdram u_sdram (
      .sdram_clk   (O_sdram_clk),
      .sdram_cke   (O_sdram_cke),
      .sdram_cs_n  (O_sdram_cs_n),
      .sdram_ras_n (O_sdram_ras_n),
      .sdram_cas_n (O_sdram_cas_n),
      .sdram_wen_n (O_sdram_wen_n),
      .sdram_ba    (O_sdram_ba),
      .sdram_addr  (O_sdram_addr),
      .sdram_dqm   (O_sdram_dqm),
      .sdram_dq    (IO_sdram_dq),
      .bus         (bus_sdram),
      .ce          (strobe_54)
  );

  //--------------------------------------------------------
  // the peripherals of the board
  //--------------------------------------------------------
  i2c_master #(
      .I2C_KHZ (I2C_KHZ)
  ) u_i2c (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.i2c),
      .scl      (edid_scl),
      .sda      (edid_sda)
  );

  // the SPI flash: mode 0, MSB first
  spi_master u_spi (
      .arst_n  (srst_n),
      .clk     (clk),
      .div     (from_csr.spi.ctrl.div.value),
      .cs      (from_csr.spi.ctrl.cs.value),
      .start   (from_csr.spi.tx_trigger.write.value),
      .tx_data (from_csr.spi.tx.data.value),
      .rx_data (to_csr.spi.rx.data.next),
      .busy    (to_csr.spi.rx.busy.next),
      .sck     (flash_sck),
      .mosi    (flash_mosi),
      .cs_n    (flash_cs_n),
      .miso    (flash_miso)
  );

  sd_card #(
      .SD_BUS (SD_BUS)
  ) u_sd (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.sd),
      .sd_clk   (sd_clk),
      .sd_cmd   (sd_cmd),
      .sd_dat   (sd_dat)
  );

  ws2812 u_ws2812 (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.ws2812),
      .dout     (ws2812)
  );

  logic               synth_tick;
  logic signed [15:0] synth_sample;

  i2s_audio u_i2s (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.i2s),
      .bclk     (i2s_bclk),
      .lrclk    (i2s_lrck),
      .din      (i2s_din),
      .pa_en    (pa_en),
      .tick     (synth_tick),
      .synth_l  (synth_sample),
      .synth_r  (synth_sample)
  );

  // the synthesizer (labs 15, 16): its sample into each I2S frame
  synth_audio u_synth (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.synth),
      .tick     (synth_tick),
      .sample   (synth_sample)
  );

  // the DS2 gamepad, or the 5-way rocker module on its pins
  gamepad_port #(
      .SAMPLE_US (KEY_SAMPLE_US)
  ) u_gamepad (
      .arst_n    (srst_n),
      .clk       (clk),
      .tick_1us  (tick_1us),
      .from_csr  (from_csr),
      .to_csr    (to_csr.gamepad),
      .pad_clk   (pad_clk),
      .pad_att_n (pad_att_n),
      .pad_cmd   (pad_cmd),
      .pad_dat   (pad_dat),
      .rocker_n  (rocker_n)
  );

  hspi u_hspi (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.hspi),
      .sclk     (hspi_sclk),
      .csn      (hspi_csn),
      .dir      (hspi_dir),
      .dat      (hspi_dat)
  );

  rgb_t tile;  // no sprites: the tiles as they are

  video #(
      .VIDEO_OUT (VIDEO_OUT)
  ) u_video (
      .clk_27    (clk_27),
      .bus       (bus_video),
      .from_csr  (from_csr),
      .to_csr    (to_csr.video),
      .vid_p     (vid_p),
      .vid_n     (vid_n),
      .lcd_r_lo  (lcd_r_lo),
      .lcd_g7    (lcd_g7),
      .lcd_b     (lcd_b),
      .lcd_de    (lcd_de),
      .lcd_clk   (lcd_clk),
      .lcd_bl    (lcd_bl),
      .lcd_hs    (lcd_hs),
      .lcd_vs    (lcd_vs),
      .clk_pix   (  /*LINT:OK*/),
      .rst_pix_n (  /*LINT:OK*/),
      .pix_x     (  /*LINT:OK*/),
      .pix_y     (  /*LINT:OK*/),
      .tile      (tile),
      .pix       (tile)
  );

  //--------------------------------------------------------
  // on-chip debug (FCAPZ = 1): fCAPZ's ELA and EIO on one GW_JTAG chain
  // (ER1), the EIO at register 0x8000 of it, as in fCAPZ's GW1NR-9 example.
  // The ELA: 64 bits x 2048 samples on clk, the probes registered first
  // (INPUT_PIPE). Probe map: 6.build/eduSOC.fcapz.prob; the trigger sees
  // bits 31:0. The EIO: in = {s2, s1, led1, led0, halted}, out = {s2, s1,
  // halt}.
  // Two clocks: the samples on clk, fCAPZ's JTAG side on clk_dbg, clk / 4
  // (27 MHz). fCAPZ's Gowin TAP brings TCK and the TAP's outputs into
  // clk_dbg through two flops and acts on TCK's falling edge, so TCK must
  // stay below clk_dbg / 10 (2.7 MHz). Its register bus, the ELA's readout
  // and the EIO run on clk_dbg; the ELA crosses to clk with toggle
  // synchronizers (arm, reset; the settings are taken at the arm) and a
  // handshake (the capture's metadata), the samples through its dual-clock
  // RAM. The EIO's inputs cross in fCAPZ (two flops), its outputs here.
  // Reset: the SoC's (srst_n); the CPU's reset (the UART loader) leaves the
  // debugger as it is, so a capture can see the CPU start
  //--------------------------------------------------------
  if (FCAPZ == 1'b1) begin : g_fcapz
    localparam int ELA_W     = 64;
    localparam int ELA_DEPTH = 2048;
    localparam int EIO_IN_W  = 5;
    localparam int EIO_OUT_W = 3;

    logic                 clk_dbg;  // fCAPZ's JTAG side
    logic [    ELA_W-1:0] ela_probe;
    logic [ EIO_IN_W-1:0] eio_in;
    logic [EIO_OUT_W-1:0] eio_out;  // on clk_dbg
    logic [EIO_OUT_W-1:0] eio_out_s1, eio_out_s2;  // on clk: two flops
    logic             dbg_rst;  // fCAPZ's reset, high: the SoC's, a clock longer
    logic [PC_W-1:14] NC_pc_hi;  // the 64 probe bits are full: pc above 16 KB not seen

    fpga_clkdiv #(
        .DIV_MODE ("4")
    ) u_clk_dbg (
        .clk_in  (clk),
        .clk_out (clk_dbg)
    );

    // fCAPZ takes it in the ELA as a synchronous reset on clk, and into
    // clk_dbg through its own synchronizer: a flop of its own, not srst_n's
    // inversion that the CSR also uses
    always_ff @(negedge srst_n or posedge clk) begin : _dbg_rst
      if (srst_n == 1'b0) begin
        dbg_rst <= 1'b1;
      end
      else begin
        dbg_rst <= 1'b0;
      end
    end : _dbg_rst

    // the EIO's outputs into clk; each bit is a level of its own
    always_ff @(negedge srst_n or posedge clk) begin : _eio_sync
      if (srst_n == 1'b0) begin
        eio_out_s1 <= '0;
        eio_out_s2 <= '0;
      end
      else begin
        eio_out_s1 <= eio_out;
        eio_out_s2 <= eio_out_s1;
      end
    end : _eio_sync

    // the probes, by bit; what each one is: eduSOC.fcapz.prob
    assign ela_probe = {
      bus_cpu.wdat[15:0],  // 63:48 wdat, the store data
      bus_cpu.addr[31:28],  // 47:44 addr: the page
      bus_cpu.addr[11:2],  // 43:34 addr: the offset
      2'b00,  // 33:32 addr: the byte
      to_csr.rtc.nsec.nsec.next[29:24],  // 31:26 nsec_hi
      cpu_rst_n,  // 25
      to_csr.gpio.btn.s2.next,  // 24 s2
      to_csr.gpio.btn.s1.next,  // 23 s1
      from_csr.gpio.led.led1.value,  // 22 led1
      from_csr.gpio.led.led0.value,  // 21 led0
      bus_uart.vld,  // 20 uart_vld
      |bus_cpu.we,  // 19 write
      bus_cpu.rdy,  // 18 bus_rdy
      bus_cpu.vld,  // 17 bus_vld
      bus_dmem_cpu.vld,  // 16 dmem_vld
      cpu_halted,  // 15 halted
      cpu_halt,  // 14 halt
      cpu_pc[13:2],  // 13:2 pc: its low 14 bits, the first 16 KB
      2'b00  // 1:0 pc: the byte
    };

    // the EIO's inputs from a flop of clk: fCAPZ synchronizes them into
    // clk_dbg, which must see a register, not logic that can glitch
    // (cpu_halted is decoded from the core's state)
    always_ff @(negedge srst_n or posedge clk) begin : _eio_in
      if (srst_n == 1'b0) begin
        eio_in <= '0;
      end
      else begin
        eio_in <= {
          to_csr.gpio.btn.s2.next,
          to_csr.gpio.btn.s1.next,
          from_csr.gpio.led.led1.value,
          from_csr.gpio.led.led0.value,
          cpu_halted
        };
      end
    end : _eio_in

    assign NC_pc_hi = cpu_pc[PC_W-1:14];
    assign cpu_halt = eio_out_s2[0];
    assign btn_dbg  = eio_out_s2[2:1];

    fcapz_ela_gowin #(
        .SAMPLE_W   (ELA_W),
        .DEPTH      (ELA_DEPTH),
        .INPUT_PIPE (1),
        .EIO_EN     (1),
        .EIO_IN_W   (EIO_IN_W),
        .EIO_OUT_W  (EIO_OUT_W)
    ) u_fcapz (
        .clk           (clk_dbg),
        .jtag_activity (  /*LINT:OK*/),  // TCK seen: not used
        .sample_clk    (clk),
        .sample_rst    (dbg_rst),
        .probe_in      (ela_probe),
        .eio_probe_in  (eio_in),
        .eio_probe_out (eio_out),
        .tms_pad_i     (jtag_tms),
        .tck_pad_i     (jtag_tck),
        .tdi_pad_i     (jtag_tdi),
        .tdo_pad_o     (jtag_tdo)
    );
  end : g_fcapz

  else begin : g_no_fcapz
    logic [PC_W+1:0] NC_dbg;  // no debugger: what it would watch, the JTAG pins

    assign cpu_halt = 1'b0;
    assign btn_dbg  = 2'b00;
    assign NC_dbg   = {cpu_pc, cpu_halted, jtag_tck, jtag_tms, jtag_tdi};
  end : g_no_fcapz

endmodule : eduSOC_top

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
