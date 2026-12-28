// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 12 bench: the whole chip, lab_12, from its pins, with the SDRAM
// model (5.sim/0.models/sdram_model.sv) on the SDRAM pins: it checks every
// command against the datasheets. The bench plays the PC: it reads uart_tx
// as a UART receiver at the chip's own bit, BIT_CLKS clocks. The test runs
// over N_WORDS words (the chip: all 2M), to keep the bench short.
//
// The tests, in order:
//   1. power-up: the chip tests by itself and prints
//        SDRAM: 32 KB, pattern 1: written, read back, 0 errors, 1 ms
//      LED0 (passed) lights
//   2. S1: pattern 2. While the chip reads back, the bench flips a bit of
//      the last word in the SDRAM: "1 errors"; LED1 (failed) lights
//   3. S1: pattern 3, 0 errors again; LED0
// And all along: the SDRAM model sees no violation, and each line's ms is
// the time the test took, as the bench counts it.
//
// WAVES=1: tb_lab_12.fst. OPEN_PAGE, LAZY_REFRESH, BANK_INTERLEAVE,
// BANK_XOR: sdram_ctrl's (lab 12, part 2).
//==========================================================================

module tb_lab_12
  import lab_12_pkg::*;
#(
    parameter int N_WORDS   = 2 ** 13,  // 32 KB (the chip: 2M words, 8 MB)
    parameter int TICK_CLKS = 20,       // button samples (the board: 540 000)
    parameter bit WAVES     = 1'b0,
    // sdram_ctrl's (lab 12, part 2)
    parameter bit OPEN_PAGE       = 1'b0,
    parameter bit LAZY_REFRESH    = 1'b0,
    parameter bit BANK_INTERLEAVE = 1'b0,
    parameter bit BANK_XOR        = 1'b0
);

  localparam int BIT_CLKS = bit_clks(CLK_HZ, BAUD);  // as the chip has it
  localparam int LINE_US = 20_000 + N_WORDS / 4;  // a test and its line: 150 ns a word, and more

  //--------------------------------------
  // The chip and the SDRAM
  //--------------------------------------
  logic        clk_27 = 1'b0;
  logic        btn_s1 = 1'b0;
  logic        uart_tx;
  logic [ 5:0] led_n;
  logic        sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_wen_n;
  logic [ 1:0] sdram_ba;
  logic [10:0] sdram_addr;
  logic [ 3:0] sdram_dqm;
  wire  [31:0] sdram_dq;

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_12 #(
      .N_WORDS         (N_WORDS),
      .TICK_CLKS       (TICK_CLKS),
      .OPEN_PAGE       (OPEN_PAGE),
      .LAZY_REFRESH    (LAZY_REFRESH),
      .BANK_INTERLEAVE (BANK_INTERLEAVE),
      .BANK_XOR        (BANK_XOR)
  ) dut (
      .clk_27        (clk_27),
      .btn_s1        (btn_s1),
      .uart_tx       (uart_tx),
      .O_sdram_clk   (sdram_clk),
      .O_sdram_cke   (sdram_cke),
      .O_sdram_cs_n  (sdram_cs_n),
      .O_sdram_ras_n (sdram_ras_n),
      .O_sdram_cas_n (sdram_cas_n),
      .O_sdram_wen_n (sdram_wen_n),
      .O_sdram_ba    (sdram_ba),
      .O_sdram_addr  (sdram_addr),
      .O_sdram_dqm   (sdram_dqm),
      .IO_sdram_dq   (sdram_dq),
      .led_n         (led_n)
  );

  sdram_model u_sdram (
      .clk   (sdram_clk),
      .cke   (sdram_cke),
      .cs_n  (sdram_cs_n),
      .ras_n (sdram_ras_n),
      .cas_n (sdram_cas_n),
      .we_n  (sdram_wen_n),
      .ba    (sdram_ba),
      .addr  (sdram_addr),
      .dqm   (sdram_dqm),
      .dq    (sdram_dq)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_12.fst");
      $dumpvars(0, tb_lab_12);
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

  // the clocks each test takes, as the chip counts its ms
  int busy_clks = 0;
  always @(posedge dut.clk) begin
    if (dut.go) begin
      busy_clks = 0;
    end
    else if (dut.testing) begin
      busy_clks++;
    end
  end

  task automatic wait_line(input int from, input int timeout_us);
    fork
      begin
        wait ((n_chars > from) && (text[text.len()-1] == 8'h0a));
      end
      begin
        #(timeout_us * 1us);
        check(0, $sformatf("timeout: %0d characters", n_chars));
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

  // one test's line, and the LEDs after it: LED0 passed, LED1 failed
  task automatic check_line(input string test, input int from, input int pattern,
                            input int wrong);
    string want;
    string got;
    want = $sformatf("SDRAM: %0d %s, pattern %0d: written, read back, %0d errors, %0d ms\015\n",
                     (N_WORDS >= 2 ** 18) ? N_WORDS / 2 ** 18 : N_WORDS / 2 ** 8,
                     (N_WORDS >= 2 ** 18) ? "MB" : "KB", pattern, wrong, busy_clks / MS_CLKS);
    got = text.substr(from, text.len() - 1);
    check(got == want, $sformatf("%s: the line is\n%s\nwant\n%s", test, got, want));
    check(led_n[1:0] === ((wrong == 0) ? 2'b10 : 2'b01), $sformatf(
          "%s: LED1, LED0 %b, want %b", test, ~led_n[1:0], (wrong == 0) ? 2'b01 : 2'b10));
    $display("%t %s: %s", $realtime, test, got.substr(0, got.len() - 3));
  endtask

  // the row's bits XORed, 2 at a time (BANK_XOR)
  function automatic int row_fold(input int r);
    int f = 0;
    for (int i = 0; i < 11; i += 2) begin
      f ^= (r >> i) % 4;
    end
    return f;
  endfunction

  // the last word tested, in the model's memory ({bank, row, column});
  // BANK_INTERLEAVE: the bus address is {row, bank, column}; BANK_XOR:
  // the bank XORs the row in
  localparam int LAST = N_WORDS - 1;
  localparam int LAST_BANK = (LAST / 256 % 4) ^ (BANK_XOR ? row_fold(LAST / 1024) : 0);
  localparam int LAST_WORD = BANK_INTERLEAVE ?
      LAST_BANK * 2 ** 19 + (LAST / 1024) * 256 + LAST % 256 : LAST;

  // a hang fails: three tests and their lines
  initial begin : watchdog
    #(4 * LINE_US * 1us);
    $display("FAIL: tb_lab_12, timeout");
    $finish;
  end

  initial begin : tests
    int at;

    // 1. power-up
    at = 0;
    wait_line(at, LINE_US);
    check_line("1. power-up", at, 1, 0);

    // 2. S1, and a bit flipped in the SDRAM while the chip reads back
    at = n_chars;
    press_s1();
    wait (dut.testing && dut.vld && (dut.we == '0));  // reading
    u_sdram.mem[LAST_WORD] = u_sdram.mem[LAST_WORD] ^ 32'h0000_0100;
    wait_line(at, LINE_US);
    check_line("2. a bit flipped", at, 2, 1);

    // 3. S1: all well again
    at = n_chars;
    press_s1();
    wait_line(at, LINE_US);
    check_line("3. again", at, 3, 0);

    check(u_sdram.errors == 0, $sformatf("the SDRAM model: %0d violation(s); the first:\n%s",
                                         u_sdram.errors, u_sdram.first_error));
    $display("tb_lab_12: 3 lines; the model saw %0d writes, %0d reads, %0d REFRESH, %0d violations",
             u_sdram.n_write, u_sdram.n_read, u_sdram.n_refresh, u_sdram.errors);
    $display("%s: tb_lab_12", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_lab_12

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 12: SDRAM
// -----------------------------------------------------------------------------
