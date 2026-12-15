// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 13, part 2, the microSD card in SPI mode, on the Tang Nano 20K. No
//   CPU. It starts the card, reads its block 0 (the MBR) and prints what
//   is there over the UART, at 115200 baud, 8N1:
//
//     sd: OCR c0ff8000, block 0 signature 55aa
//     partition 1: type 0c, start LBA 00002000, CRC16 1a2b = 1a2b
//
//   or, when a command gets no good answer:
//
//     sd: no good answer to CMD00, R1 ff
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     sd_reader -> sd_spi (spi_master) -> the card's CLK, CMD, D0, D3
//     sd_reader -> text_printer -> uart_tx (lab 7) -> BL616 -> PC
//
//   - at power-up, and at each press of S1: start the card and read again
//     (take the card out, put another in, press S1)
//   - LED0: block 0 read; LED1: a command failed; LED2..LED4: the command
//     it got to (0 CMD0 ... 5 CMD17), a lit LED is a 1; LED5: lit while
//     it talks to the card
//==========================================================================

module lab_13_2
  import lab_13_2_pkg::*;
#(
    parameter int BIT_CLKS  = bit_clks(CLK_HZ, BAUD),  // 938 clocks a UART bit
    parameter int TICK_CLKS = 540_000,                 // button samples: every 5 ms
    parameter int MS_CLKS   = CLK_HZ / 1000            // clocks a millisecond
) (
    input  logic       clk_27,   // 27 MHz oscillator
    input  logic       btn_s1,   // S1: 1 while pressed
    output logic       uart_tx,  // to the BL616: what the PC gets

    output logic       sd_clk,   // the microSD card, in SPI mode
    output logic       sd_cmd,   // MOSI
    output logic       sd_dat3,  // CS, low: selected
    input  logic       sd_dat0,  // MISO

    output logic [5:0] led_n     // LED0..LED5: 0 lights
);

  localparam int TICK_W = $clog2(TICK_CLKS);
  localparam int I_W    = $clog2(LEN);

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
  // text is still going out waits for it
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
  // The card: sd_reader says what to send, sd_spi sends it
  //--------------------------------------
  report_t       report;
  logic          ok;
  cmd_t          cmd;
  logic          fast;
  logic          spi_cs;
  logic          spi_start;
  logic    [7:0] spi_tx;
  logic    [7:0] spi_rx;
  logic          spi_busy;
  logic    [7:0] div;  // the card clock: 400 kHz, then 18 MHz

  assign div = fast ? DIV_FAST : DIV_SLOW;

  sd_reader #(
      .MS_CLKS (MS_CLKS)
  ) u_reader (
      .clk       (clk),
      .srst_n    (srst_n),
      .go        (go),
      .idle      (reader_idle),
      .done      (reader_done),
      .report    (report),
      .ok        (ok),
      .cmd       (cmd),
      .fast      (fast),
      .spi_cs    (spi_cs),
      .spi_start (spi_start),
      .spi_tx    (spi_tx),
      .spi_rx    (spi_rx),
      .spi_busy  (spi_busy)
  );

  sd_spi u_spi (
      .arst_n  (srst_n),
      .clk     (clk),
      .div     (div),
      .cs      (spi_cs),
      .start   (spi_start),
      .tx_data (spi_tx),
      .rx_data (spi_rx),
      .busy    (spi_busy),
      .sd_clk  (sd_clk),
      .sd_cmd  (sd_cmd),
      .sd_dat3 (sd_dat3),
      .sd_dat0 (sd_dat0)
  );

  //--------------------------------------
  // The text: text_printer -> uart_tx (lab 7's) -> the PC. Two messages:
  // block 0, or the command that failed
  //--------------------------------------
  logic           tx_valid;
  logic [    7:0] tx_data;
  logic           tx_take;
  logic [I_W-1:0] first;  // the message: its first and last character
  logic [I_W-1:0] last;
  logic [    4:0] k_first;  // and the first byte of report it shows

  assign first   = ok ? I_W'(0)          : I_W'(LEN_OK);
  assign last    = ok ? I_W'(LEN_OK - 1) : I_W'(LEN - 1);
  assign k_first = ok ? 5'd2             : 5'd0;  // the good text starts at the OCR

  text_printer #(
      .LEN      (LEN),
      .TEMPLATE (TEMPLATE),
      .N_BYTES  (N_BYTES)
  ) u_printer (
      .clk     (clk),
      .srst_n  (srst_n),
      .go      (reader_done),
      .first   (first),
      .last    (last),
      .k_first (k_first),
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
  // The LED pins, low lights: read, failed, the command it got to; LED5
  // while it talks to the card (a blink: some 10 ms)
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n[5] <= reader_idle;
      if (reader_done) begin
        led_n[4:0] <= ~{cmd, ~ok, ok};
      end
    end
  end : _leds

endmodule : lab_13_2

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 13: solid storage
// -----------------------------------------------------------------------------
