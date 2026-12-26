// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 1 bench: the chip, cpu123_lab1, with a pattern every 2
// clocks (PATTERN_BITS = 1), and the models of its two Gowin IP blocks
// (bfm/). It checks:
//   - the clocks: clk_pll at 35.156 kHz (27 MHz / 6 / 128), clk at a
//     quarter of it, 8.789 kHz
//   - the LEDs: off in reset (S1 held); then the 32 patterns in order,
//     each for 2 clocks, N_ROUNDS times round
//   - S1: pressed, the LEDs go off; let go, the patterns start again at 0
//
// TRACE=1: wave.csv (every clock of the first patterns), for draw-wave.py.
// WAVES=1: tb_cpu123_lab1.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab1 #(
    parameter int SEED     = 1,
    parameter bit TRACE    = 1'b0,
    parameter bit WAVES    = 1'b0,
    parameter int N_ROUNDS = 2
);

  localparam int PATTERN_BITS = 1;

  logic       clk_27;
  logic       rst_btn;
  logic [5:0] led_n;

  cpu123_lab1 #(
      .PATTERN_BITS (PATTERN_BITS)
  ) dut (
      .clk_27  (clk_27),
      .rst_btn (rst_btn),
      .led_n   (led_n)
  );

  initial begin
    clk_27 = 1'b0;
    forever #18.518ns clk_27 = ~clk_27;
  end

  // the ROM, as the lab's notes list it
  localparam int PATTERNS[32] = '{
      27, 4, 25, 28, 1, 59, 2, 59, 18, 58, 40, 24, 9, 38, 51, 13,
      44, 57, 2, 11, 53, 26, 47, 19, 48, 49, 20, 40, 36, 57, 14, 4
  };

  int errors = 0;
  int fw;

  task automatic fail(string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %0t: %s", $time, what);
    end
  endtask

  // the period of a clock, from two rising edges
  task automatic period(ref logic c, input string name, input realtime want);
    realtime t0, t1;
    @(posedge c);
    t0 = $realtime;
    @(posedge c);
    t1 = $realtime;
    if ((t1 - t0 < want * 0.999) || (t1 - t0 > want * 1.001)) begin
      fail($sformatf("%s period %0.3f us, want %0.3f us", name, (t1 - t0) / 1us, want / 1us));
    end
    else begin
      $display("lab 1: %s %0.3f kHz", name, 1ms / (t1 - t0));
    end
  endtask

  // the LEDs must show `rounds` rounds of the 32 patterns from pattern 0,
  // each for 2**PATTERN_BITS clocks. The first shows a clock longer: the
  // ROM reads address 0 in reset too, so its pattern is there at once
  task automatic patterns(int rounds);
    wait (led_n !== '1);
    #1ns;
    for (int i = 0; i < 32 * rounds; i++) begin
      for (int k = 0; k < 2 ** PATTERN_BITS + int'(i == 0); k++) begin
        if (led_n !== ~6'(PATTERNS[i%32])) begin
          fail($sformatf("pattern %0d: LEDs %06b, want %06b", i % 32, ~led_n, 6'(PATTERNS[i%32])));
        end
        @(posedge dut.clk);
        #1ns;
      end
    end
  endtask

  initial begin
    int dummy;
    dummy = $urandom(SEED);
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab1.fst");
      $dumpvars(0, tb_cpu123_lab1);
    end
    if (TRACE) begin
      fw = $fopen("wave.csv", "w");
      $fwrite(fw, "clock,srst_n,cnt,rom_addr,pattern,leds\n");
    end
    rst_btn <= 1'b1;  // S1 pressed while the clocks are measured

    period(dut.clk_pll, "clk_pll", 1000.0ns * 6 * 128 / 27.0);
    period(dut.clk, "clk", 1000.0ns * 6 * 128 * 4 / 27.0);

    @(posedge dut.clk);
    #1ns;
    if (led_n !== '1) begin
      fail($sformatf("LEDs %06b in reset, want all off", ~led_n));
    end
    rst_btn <= 1'b0;
    patterns(N_ROUNDS);

    // S1: the LEDs go off, then the patterns start again at 0
    @(posedge dut.clk);
    rst_btn <= 1'b1;
    repeat (4) @(posedge dut.clk);
    #1ns;
    if (led_n !== '1) begin
      fail($sformatf("LEDs %06b with S1 pressed, want all off", ~led_n));
    end
    rst_btn <= 1'b0;
    patterns(1);

    $display("lab 1: %0d rounds of the 32 patterns, then S1 and one more", N_ROUNDS);
    if (TRACE) begin
      $fclose(fw);
    end
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  end

  int clock = 0;

  always @(posedge dut.clk) begin
    clock++;
    if (TRACE && clock <= 24) begin
      $fwrite(fw, "%0d,%0d,%0h,%0d,%0d,%06b\n", clock, dut.srst_n, dut.cnt, dut.rom_addr, dut.pattern,
              ~led_n);
    end
  end

  initial begin
    #100ms;
    $display("FAIL: time out");
    $finish;
  end

endmodule : tb_cpu123_lab1

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 1: memory with preloaded patterns
// -----------------------------------------------------------------------------
