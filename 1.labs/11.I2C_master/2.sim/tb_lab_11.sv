// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 11 bench: the whole chip, lab_11, from its pins. The monitor is
// eduSOC's EDID model (5.sim/0.models/edid_model.sv): an I2C memory at
// 0x50 that also checks the master's timing against the I2C specification
// at 100 kHz. The bench gives it the EDID of eduSOC's own bench (maker
// EDU, name eduSOC-MON), with pull-ups on SCL and SDA. It plays the PC: it
// reads uart_tx as a UART receiver at the chip's own bit, BIT_CLKS clocks.
//
// The tests, in order:
//   1. power-up: the chip reads the 128 bytes by itself and prints
//        EDID: maker EDU, name eduSOC-MON, checksum OK
//      LED0 (the monitor answered) and LED1 (the checksum) light
//   2. one byte of the EDID changed, then S1: the same line, but
//      "checksum BAD"; LED1 goes dark
//   3. the monitor gone (the model no longer answers), then S1:
//        EDID: no ACK at 0x50, no monitor?
//      LED0 goes dark
// And all along: the model sees no timing violation, and 128 bytes are
// read for each of the first two lines.
//
// WAVES=1: tb_lab_11.fst.
//==========================================================================

module tb_lab_11
  import lab_11_pkg::*;
#(
    parameter int TICK_CLKS = 20,    // button samples (the board: 540 000)
    parameter bit WAVES     = 1'b0
);

  localparam int BIT_CLKS = bit_clks(CLK_HZ, BAUD);  // as the chip has it

  //--------------------------------------
  // The chip and the monitor
  //--------------------------------------
  logic       clk_27 = 1'b0;
  logic       btn_s1 = 1'b0;
  logic       uart_tx;
  wire        edid_scl;
  wire        edid_sda;
  logic [5:0] led_n;
  logic       monitor = 1'b0;  // the model answers

  pullup (edid_scl);  // the board's 2.2k resistors
  pullup (edid_sda);

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_11 #(
      .TICK_CLKS (TICK_CLKS)
  ) dut (
      .clk_27   (clk_27),
      .btn_s1   (btn_s1),
      .uart_tx  (uart_tx),
      .edid_scl (edid_scl),
      .edid_sda (edid_sda),
      .led_n    (led_n)
  );

  edid_model #(
      .ADDR (7'h50),
      .KHZ  (100)
  ) u_edid (
      .scl (edid_scl),
      .sda (edid_sda),
      .en  (monitor)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_11.fst");
      $dumpvars(0, tb_lab_11);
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
  // The EDID: eduSOC's bench's (5.sim/2.soc-rtl/tb_soc.sv)
  //--------------------------------------
  task automatic load_edid();
    logic  [7:0] e    [128];
    logic  [7:0] sum;
    string       name = "eduSOC-MON";
    for (int i = 0; i < 128; i++) begin
      e[i] = (i >= 1 && i <= 6) ? 8'hff : 8'h00;  // the header
    end
    e[8]  = 8'h14;  // "EDU": 5, 4, 21
    e[9]  = 8'h95;
    e[10] = 8'h34;  // product 1234
    e[11] = 8'h12;
    e[18] = 8'h01;  // EDID 1.3
    e[19] = 8'h03;
    // the preferred mode: 1280x720, 74.25 MHz (descriptor 1)
    e[54] = 8'h01;
    e[55] = 8'h1d;
    e[56] = 8'h00;
    e[57] = 8'h72;
    e[58] = 8'h51;
    e[59] = 8'hd0;
    e[60] = 8'h1e;
    e[61] = 8'h20;
    // the name (descriptor 2: 00 00 00 fc 00, then 13 characters)
    e[75] = 8'hfc;
    for (int i = 0; i < 13; i++) begin
      e[77+i] = (i < name.len()) ? name[i] : (i == name.len()) ? 8'h0a : 8'h20;
    end
    sum = 0;
    for (int i = 0; i < 127; i++) begin
      sum += e[i];
    end
    e[127] = -sum;
    for (int i = 0; i < 128; i++) begin
      u_edid.mem[i] = e[i];
    end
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

  // the LEDs, lit = 1: LED0 the answer, LED1 the checksum
  task automatic leds_are(input string test, input bit acked, input bit sum_ok);
    check(led_n[1:0] === ~{sum_ok, acked},
          $sformatf("%s: LED1, LED0 %b, want %b", test, ~led_n[1:0], {sum_ok, acked}));
  endtask

  initial begin : tests
    string ok_line, bad_line, none_line;
    int    at;
    ok_line   = "EDID: maker EDU, name eduSOC-MON, checksum OK\015\n";
    bad_line  = "EDID: maker EDU, name eduSOC-MON, checksum BAD\015\n";
    none_line = "EDID: no ACK at 0x50, no monitor?\015\n";
    load_edid();

    // 1. power-up
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    @(posedge dut.clk);
    monitor = 1'b1;  // the lines are the chip's: the model checks from here
    wait_chars(ok_line.len(), 30_000);
    check(text == ok_line, $sformatf("power-up: the line is\n%s\nwant\n%s", text, ok_line));
    check(u_edid.n_reads == 128, $sformatf("power-up: %0d bytes read, want 128", u_edid.n_reads));
    leds_are("power-up", 1'b1, 1'b1);
    $display("%t power-up: %s", $realtime, text.substr(0, text.len() - 3));

    // 2. a wrong byte: checksum BAD
    u_edid.mem[100] = u_edid.mem[100] ^ 8'h01;
    at = n_chars;
    press_s1();
    wait_chars(at + bad_line.len(), 30_000);
    check(text.substr(at, text.len() - 1) == bad_line, $sformatf(
          "a wrong byte: the line is\n%s\nwant\n%s", text.substr(at, text.len() - 1), bad_line));
    check(u_edid.n_reads == 256, $sformatf("a wrong byte: %0d bytes read, want 256",
                                           u_edid.n_reads));
    leds_are("a wrong byte", 1'b1, 1'b0);
    $display("%t a wrong byte: %s", $realtime, bad_line.substr(0, bad_line.len() - 3));

    // 3. no monitor
    repeat (1000) @(posedge dut.clk);
    monitor = 1'b0;
    at      = n_chars;
    press_s1();
    wait_chars(at + none_line.len(), 30_000);
    check(text.substr(at, text.len() - 1) == none_line, $sformatf(
          "no monitor: the line is\n%s\nwant\n%s", text.substr(at, text.len() - 1), none_line));
    leds_are("no monitor", 1'b0, 1'b0);
    $display("%t no monitor: %s", $realtime, none_line.substr(0, none_line.len() - 3));

    repeat (2000) @(posedge dut.clk);
    check((edid_scl === 1'b1) && (edid_sda === 1'b1), "the bus is not free at the end");
    check(u_edid.bad_timing == 0, $sformatf("I2C at 100 kHz: %0d timing violations%s",
                                            u_edid.bad_timing, (u_edid.bad_timing == 0) ? "" :
                                            {", the first at ", u_edid.first_bad}));
    $display("tb_lab_11: 3 lines printed, %0d EDID bytes read, %0d errors", u_edid.n_reads,
             errors);
    $display("%s: tb_lab_11", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_lab_11

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 11: I2C master
// -----------------------------------------------------------------------------
