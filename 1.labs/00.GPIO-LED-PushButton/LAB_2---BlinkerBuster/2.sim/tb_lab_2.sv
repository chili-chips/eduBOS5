// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// GPIO lab 2 bench: the chip, lab_2, with a step every 16 clocks
// (CNT_WIDTH = 4), paced either way (CLK_FROM_CNT). It drives the pins
// only and checks:
//   - S1 held: the LEDs are off
//   - S2 let go: all six LEDs toggle at once, a step every 16 clocks
//   - S2 held: the thermometer, each step shifts in the top LED, inverted
//     (12 steps a round: they fill up, then empty), 2 rounds
//   - S2 let go again: toggling again
//   - S1 in the middle: the LEDs go off at once; let go, they start again
//     with all six on
//
// WAVES=1: tb_lab_2.fst, for WaveCrux.
//==========================================================================

module tb_lab_2 #(
    parameter int SEED         = 1,
    parameter bit WAVES        = 1'b0,
    parameter bit CLK_FROM_CNT = 1'b0
);

  localparam int CNT_WIDTH = 4;
  localparam int STEP = 2 ** CNT_WIDTH;  // clocks per step

  logic       clk_27;
  logic       rst_btn;
  logic       mode_btn;
  logic [5:0] led_n;

  lab_2 #(
      .CNT_WIDTH    (CNT_WIDTH),
      .CLK_FROM_CNT (CLK_FROM_CNT)
  ) dut (
      .clk_27   (clk_27),
      .rst_btn  (rst_btn),
      .mode_btn (mode_btn),
      .led_n    (led_n)
  );

  initial begin
    clk_27 = 1'b0;
    forever #18.518ns clk_27 = ~clk_27;
  end

  int errors = 0;
  int clocks = 0;  // clocks since the start

  always @(posedge clk_27) clocks <= clocks + 1;

  task automatic fail(string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %0t: %s", $time, what);
    end
  endtask

  // the next LED change: the LEDs before (was) and after (now), 1 lights,
  // and the clocks it took
  task automatic next_step(output logic [5:0] was, output logic [5:0] now, output int took);
    int start;
    was   = ~led_n;
    start = clocks;
    @(led_n);
    now  = ~led_n;
    took = clocks - start;
  endtask

  // n steps of TOGGLE (thermo = 0) or THERMOMETER (thermo = 1), each STEP
  // clocks after the one before
  task automatic steps(int n, bit thermo, string what);
    logic [5:0] b, a, want;
    int took;
    for (int i = 0; i < n; i++) begin
      next_step(b, a, took);
      want = thermo ? {b[4:0], ~b[5]} : ~b;
      if (a !== want) begin
        fail($sformatf("%s step %0d: LEDs %b -> %b, want %b", what, i, b, a, want));
      end
      if (took != STEP) begin
        fail($sformatf("%s step %0d after %0d clocks, want %0d", what, i, took, STEP));
      end
    end
  endtask

  task automatic clks(int n);
    repeat (n) @(posedge clk_27);
  endtask

  initial begin
    logic [5:0] b, a;
    int took;
    if (WAVES) begin
      $dumpfile("tb_lab_2.fst");
      $dumpvars(0, tb_lab_2);
    end
    process::self().srandom(SEED);

    // power-up: the flops start at random values (Verilator) or X
    // (JanusHDL), S1 let go; then S1 pressed and held. A press, not a held
    // S1 from the start, so the reset's rising edge is there for the flops
    // it resets asynchronously (lab 2, CLK_FROM_CNT = 1)
    rst_btn  = 1'b0;
    mode_btn = 1'b0;
    clks(3);
    #3ns rst_btn = 1'b1;
    clks(5);
    if (led_n !== '1) fail($sformatf("LEDs in reset %b, want all off", ~led_n));

    // S1 let go: the first step lights all six
    #3ns rst_btn = 1'b0;
    @(posedge clk_27);
    next_step(b, a, took);
    if (a !== '1) fail($sformatf("the first step lights %b, want all six", a));
    steps(4, 1'b0, "toggle");
    $display("lab 2: CLK_FROM_CNT %0d: toggle, 5 steps", CLK_FROM_CNT);

    // S2 held: the step under way may still toggle, the next ones are the
    // thermometer
    clks(STEP / 2);
    #3ns mode_btn = 1'b1;
    next_step(b, a, took);
    steps(24, 1'b1, "thermometer");
    $display("lab 2: thermometer, 2 rounds of 12 steps");

    // S2 let go
    clks(STEP / 2);
    #3ns mode_btn = 1'b0;
    next_step(b, a, took);
    steps(4, 1'b0, "toggle again");
    $display("lab 2: toggle again");

    // S1 in the middle of a step
    clks(STEP / 2 + $urandom_range(0, 3));
    #3ns rst_btn = 1'b1;
    clks(1);  // the LED flops take the reset at this edge
    #1ns;
    if (led_n !== '1) fail($sformatf("LEDs with S1 pressed %b, want all off", ~led_n));
    clks(3 * STEP);
    if (led_n !== '1) fail($sformatf("LEDs with S1 held %b, want all off", ~led_n));
    #3ns rst_btn = 1'b0;
    next_step(b, a, took);
    if (a !== '1) fail($sformatf("the first step after S1 lights %b, want all six", a));
    steps(2, 1'b0, "toggle after S1");
    $display("lab 2: S1, then toggle again");

    if (errors == 0) $display("PASS");
    else $display("FAIL: %0d error(s)", errors);
    $finish;
  end

  initial begin
    #1ms;
    $display("FAIL: timeout");
    $finish;
  end

endmodule : tb_lab_2
