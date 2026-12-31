// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   eduSOC on the Sipeed Tang Nano 20K with on-chip debug (lab 5):
//   eduSOC_top's pins and the FPGA's JTAG pins. Inside: eduSOC (eduSOC.sv)
//   with FCAPZ = 1: soc_fcapz, fCAPZ's logic analyzer and virtual I/O. The
//   JTAG pins need no IO_LOC: GW_JTAG takes them.
//
//   The pins are in 6.build/eduSOC.cst (and eduSOC.video_*.cst, by
//   VIDEO_OUT). The SDRAM ports keep the names Gowin gives the SDRAM
//   inside the package (O_sdram_*, IO_sdram_dq).
//==========================================================================

module eduSOC_fcapz_top
  import soc_pkg::*;
#(
    parameter int KEY_SAMPLE_US = 5000,  // gpio, gamepad_port: between two key samples
    parameter int UART_TIMEOUT_LOG2 = 21,  // uart: the bus-master timeout, 2**N us
    parameter int I2C_KHZ = 100,  // i2c_master: 100 or 400 kHz
    parameter bit SD_BUS = 1'b0,  // sd_card: 0 SPI mode, 1 the SD bus
    parameter int VIDEO_OUT = VIDEO_OUT_BUILD,  // VIDEO_HDMI or VIDEO_LCD
    parameter bit PLUS_RTOS = PLUS_RTOS_BUILD,  // 1: traps, interrupts, mtimer (FreeRTOS)
    parameter bit PLUS_ICACHE = PLUS_ICACHE_BUILD  // 1: the instruction cache (eduSOC)
) (
    input  logic        clk_27,         // 27 MHz oscillator

    input  logic        jtag_tck,       // the JTAG pins 6, 5, 7, 8 (soc_fcapz)
    input  logic        jtag_tms,
    input  logic        jtag_tdi,
    output logic        jtag_tdo,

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

  eduSOC #(
      .KEY_SAMPLE_US     (KEY_SAMPLE_US),
      .UART_TIMEOUT_LOG2 (UART_TIMEOUT_LOG2),
      .I2C_KHZ           (I2C_KHZ),
      .SD_BUS            (SD_BUS),
      .VIDEO_OUT         (VIDEO_OUT),
      .FCAPZ             (1'b1),
      .PLUS_RTOS         (PLUS_RTOS),
      .PLUS_ICACHE       (PLUS_ICACHE)
  ) u_soc (
      .clk_27        (clk_27),
      .jtag_tck      (jtag_tck),
      .jtag_tms      (jtag_tms),
      .jtag_tdi      (jtag_tdi),
      .jtag_tdo      (jtag_tdo),
      .btn           (btn),
      .led_n         (led_n),
      .uart_rx       (uart_rx),
      .uart_tx       (uart_tx),
      .edid_scl      (edid_scl),
      .edid_sda      (edid_sda),
      .flash_sck     (flash_sck),
      .flash_cs_n    (flash_cs_n),
      .flash_mosi    (flash_mosi),
      .flash_miso    (flash_miso),
      .sd_clk        (sd_clk),
      .sd_cmd        (sd_cmd),
      .sd_dat        (sd_dat),
      .ws2812        (ws2812),
      .i2s_bclk      (i2s_bclk),
      .i2s_lrck      (i2s_lrck),
      .i2s_din       (i2s_din),
      .pa_en         (pa_en),
      .pad_clk       (pad_clk),
      .pad_att_n     (pad_att_n),
      .pad_cmd       (pad_cmd),
      .pad_dat       (pad_dat),
      .rocker_n      (rocker_n),
      .hspi_sclk     (hspi_sclk),
      .hspi_csn      (hspi_csn),
      .hspi_dir      (hspi_dir),
      .hspi_dat      (hspi_dat),
      .vid_p         (vid_p),
      .vid_n         (vid_n),
      .lcd_r_lo      (lcd_r_lo),
      .lcd_g7        (lcd_g7),
      .lcd_b         (lcd_b),
      .lcd_de        (lcd_de),
      .lcd_clk       (lcd_clk),
      .lcd_bl        (lcd_bl),
      .lcd_hs        (lcd_hs),
      .lcd_vs        (lcd_vs),
      .O_sdram_clk   (O_sdram_clk),
      .O_sdram_cke   (O_sdram_cke),
      .O_sdram_cs_n  (O_sdram_cs_n),
      .O_sdram_ras_n (O_sdram_ras_n),
      .O_sdram_cas_n (O_sdram_cas_n),
      .O_sdram_wen_n (O_sdram_wen_n),
      .O_sdram_ba    (O_sdram_ba),
      .O_sdram_addr  (O_sdram_addr),
      .O_sdram_dqm   (O_sdram_dqm),
      .IO_sdram_dq   (IO_sdram_dq)
  );

endmodule : eduSOC_fcapz_top

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
