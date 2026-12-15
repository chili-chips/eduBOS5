// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The microSD card in SPI mode: an spi_master (mode 0, most significant
//   bit first) on the card's pins. The card speaks SPI on four of its six
//   pins:
//
//     card pin   SD bus name   in SPI mode   here
//     CLK        CLK           SCK           sd_clk
//     CMD        CMD           MOSI (DI)     sd_cmd
//     D0         DAT0          MISO (DO)     sd_dat0
//     D3         CD/DAT3       CS            sd_dat3, low: selected
//     D1, D2     DAT1, DAT2    not used      (pull-ups on the board)
//
//   The protocol is the user's, a byte at a time: power-up clocks with CS
//   high, CMD0 with CS low (the card goes into SPI mode), then commands of
//   6 bytes, each answered by R1 within 1 to 8 bytes (SD Physical Layer
//   Simplified Specification, chapter 7). A byte: pulse start, wait until
//   busy falls, rx_data holds the byte from the card.
//
//   The card clock: SCK = clk / (2 x (div + 1)). At most 400 kHz until the
//   card is ready (ACMD41), then up to 25 MHz; at 108 MHz, div 134 gives
//   400 kHz, div 2 gives 18 MHz. spi_master needs div >= 1.
//
//   This file, spi_master.sv and sd_pkg.sv (the CRC7) are all the SPI mode
//   needs: no part of the native SD bus (sd_bus.sv).
//==========================================================================

module sd_spi (
    input  logic       arst_n,
    input  logic       clk,

    input  logic [7:0] div,      // half an SCK period: div + 1 clocks
    input  logic       cs,       // 1: CS (D3) low, the card selected
    input  logic       start,    // one clock: send tx_data
    input  logic [7:0] tx_data,
    output logic [7:0] rx_data,  // the byte from the card, valid when busy falls
    output logic       busy,

    output logic       sd_clk,   // pins
    output logic       sd_cmd,   // MOSI
    output logic       sd_dat3,  // CS_n
    input  logic       sd_dat0   // MISO
);

  // mode 0, MSB first: spi_master's defaults, as the SD card wants them
  spi_master u_spi (
      .arst_n  (arst_n),
      .clk     (clk),
      .div     (div),
      .cs      (cs),
      .start   (start),
      .tx_data (tx_data),
      .rx_data (rx_data),
      .busy    (busy),
      .sck     (sd_clk),
      .mosi    (sd_cmd),
      .cs_n    (sd_dat3),
      .miso    (sd_dat0)
  );

endmodule : sd_spi

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
