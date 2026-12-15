// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 13, part 1, the SPI flash as storage, on the Tang Nano 20K. No CPU.
//   A counter that survives the power going off: at power-up, and at each
//   press of S1, it reads a count from the flash, adds 1, erases the
//   sector, programs the new count, reads it back, and prints it over the
//   UART, at 115200 baud, 8N1:
//
//     sector 0x7ff000: count 00000042
//     erased in 00051234 us, programmed in 00000411 us, read back 00000042
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     flash_store -> spi_master -> the flash's 4 pins
//     flash_store -> text_printer -> uart_tx (lab 7) -> BL616 -> PC
//
//   - STORE_ADDR, the counter's sector: the last one of the flash. One
//     below 0x100000 is the FPGA's bitstream: flash_store refuses it and
//     prints so
//   - LED0: the count read back right; LED1: it did not, or refused;
//     LED2..LED5: the count's last digit, a lit LED is a 1
//
//   Each press is one erase. The flash takes 100 000 of them, at least.
//==========================================================================

module lab_13_1
  import lab_13_1_pkg::*;
#(
    parameter int BIT_CLKS = bit_clks(CLK_HZ, BAUD),  // 938 clocks a UART bit
    parameter int SPI_DIV = 3,  // SCK = 108 MHz / (2 x (3 + 1)): 13.5 MHz
    parameter int TICK_CLKS = 540_000,  // button samples: every 5 ms
    parameter logic [23:0] STORE_ADDR = LAST_SECTOR  // the counter's sector
) (
    input  logic       clk_27,      // 27 MHz oscillator
    input  logic       btn_s1,      // S1: 1 while pressed
    output logic       uart_tx,     // to the BL616: what the PC gets

    output logic       flash_sck,   // the SPI flash
    output logic       flash_cs_n,
    output logic       flash_mosi,
    input  logic       flash_miso,

    output logic [5:0] led_n        // LED0..LED5: 0 lights
);

  localparam int         TICK_W = $clog2(TICK_CLKS);
  localparam logic [7:0] DIV    = 8'(SPI_DIV);        // spi_master's div: 8 bits
  localparam int         I_W    = $clog2(LEN);

  //--------------------------------------
  // Clock and reset: 27 MHz x 4. The reset holds until the PLL locks
  //--------------------------------------
  logic clk;
  logic srst_n;

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk_108   (clk)
  );

  //--------------------------------------
  // S1: a tick every 5 ms for the debouncer, one pulse a press
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              tick;
  logic              again;  // S1 was pressed

  always_ff @(negedge srst_n or posedge clk) begin : _tick
    if (srst_n == 1'b0) begin
      tick_cnt <= '0;
      tick     <= 1'b0;
    end
    else begin
      tick <= (tick_cnt == TICK_W'(TICK_CLKS - 1));
      if (tick_cnt == TICK_W'(TICK_CLKS - 1)) begin
        tick_cnt <= '0;
      end
      else begin
        tick_cnt <= tick_cnt + 1'b1;
      end
    end
  end : _tick

  button_press u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (tick),
      .btn    (btn_s1),
      .press  (again)
  );

  //--------------------------------------
  // When to count: once after reset, then at each S1. A press while the
  // text is still going out waits for it
  //--------------------------------------
  logic want;  // a count is due
  logic go;
  logic store_idle;
  logic store_done;
  logic printing;

  assign go = want & store_idle & ~printing;

  always_ff @(negedge srst_n or posedge clk) begin : _want
    if (srst_n == 1'b0) begin
      want <= 1'b1;  // the first count: right after reset
    end
    else begin
      want <= (want & ~go) | again;
    end
  end : _want

  //--------------------------------------
  // The flash: flash_store says what to send, spi_master sends it
  //--------------------------------------
  report_t       report;
  logic          refused;
  logic          ok;
  logic          spi_cs;
  logic          spi_start;
  logic    [7:0] spi_tx;
  logic    [7:0] spi_rx;
  logic          spi_busy;

  flash_store u_store (
      .clk       (clk),
      .srst_n    (srst_n),
      .go        (go),
      .addr      (STORE_ADDR),
      .idle      (store_idle),
      .done      (store_done),
      .report    (report),
      .refused   (refused),
      .ok        (ok),
      .spi_cs    (spi_cs),
      .spi_start (spi_start),
      .spi_tx    (spi_tx),
      .spi_rx    (spi_rx),
      .spi_busy  (spi_busy)
  );

  // the flash: mode 0 (CPOL 0, CPHA 0), MSB first: spi_master's default
  spi_master u_spi (
      .arst_n  (srst_n),
      .clk     (clk),
      .div     (DIV),
      .cs      (spi_cs),
      .start   (spi_start),
      .tx_data (spi_tx),
      .rx_data (spi_rx),
      .busy    (spi_busy),
      .sck     (flash_sck),
      .mosi    (flash_mosi),
      .cs_n    (flash_cs_n),
      .miso    (flash_miso)
  );

  //--------------------------------------
  // The text: text_printer -> uart_tx (lab 7's) -> the PC. Two messages:
  // the count, or refused
  //--------------------------------------
  logic           tx_valid;
  logic [    7:0] tx_data;
  logic           tx_take;
  logic [I_W-1:0] first;  // the message: its first and last character
  logic [I_W-1:0] last;

  assign first = refused ? I_W'(LEN_OK)  : I_W'(0);
  assign last  = refused ? I_W'(LEN - 1) : I_W'(LEN_OK - 1);

  text_printer #(
      .LEN      (LEN),
      .TEMPLATE (TEMPLATE),
      .N_BYTES  (N_BYTES)
  ) u_printer (
      .clk     (clk),
      .srst_n  (srst_n),
      .go      (store_done),
      .first   (first),
      .last    (last),
      .k_first ('0),
      .got     (report),
      .busy    (printing),
      .valid   (tx_valid),
      .data    (tx_data),
      .take    (tx_take)
  );

  uart_tx #(
      .BIT_CLKS (BIT_CLKS)
  ) u_tx (
      .clk    (clk),
      .srst_n (srst_n),
      .valid  (tx_valid),
      .data   (tx_data),
      .take   (tx_take),
      .tx     (uart_tx)
  );

  //--------------------------------------
  // The LED pins, low lights: pass, fail, the count's last digit
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else if (store_done) begin
      led_n <= ~{refused ? 4'h0 : report.count[0], ~ok, ok};
    end
  end : _leds

endmodule : lab_13_1

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 13: solid storage
// -----------------------------------------------------------------------------
