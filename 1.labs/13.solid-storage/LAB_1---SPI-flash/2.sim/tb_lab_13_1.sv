// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 13, part 1, bench: the whole chip, lab_13_1, from its pins, against
// eduSOC's flash model (5.sim/0.models/spi_flash_model.sv: the XT25F family's
// commands; an erase takes 200 us here, a program 20 us). The bench plays
// the PC: a UART receiver on uart_tx at the chip's own bit.
//
// STORE_ADDR in the user area (the default, the last sector):
//   1. power-up: the sector is erased, so the count starts: 00000001. The
//      text, the times (erase and program: the model's, within a few us),
//      the flash holds 00 00 00 01, LED0 lit, the LEDs show digit 1
//   2. S1: 00000002, the same way
//   3. S1 with 00 00 09 99 in the flash: the carry runs, 00001000
//   4. S1 while printing: the count waits for the text to end
// STORE_ADDR below 0x100000 (run-sim.sh's second run, 0x0ff000): the chip
// says refused, sends the flash no command at all, LED1 lit.
// All along: the model sees no bus error, no command while busy, no
// program or erase without write enable, no program over unerased bits,
// nothing below 0x100000 changed.
//
// WAVES=1: tb_lab_13_1.fst. TRACE=1: flash.csv, the 4 flash pins from the
// first command to the end of the program (for the README's drawing).
//==========================================================================

module tb_lab_13_1
  import lab_13_1_pkg::*;
#(
    parameter logic [23:0] STORE_ADDR = LAST_SECTOR,
    parameter int          TICK_CLKS  = 20,    // button samples (the board: 540 000)
    parameter bit          TRACE      = 1'b0,
    parameter bit          WAVES      = 1'b0
);

  localparam int  BIT_CLKS = bit_clks(CLK_HZ, BAUD);  // as the chip has it
  localparam int  T_SE_US  = 200;  // the model's erase and program times
  localparam int  T_PP_US  = 20;
  localparam bit  REFUSE   = (STORE_ADDR < USER_START);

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

  lab_13_1 #(
      .TICK_CLKS  (TICK_CLKS),
      .STORE_ADDR (STORE_ADDR)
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

  spi_flash_model #(
      .T_PP_US (T_PP_US),
      .T_SE_US (T_SE_US)
  ) u_flash (
      .sck  (flash_sck),
      .cs_n (flash_cs_n),
      .mosi (flash_mosi),
      .miso (flash_miso)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_13_1.fst");
      $dumpvars(0, tb_lab_13_1);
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
  // The flash pins: commands
  //--------------------------------------
  int n_cmds = 0;  // CS_n falls
  int fd = 0;

  always @(negedge flash_cs_n) begin
    n_cmds++;
  end

  always @(flash_cs_n or flash_sck or flash_mosi or flash_miso) begin
    if (fd != 0) begin
      $fwrite(fd, "%0.3f,%b,%b,%b,%b\n", $realtime / 1ns, flash_cs_n, flash_sck, flash_mosi,
              flash_miso);
    end
  end

  //--------------------------------------
  // What the PC must see
  //--------------------------------------
  // a number in 8 decimal digits, zeros in front (%08d: JanusHDL pads with
  // spaces, Verilator with zeros)
  function automatic string dec8(input int v);
    string s;
    s = $sformatf("%0d", v);
    while (s.len() < 8) begin
      s = {"0", s};
    end
    return s;
  endfunction

  // the text, and what the times say: "erased in ######## us" and the program's
  function automatic string line1(input int count);
    return $sformatf("sector 0x%06x: count %s\015\n", STORE_ADDR, dec8(count));
  endfunction

  // one count's text: line 1 exact, line 2 with the times read from it
  task automatic check_count(input int from, input int count, input string what,
                           input bit last = 1'b1);  // last: the LEDs and the flash show it
    string want1, got1, got2, want2, digits;
    int    l1, e_us, p_us;
    want1  = line1(count);
    digits = dec8(count);
    l1     = want1.len();
    got1 = text.substr(from, from + l1 - 1);
    check(got1 == want1, $sformatf("%s: line 1 is\n%s\nwant\n%s", what, got1, want1));
    got2 = text.substr(from + l1, from + LEN_OK - 1);
    e_us = got2.substr(10, 17).atoi();
    p_us = got2.substr(37, 44).atoi();
    want2 = $sformatf("erased in %s us, programmed in %s us, read back %s\015\n", dec8(e_us),
                      dec8(p_us), dec8(count));
    check(got2 == want2, $sformatf("%s: line 2 is\n%s\nwant\n%s", what, got2, want2));
    check((e_us >= T_SE_US) && (e_us <= T_SE_US + 5), $sformatf("%s: erase %0d us, the model %0d",
                                                                what, e_us, T_SE_US));
    check((p_us >= T_PP_US) && (p_us <= T_PP_US + 5), $sformatf("%s: program %0d us, the model %0d",
                                                                what, p_us, T_PP_US));
    if (last) begin
    check(led_n === ~{4'(count % 10), 1'b0, 1'b1}, $sformatf("%s: LEDs %b, want %b", what, ~led_n,
                                                              {4'(count % 10), 1'b0, 1'b1}));
    check({u_flash.rd(STORE_ADDR), u_flash.rd(STORE_ADDR + 1), u_flash.rd(STORE_ADDR + 2),
           u_flash.rd(STORE_ADDR + 3)} == 32'(digits.atohex()),
          $sformatf("%s: the flash does not hold %s", what, digits));
    end
    $display("%t %s:\n%s", $realtime, what, text.substr(from, from + LEN_OK - 3));
  endtask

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

  // a hang fails: the tests' own time limits add up to 100 ms
  initial begin : watchdog
    #200ms;
    $display("FAIL: tb_lab_13_1, timeout");
    $finish;
  end

  initial begin : tests
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    if (REFUSE) begin
      string want;
      want = $sformatf("sector 0x%06x: refused, the bitstream is there\015\n", STORE_ADDR);
      wait_chars(LEN_REFUSED, 10_000);
      check(text == want, $sformatf("refused: the text is\n%s\nwant\n%s", text, want));
      check(led_n === 6'b111101, $sformatf("refused: LEDs %b, want LED1 alone", ~led_n));
      repeat (1000) @(posedge dut.clk);
      press_s1();
      wait_chars(2 * LEN_REFUSED, 10_000);
      check(n_cmds == 0, $sformatf("refused: %0d flash commands, want 0", n_cmds));
      $display("%t refused:\n%s", $realtime, text.substr(0, LEN_REFUSED - 3));
    end
    else begin
      if (TRACE) begin
        fd = $fopen("flash.csv", "w");
        $fwrite(fd, "t_ns,cs_n,sck,mosi,miso\n");
      end

      // 1. power-up: from an erased sector
      wait_chars(LEN_OK, 20_000);
      if (fd != 0) begin
        $fclose(fd);
        fd = 0;
      end
      check_count(0, 1, "power-up");
      check(n_cmds == 8, $sformatf("power-up: %0d flash commands, want 8 (and the polls)", n_cmds));

      // 2. S1
      repeat (1000) @(posedge dut.clk);
      press_s1();
      wait_chars(2 * LEN_OK, 20_000);
      check_count(LEN_OK, 2, "S1");

      // 3. the carry: 999 + 1
      repeat (1000) @(posedge dut.clk);
      u_flash.mem[STORE_ADDR+2] = 8'h09;
      u_flash.mem[STORE_ADDR+3] = 8'h99;
      press_s1();
      wait_chars(3 * LEN_OK, 20_000);
      check_count(2 * LEN_OK, 1000, "S1 from 00000999");

      // 4. S1 while printing: the count waits for the text
      repeat (1000) @(posedge dut.clk);
      press_s1();
      wait (n_chars == 3 * LEN_OK + 20);
      check(u_flash.erases == 4, $sformatf("4 counts: %0d erases", u_flash.erases));
      press_s1();
      repeat (2000) @(posedge dut.clk);  // a count not held back would have erased by now
      check(u_flash.erases == 4, "S1 while printing: an erase before the text ended");
      wait_chars(5 * LEN_OK, 40_000);
      check_count(3 * LEN_OK, 1001, "S1, then S1 while printing (1)", 1'b0);
      check_count(4 * LEN_OK, 1002, "S1, then S1 while printing (2)");
      check(u_flash.erases == 5 && u_flash.programs == 5,
            $sformatf("%0d erases, %0d programs, want 5 each", u_flash.erases, u_flash.programs));
    end

    repeat (2000) @(posedge dut.clk);
    check((u_flash.errors == 0) && (u_flash.bad_writes == 0),
          $sformatf("the flash model: %0d errors, %0d writes in the bitstream", u_flash.errors,
                    u_flash.bad_writes));
    $display("tb_lab_13_1: STORE_ADDR %06x, %0d characters, %0d flash commands, %0d errors",
             STORE_ADDR, n_chars, n_cmds, errors);
    $display("%s: tb_lab_13_1", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_lab_13_1

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 13: solid storage
// -----------------------------------------------------------------------------
