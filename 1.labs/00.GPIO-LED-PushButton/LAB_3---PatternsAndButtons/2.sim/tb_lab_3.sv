// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 3 bench: the whole chip, lab_3, from its pins. The bench presses S1
// and S2 the way a finger does: each press and release bounces, short
// random pulses for less than two ticks. It watches the LED pins only.
//
// Its model of the patterns is lists, not shift registers: moving one is
// 1 << i, moving zero its inverse, thermometer and Bang tables. Each time
// the LEDs change, the new value must be:
//   - the next value of the pattern, a step: then the time since the last
//     step must be 64, 32, 16 or 8 ticks, for the speed the bench expects
//     (checked only away from a press, when no button moves the counts)
//   - or the first value of the next pattern: S1 was pressed
// Anything else is an error.
//
// DEBOUNCE=1 (the chip as built): every press counts once. S2 four times
// (one long hold: still one press), each speed's step time checked; S1
// four times, each pattern checked over a full cycle.
// DEBOUNCE=0 (no debouncer: challenge 2): five S1 presses, and the bench
// counts how often the pattern moved. It passes when the bounce shows:
// more moves than presses.
//
// TRACE=1: leds.csv (every LED change) and bounce.csv (the first S1
// press: the pin, the synchronizer, the debouncer, the press pulse), for
// draw-sim.py. WAVES=1: tb_lab_3.fst, for WaveCrux.
//==========================================================================

module tb_lab_3
  import lab_3_pkg::*;
#(
    parameter int TICK_CLKS = 20,    // clocks per tick (the board: 540 000)
    parameter bit DEBOUNCE  = 1'b1,
    parameter int SEED      = 1,     // of the bounces
    parameter bit TRACE     = 1'b1,
    parameter bit WAVES     = 1'b0
);

  localparam realtime CLK_NS = 1000.0 / 108.0;  // the PLL's clock, in ns
  localparam int BOUNCE_NS = int'(1.6 * TICK_CLKS * CLK_NS);  // under 2 ticks

  //--------------------------------------
  // The chip
  //--------------------------------------
  logic       clk_27 = 1'b0;
  logic [1:0] btn = '0;
  logic [5:0] led_n;

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_3 #(
      .TICK_CLKS (TICK_CLKS),
      .DEBOUNCE  (DEBOUNCE)
  ) dut (
      .clk_27 (clk_27),
      .btn    (btn),
      .led_n  (led_n)
  );

  int cyc = 0;  // clocks of the chip's 108 MHz

  always @(posedge dut.clk) begin
    cyc <= cyc + 1;
  end

  //--------------------------------------
  // Checks
  //--------------------------------------
  int errors = 0;

  task automatic check(string what, int got, int want);
    if (got != want) begin
      errors++;
      if (errors <= 20) begin
        $display("ERROR %0t: %s: %0d (0x%0h), want %0d (0x%0h)", $time, what, got, got, want,
                 want);
      end
    end
  endtask

  //--------------------------------------
  // The model: each pattern as a list
  //--------------------------------------
  localparam leds_t THERMO[12] = '{
      6'b000000,
      6'b000001,
      6'b000011,
      6'b000111,
      6'b001111,
      6'b011111,
      6'b111111,
      6'b111110,
      6'b111100,
      6'b111000,
      6'b110000,
      6'b100000
  };
  localparam leds_t BANG[4] = '{6'b001100, 6'b011110, 6'b111111, 6'b000000};

  function automatic string name(int p);
    unique case (p)
      0: return "moving one";
      1: return "moving zero";
      2: return "thermometer";
      default: return "Bang";
    endcase
  endfunction

  function automatic leds_t model(int p, int i);
    unique case (p)
      0: return leds_t'(1 << (i % N_LEDS));
      1: return ~leds_t'(1 << (i % N_LEDS));
      2: return THERMO[i%12];
      default: return BANG[i%4];
    endcase
  endfunction

  function automatic int step_clks(int speed);
    return (64 >> speed) * TICK_CLKS;
  endfunction

  //--------------------------------------
  // The LED watcher
  //--------------------------------------
  bit    started = 1'b0;
  leds_t leds_prev = '0;
  int    exp_pat = 0;  // pattern and position in it
  int    exp_idx = 0;
  int    exp_speed = 0;
  int    last_step = 0;  // cyc of the last LED change
  int    quiet_from = 0;  // step times count from here on
  int    steps = 0;
  int    loads = 0;  // the pattern moved on
  int    timed[4] = '{0, 0, 0, 0};  // step times checked, per speed
  bit    seen[4] = '{1'b0, 1'b0, 1'b0, 1'b0};  // patterns seen
  int    fd_leds = 0;
  bit    reset_seen = 1'b0;  // the registers start at random values: wait for the reset

  always @(posedge dut.clk) begin
    leds_t v;
    v = ~led_n;
    if (dut.srst_n == 1'b0) begin
      reset_seen = 1'b1;
    end
    else if (reset_seen && (v != leds_prev)) begin
      if (!started) begin
        check("the first LEDs: moving one", int'(v), int'(model(0, 0)));
        started   = 1'b1;
        seen[0]    = 1'b1;
        last_step  = cyc;
        quiet_from = cyc + 1;  // the first step comes at no tick boundary
      end
      else if (v == model((exp_pat + 1) % 4, 0)) begin
        loads++;
        exp_pat       = (exp_pat + 1) % 4;
        exp_idx       = 0;
        seen[exp_pat] = 1'b1;
        last_step     = cyc;
      end
      else if (v == model(exp_pat, exp_idx + 1)) begin
        exp_idx++;
        steps++;
        if (last_step >= quiet_from) begin
          check($sformatf("step time at speed %0d, clocks", exp_speed), cyc - last_step,
                step_clks(exp_speed));
          timed[exp_speed]++;
        end
        last_step = cyc;
      end
      else begin
        check($sformatf("LEDs in %s", name(exp_pat)), int'(v), int'(model(exp_pat,
                                                                           exp_idx + 1)));
        last_step = cyc;
      end
      if (fd_leds != 0) begin
        $fwrite(fd_leds, "%0d,%0d,%0d,%06b\n", cyc, exp_pat, exp_idx, v);
      end
      leds_prev = v;
    end
  end

  task automatic wait_steps(int n);
    int target;
    target = steps + n;
    wait (steps >= target);
  endtask

  //--------------------------------------
  // A finger: a press that bounces, a hold, a release that bounces
  //--------------------------------------
  int presses[2] = '{0, 0};
  bit tracing = 1'b0;
  int unsigned rng = 1;  // the bench's own random numbers (xorshift32): every simulator alike

  function automatic int rand_range(int lo, int hi);
    rng = rng ^ (rng << 13);
    rng = rng ^ (rng >> 17);
    rng = rng ^ (rng << 5);
    return lo + int'(rng % unsigned'(hi - lo + 1));
  endfunction

  task automatic bounce(int b, logic level);
    int t;
    int d;
    t = 0;
    while (t < BOUNCE_NS) begin
      btn[b] = ~btn[b];
      d      = rand_range(8, 60);
      #(d * 1ns);
      t += d;
    end
    btn[b] = level;
  endtask

  task automatic press(int b, int hold_ns);
    quiet_from = '1 >> 1;  // no step times while a button moves
    presses[b]++;
    if (b == 1) begin
      exp_speed = (exp_speed + 1) % 4;
    end
    tracing = TRACE && (b == 0) && (presses[0] == 1);
    bounce(b, 1'b1);
    #(hold_ns * 1ns);
    bounce(b, 1'b0);
    #(8 * TICK_CLKS * CLK_NS * 1ns);  // the debouncer lets go, then quiet
    tracing    = 1'b0;
    quiet_from = cyc;
  endtask

  //--------------------------------------
  // bounce.csv: time in ns, signal, value; every change
  //--------------------------------------
  int fd_b = 0;

  task automatic trace(string sig, logic v);
    if (tracing && (fd_b != 0)) begin
      $fwrite(fd_b, "%0.3f,%s,%0d\n", $realtime / 1ns, sig, v);
    end
  endtask

  always @(btn[0]) trace("btn", btn[0]);
  always @(dut.u_s1.btn_sync) trace("btn_sync", dut.u_s1.btn_sync);
  always @(dut.u_s1.btn_clean) trace("btn_clean", dut.u_s1.btn_clean);
  always @(dut.u_s1.press) trace("press", dut.u_s1.press);
  always @(dut.tick) trace("tick", dut.tick);

  //--------------------------------------
  // The test
  //--------------------------------------
  initial begin
    rng = unsigned'(SEED) * 32'd2654435761 + 1;
    if (TRACE) begin
      fd_leds = $fopen("leds.csv", "w");
      $fwrite(fd_leds, "cycle,pattern,step,leds\n");
      fd_b = $fopen("bounce.csv", "w");
      $fwrite(fd_b, "ns,signal,value\n");
    end
    wait (started);
    if (DEBOUNCE) begin
      wait_steps(6);  // moving one, slow
      press(1, 2000);
      wait_steps(6);  // medium
      press(1, 2000);
      wait_steps(6);  // fast
      press(1, 30_000);  // held long: still one press
      wait_steps(8);  // turbo
      press(1, 2000);
      wait_steps(4);  // slow again
      press(0, 2000);
      wait_steps(8);  // moving zero
      press(0, 2000);
      wait_steps(14);  // thermometer: a whole cycle and more
      press(0, 2000);
      wait_steps(6);  // Bang
      press(0, 2000);
      wait_steps(3);  // moving one again
    end
    else begin
      wait_steps(2);
      for (int i = 0; i < 5; i++) begin
        press(0, 2000);
        #(2us);
      end
      wait_steps(2);
    end
    finish();
  end

  task automatic finish();
    if (fd_leds != 0) begin
      $fclose(fd_leds);
    end
    if (fd_b != 0) begin
      $fclose(fd_b);
    end
    $display("DEBOUNCE=%0d: %0d S1 presses, %0d S2 presses; the pattern moved %0d times;",
             DEBOUNCE, presses[0], presses[1], loads);
    $display("  %0d steps; step times checked: slow %0d, medium %0d, fast %0d, turbo %0d", steps,
             timed[0], timed[1], timed[2], timed[3]);
    if (DEBOUNCE) begin
      check("pattern moves, one per S1 press", loads, presses[0]);
      for (int i = 0; i < 4; i++) begin
        check($sformatf("pattern %s seen", name(i)), int'(seen[i]), 1);
        if (timed[i] < 3) begin
          check($sformatf("step times checked at speed %0d (at least 3)", i), timed[i], 3);
        end
      end
    end
    else begin
      $display("  without the debouncer, %0d presses moved the pattern %0d times", presses[0],
               loads);
      if (loads <= presses[0]) begin
        check("the bounce shows: more moves than presses", loads, presses[0] + 1);
      end
    end
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  endtask

  //--------------------------------------
  // Waves, a time limit
  //--------------------------------------
  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_3.fst");
      $dumpvars(0, tb_lab_3);
    end
  end

  initial begin
    #(20ms);
    $display("FAIL: time limit; %0d steps, %0d errors", steps, errors);
    $finish;
  end

endmodule : tb_lab_3

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: GPIO lab 3: LED patterns and buttons
// -----------------------------------------------------------------------------
