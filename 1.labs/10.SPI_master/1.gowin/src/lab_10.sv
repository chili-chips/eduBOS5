// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 10, SPI master, on the Tang Nano 20K. No CPU. It reads the
//   on-board SPI flash (the one that holds the FPGA's bitstream) and
//   prints what it got over the UART, at 115200 baud, 8N1:
//
//     flash ID: 0b 40 17
//     bytes at 0x000000: ff ff ... (the start of the bitstream)
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     flash_reader -> spi_master -> the flash's 4 pins
//     flash_reader -> line_printer -> uart_tx (lab 7) -> BL616 -> PC
//
//   - at power-up, and at each press of S1: read and print again
//   - LED0..LED5: the ID's last byte (its 6 low bits; 0x17: the size,
//     2^23 bytes = 8 MB), a lit LED is a 1
//
//   One clock runs it all. SCK is no clock of the FPGA: spi_master makes
//   it from a counter, as lab 7 makes its UART bits.
//==========================================================================

module lab_10
  import lab_10_pkg::*;
#(
    parameter int BIT_CLKS  = bit_clks(CLK_HZ, BAUD),  // 938 clocks a UART bit
    parameter int SPI_DIV   = 3,                       // SCK = 108 MHz / (2 x (3 + 1)): 13.5 MHz
    parameter int TICK_CLKS = 540_000                  // button samples: every 5 ms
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
  // When to read: once after reset, then at each S1. A press while the
  // last line is still going out waits for it
  //--------------------------------------
  logic want;  // a read is due
  logic go;
  logic reader_idle;
  logic reader_done;
  logic printing;

  assign go = want & reader_idle & ~printing;

  always_ff @(negedge srst_n or posedge clk) begin : _want
    if (srst_n == 1'b0) begin
      want <= 1'b1;  // the first read: right after reset
    end
    else begin
      want <= (want & ~go) | again;
    end
  end : _want

  //--------------------------------------
  // The flash: flash_reader says what to send, spi_master sends it
  //--------------------------------------
  got_t       got;
  logic       spi_cs;
  logic       spi_start;
  logic [7:0] spi_tx;
  logic [7:0] spi_rx;
  logic       spi_busy;

  flash_reader u_reader (
      .clk       (clk),
      .srst_n    (srst_n),
      .go        (go),
      .idle      (reader_idle),
      .done      (reader_done),
      .got       (got),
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
  // The text: line_printer -> uart_tx (lab 7's) -> the PC
  //--------------------------------------
  logic       tx_valid;
  logic [7:0] tx_data;
  logic       tx_take;

  line_printer u_printer (
      .clk    (clk),
      .srst_n (srst_n),
      .go     (reader_done),
      .got    (got),
      .busy   (printing),
      .valid  (tx_valid),
      .data   (tx_data),
      .take   (tx_take)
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
  // The LED pins: the ID's last byte, low lights
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else if (reader_done) begin
      led_n <= ~got[N_ID-1][5:0];
    end
  end : _leds

endmodule : lab_10

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 10: SPI master
// -----------------------------------------------------------------------------
