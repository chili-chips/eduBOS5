// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 10 bench: the whole chip, lab_10, from its pins. The flash is
// eduSOC's model of the board's XT25F64F (5.sim/0.models/spi_flash_model.sv:
// ID 0b 40 17; its first 16 bytes a5 b4 87 ...). The bench plays the PC: it
// reads uart_tx as a UART receiver at the chip's own bit, BIT_CLKS clocks,
// sampling in the middle of each bit.
//
// The tests, in order:
//   1. power-up: the chip reads the flash by itself and prints the two
//      lines; they must be the C example's, byte for byte. The LEDs show
//      the ID's last byte, 0x17
//   2. S1: one press, the same two lines again
//   3. S1 while printing: the read waits for the line to end, then the
//      lines come a third time, whole
// And all along: the model sees no bus error (SCK low when CS_n falls,
// whole bytes), SCK runs at 108 MHz / (2 x (SPI_DIV + 1)), and the chip
// reads the flash exactly once per print (2 commands each).
//
// TRACE=1: spi_id.csv, the 4 flash pins during the first command (9f and
// the ID), for the timing drawing of the README.
// WAVES=1: tb_lab_10.fst.
//==========================================================================

module tb_lab_10
  import lab_10_pkg::*;
#(
    parameter int SPI_DIV   = 3,
    parameter int TICK_CLKS = 20,    // button samples (the board: 540 000)
    parameter bit TRACE     = 1'b0,
    parameter bit WAVES     = 1'b0
);

  localparam int BIT_CLKS = bit_clks(CLK_HZ, BAUD);  // as the chip has it
  localparam realtime T_CLK = 1s / CLK_HZ;

  //--------------------------------------
  // The chip and the flash
  //--------------------------------------
  logic       clk_27 = 1'b0;
  logic       btn_s1 = 1'b0;
  logic       uart_tx;
  logic       flash_sck;
  logic       flash_cs_n;
  logic       flash_mosi;
  logic       flash_miso;
  logic [5:0] led_n;

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_10 #(
      .SPI_DIV   (SPI_DIV),
      .TICK_CLKS (TICK_CLKS)
  ) dut (
      .clk_27     (clk_27),
      .btn_s1     (btn_s1),
      .uart_tx    (uart_tx),
      .flash_sck  (flash_sck),
      .flash_cs_n (flash_cs_n),
      .flash_mosi (flash_mosi),
      .flash_miso (flash_miso),
      .led_n      (led_n)
  );

  spi_flash_model u_flash (
      .sck  (flash_sck),
      .cs_n (flash_cs_n),
      .mosi (flash_mosi),
      .miso (flash_miso)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_10.fst");
      $dumpvars(0, tb_lab_10);
    end
  end

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      $display("ERROR %t: %s", $realtime, what);
    end
  endtask

  //--------------------------------------
  // The PC: a UART receiver on uart_tx, on the chip's clock
  //--------------------------------------
  string text = "";  // all that came in
  int n_chars = 0;

  initial begin : pc_uart
    logic [7:0] b;
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    forever begin
      @(negedge uart_tx);  // a start bit
      repeat (BIT_CLKS / 2) @(posedge dut.clk);
      check(uart_tx === 1'b0, "UART: the start bit is not 0 in its middle");
      if (uart_tx !== 1'b0) continue;  // a false start: no byte, as a real UART
      for (int i = 0; i < 8; i++) begin
        repeat (BIT_CLKS) @(posedge dut.clk);
        b[i] = uart_tx;
      end
      repeat (BIT_CLKS) @(posedge dut.clk);
      check(uart_tx === 1'b1, "UART: the stop bit is not 1");
      text = {text, $sformatf("%c", b)};
      n_chars++;
    end
  end

  //--------------------------------------
  // The flash pins: commands, and SCK's speed
  //--------------------------------------
  int n_cmds = 0;  // CS_n falls
  int n_rise = 0;  // rising SCK edges since CS_n fell
  realtime t_rise = 0;
  int fd = 0;

  always @(negedge flash_cs_n) begin
    n_cmds++;
    n_rise = 0;
  end

  // a full SCK period inside a byte (rising edges 2 to 8): 2 x (SPI_DIV + 1) clocks
  always @(posedge flash_sck) begin
    if (n_rise % 8 != 0) begin
      check(($realtime - t_rise > 2 * (SPI_DIV + 1) * T_CLK - 0.1ns) &&
            ($realtime - t_rise < 2 * (SPI_DIV + 1) * T_CLK + 0.1ns),
            $sformatf("SCK period %0.2f ns, want %0.2f", ($realtime - t_rise) / 1ns,
                      2 * (SPI_DIV + 1) * T_CLK / 1ns));
    end
    t_rise = $realtime;
    n_rise++;
  end

  always @(flash_cs_n or flash_sck or flash_mosi or flash_miso) begin
    if (fd != 0) begin
      $fwrite(fd, "%0.3f,%b,%b,%b,%b\n", $realtime / 1ns, flash_cs_n, flash_sck, flash_mosi,
              flash_miso);
    end
  end

  //--------------------------------------
  // What the PC must see: the C example's two lines
  //--------------------------------------
  function automatic string want_lines();
    string s;
    s = $sformatf("flash ID: %02x %02x %02x\015\nbytes at 0x000000:", u_flash.JEDEC_ID[23:16],
                  u_flash.JEDEC_ID[15:8], u_flash.JEDEC_ID[7:0]);
    for (int i = 0; i < 16; i++) begin
      s = {s, $sformatf(" %02x", 8'(8'ha5 ^ (i * 8'h11)))};
    end
    return {s, "\015\n"};
  endfunction

  task automatic wait_chars(input int n, input int timeout_us);
    fork
      begin
        wait (n_chars >= n);
      end
      begin
        #(timeout_us * 1us);
        check(0, $sformatf("timeout: %0d characters, want %0d", n_chars, n));
      end
    join_any
    disable fork;
  endtask

  // S1 held for a while: the debouncer needs 3 ticks in a row
  task automatic press_s1();
    btn_s1 <= 1'b1;
    repeat (10 * TICK_CLKS) @(posedge dut.clk);
    btn_s1 <= 1'b0;
  endtask

  // a hang fails: the tests take about 31 ms
  initial begin : watchdog
    #100ms;
    $display("FAIL: tb_lab_10, timeout");
    $finish;
  end

  initial begin : tests
    string w;
    int    len;
    w   = want_lines();
    len = w.len();
    if (TRACE) begin
      fd = $fopen("spi_id.csv", "w");
      $fwrite(fd, "t_ns,cs_n,sck,mosi,miso\n");
    end

    // 1. power-up
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    wait (flash_cs_n === 1'b0);
    wait (flash_cs_n === 1'b1);  // the end of the first command, 9f
    if (fd != 0) begin
      #1ns;  // the CS_n edge goes into the file first
      $fclose(fd);
      fd = 0;
    end
    wait_chars(len, 10_000);
    check(text == w, $sformatf("power-up: the lines are\n%s\nwant\n%s", text, w));
    check(led_n === ~u_flash.JEDEC_ID[5:0], $sformatf("LEDs %b, want %b (0x17, lit = 1)", ~led_n,
                                                      u_flash.JEDEC_ID[5:0]));
    check(n_cmds == 2, $sformatf("power-up: %0d flash commands, want 2", n_cmds));
    $display("%t power-up: %0d characters:\n%s", $realtime, len, text.substr(0, len - 3));

    // 2. S1
    repeat (1000) @(posedge dut.clk);
    press_s1();
    wait_chars(2 * len, 10_000);
    check(text == {w, w}, "S1: the lines are not the same again");
    check(n_cmds == 4, $sformatf("S1: %0d flash commands, want 4", n_cmds));

    // 3. S1 in the middle of a print: no read until it ends
    repeat (1000) @(posedge dut.clk);
    press_s1();
    wait (n_chars == 2 * len + 20);
    press_s1();
    check(n_cmds == 6, $sformatf("S1 while printing: %0d flash commands, want 6", n_cmds));
    wait_chars(4 * len, 20_000);
    check(text == {w, w, w, w}, "S1 while printing: the lines are not whole");
    check(n_cmds == 8, $sformatf("S1 while printing: %0d flash commands, want 8", n_cmds));

    repeat (2000) @(posedge dut.clk);
    check(n_chars == 4 * len, $sformatf("%0d characters, want %0d", n_chars, 4 * len));
    check((u_flash.errors == 0) && (u_flash.bad_writes == 0),
          $sformatf("the flash model: %0d bus errors, %0d writes", u_flash.errors,
                    u_flash.bad_writes));
    $display("tb_lab_10: %0d lines printed, %0d flash commands, %0d errors", 2 * n_chars / len,
             n_cmds, errors);
    $display("%s: tb_lab_10", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_lab_10

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 10: SPI master
// -----------------------------------------------------------------------------
