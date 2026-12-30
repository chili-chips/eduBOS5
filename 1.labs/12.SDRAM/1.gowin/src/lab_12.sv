// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 12, SDRAM, on the Tang Nano 20K. No CPU. It fills the 8 MB SDRAM
//   in the chip's package with a pattern, reads it all back, counts the
//   wrong words, and prints one line over the UART, at 115200 baud, 8N1:
//
//     SDRAM: 8 MB, pattern 1: written, read back, 0 errors, 351 ms
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n; ce: every second clock
//     sdram_tester -> sdram_ctrl (eduSOC's) -> the SDRAM's pins
//     sdram_tester -> sdram_printer -> uart_tx (lab 7) -> BL616 -> PC
//
//   - at power-up, and at each press of S1: test again, with the next of
//     4 patterns
//   - LED0: the last test passed (0 errors)
//   - LED1: the last test failed
//   - LED5: a test runs
//
//   One clock runs it all. The SDRAM steps at 54 MHz, in the clocks of ce.
//==========================================================================

module lab_12
  import lab_12_pkg::*;
  import sdram_pkg::*;
#(
    parameter int BIT_CLKS        = bit_clks(CLK_HZ, BAUD),  // 938 clocks a UART bit
    parameter int N_WORDS         = 2 ** ADDR_WIDTH,         // the words tested: all 2M (8 MB)
    parameter int TICK_CLKS       = 540_000,                 // button samples: every 5 ms

    // sdram_ctrl's, part 2 of the lab: smarter and faster
    parameter bit OPEN_PAGE       = 1'b0,                    // 1: keep each bank's row open
    parameter bit LAZY_REFRESH    = 1'b0,                    // 1: refresh while the bus is idle
    parameter bit BANK_INTERLEAVE = 1'b0,                    // 1: the address is row, bank, column
    parameter bit BANK_XOR        = 1'b0                     // 1: and the bank XORs the row in
) (
    input  logic        clk_27,         // 27 MHz oscillator
    input  logic        btn_s1,         // S1: 1 while pressed
    output logic        uart_tx,        // to the BL616: what the PC gets

    // the SDRAM in the package: Gowin finds the pins by these names, so they
    // keep its upper-case prefix
    // verilog_lint: waive-start signal-name-style
    output logic        O_sdram_clk,
    output logic        O_sdram_cke,
    output logic        O_sdram_cs_n,
    output logic        O_sdram_ras_n,
    output logic        O_sdram_cas_n,
    output logic        O_sdram_wen_n,
    output logic [ 1:0] O_sdram_ba,
    output logic [10:0] O_sdram_addr,
    output logic [ 3:0] O_sdram_dqm,
    inout  wire  [31:0] IO_sdram_dq,
    // verilog_lint: waive-stop signal-name-style

    output logic [5:0]  led_n           // LED0..LED5: 0 lights
);

  localparam int TICK_W = $clog2(TICK_CLKS);

  //--------------------------------------
  // Clock and reset: 27 MHz x 4. The reset holds until the PLL locks.
  // ce: high every second clock, the SDRAM's 54 MHz
  //--------------------------------------
  logic clk;
  logic srst_n;
  logic ce;

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  always_ff @(negedge srst_n or posedge clk) begin : _ce
    if (srst_n == 1'b0) begin
      ce <= 1'b0;
    end
    else begin
      ce <= ~ce;
    end
  end : _ce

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
  // When to test: once after reset, then at each S1, with the next
  // pattern. A press while the line is still going out waits for it
  //--------------------------------------
  logic           want;  // a test is due
  logic           go;
  logic           testing;
  logic           printing;
  logic           tested;  // one clock: the result is in
  logic     [1:0] pattern;  // the next run's
  logic     [1:0] ran;  // the last run's, for the line
  decimal_t       errors;
  decimal_t       ms;

  assign go = want & ~testing & ~printing;

  always_ff @(negedge srst_n or posedge clk) begin : _want
    if (srst_n == 1'b0) begin
      want    <= 1'b1;  // the first test: right after reset
      pattern <= '0;
      ran     <= '0;
    end
    else begin
      want <= (want & ~go) | again;
      if (go) begin
        ran     <= pattern;
        pattern <= pattern + 1'b1;  // the next run, the next seed
      end
    end
  end : _want

  //--------------------------------------
  // The test, and the controller between it and the pins
  //--------------------------------------
  logic        vld;
  core_addr_t  addr;
  sdram_dqm_t  we;
  sdram_data_t wdat;
  logic        rdy;
  sdram_data_t rdat;

  sdram_tester #(
      .N_WORDS (N_WORDS)
  ) u_tester (
      .clk     (clk),
      .srst_n  (srst_n),
      .go      (go),
      .pattern (pattern),
      .busy    (testing),
      .done    (tested),
      .errors  (errors),
      .ms      (ms),
      .vld     (vld),
      .addr    (addr),
      .we      (we),
      .wdat    (wdat),
      .rdy     (rdy),
      .rdat    (rdat)
  );

  sdram_if pad ();

  sdram_ctrl #(
      .CLK_MHZ         (CLK_MHZ),
      .OPEN_PAGE       (OPEN_PAGE),
      .LAZY_REFRESH    (LAZY_REFRESH),
      .BANK_INTERLEAVE (BANK_INTERLEAVE),
      .BANK_XOR        (BANK_XOR)
  ) u_sdram (
      .arst_n   (srst_n),
      .clk      (clk),
      .ce       (ce),
      .vld      (vld),
      .addr     (addr),
      .we       (we),
      .wdat     (wdat),
      .rdy      (rdy),
      .rdat     (rdat),
      .pad      (pad),
      .sdram_dq (IO_sdram_dq)
  );

  assign O_sdram_clk   = pad.clk;
  assign O_sdram_cke   = pad.cke;
  assign O_sdram_cs_n  = pad.cs_n;
  assign O_sdram_ras_n = pad.ras_n;
  assign O_sdram_cas_n = pad.cas_n;
  assign O_sdram_wen_n = pad.wen_n;
  assign O_sdram_ba    = pad.ba;
  assign O_sdram_addr  = pad.addr;
  assign O_sdram_dqm   = pad.dqm;

  //--------------------------------------
  // The line: sdram_printer -> uart_tx (lab 7's) -> the PC
  //--------------------------------------
  logic       tx_valid;
  logic [7:0] tx_data;
  logic       tx_take;

  sdram_printer #(
      .N_WORDS (N_WORDS)
  ) u_printer (
      .clk     (clk),
      .srst_n  (srst_n),
      .go      (tested),
      .pattern (ran),
      .errors  (errors),
      .ms      (ms),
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
  // The LED pins, low lights: passed, failed, testing
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      led_n <= '1;
    end
    else begin
      led_n[5] <= ~testing;
      if (tested) begin
        led_n[0] <= (errors != '0);
        led_n[1] <= (errors == '0);
      end
    end
  end : _leds

endmodule : lab_12

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 12: SDRAM
// -----------------------------------------------------------------------------
