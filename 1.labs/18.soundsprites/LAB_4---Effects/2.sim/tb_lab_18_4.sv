// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 4, bench: the chip from its pins, with a short tune unit. S1
// goes through the four effects, S2 adds the chords. The effects' input is
// the voices' sum (lab 18's own bench checks that); the sample at the pins
// must be effects_model's, for the effect chosen. Writes lab18_4.wav.
//==========================================================================

module tb_lab_18_4
  import wavetable_pkg::*;
  import lab_18_pkg::*;
  import effects_pkg::*;
  import lab_18_4_pkg::*;
  import effects_model::*;
#(
    parameter int UNIT_SAMPLES = 800,  // samples a unit of the tune (the board: 3929)
    parameter int TICK_CLKS    = 20,   // button samples (the board: 540 000)
    parameter int NOTES        = 0,    // 0: the whole script; n: the first n notes
    parameter bit WAVES        = 1'b0
);

  //--------------------------------------
  // The chip and the listeners
  //--------------------------------------
  logic        clk_27 = 1'b0;
  logic        btn_s1 = 1'b0;
  logic        btn_s2 = 1'b0;
  logic        i2s_bclk;
  logic        i2s_lrck;
  logic        i2s_din;
  logic        pa_en;
  logic [ 5:0] led_n;
  int          n_wav;

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_18_4 #(
      .UNIT_SAMPLES (UNIT_SAMPLES),
      .TICK_CLKS    (TICK_CLKS)
  ) dut (
      .clk_27        (clk_27),
      .btn_s1        (btn_s1),
      .btn_s2        (btn_s2),
      .i2s_bclk      (i2s_bclk),
      .i2s_lrck      (i2s_lrck),
      .i2s_din       (i2s_din),
      .pa_en         (pa_en),
      .led_n         (led_n)
  );

  i2s_rx u_amp (
      .bclk  (i2s_bclk),
      .lrclk (i2s_lrck),
      .din   (i2s_din),
      .pa_en (pa_en)
  );

  i2s_wav #(
      .FILE ("lab18_4.wav")
  ) u_wav (
      .bclk    (i2s_bclk),
      .lrclk   (i2s_lrck),
      .din     (i2s_din),
      .en      (pa_en),
      .samples (n_wav)
  );

  i2s_check #(
      .BCLK_HALF (BCLK_HALF)
  ) u_chk (
      .clk   (dut.clk),
      .rst_n (dut.srst_n),
      .bclk  (i2s_bclk),
      .lrck  (i2s_lrck),
      .sdata (i2s_din)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_18_4.fst");
      $dumpvars(0, tb_lab_18_4);
    end
  end

  int errors = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      if (errors <= 10) begin
        $display("ERROR %t: %s", $realtime, what);
      end
    end
  endtask

  //--------------------------------------
  // The scoreboard: the voices' samples into the model
  //--------------------------------------
  int n_samples = 0;
  int n_steps = 0;  // the tune's steps begun
  int n_effect[4] = '{default: 0};  // samples heard through each effect
  int made[$];  // the model's samples, for the pins
  int want[4];
  bit running = 1'b0;

  always @(posedge dut.clk) begin : _score
    if (running) begin
      if (int'(dut.u_player.state) == 1) n_steps++;  // P_STEP
      if (dut.done === 1'b1) begin
        want[0] = int'(dut.sample);
        want[1] = m_echo(want[0]);
        want[2] = m_chorus(want[0]);
        want[3] = m_reverb(want[0]);
      end
      if (dut.effect_done === 1'b1) begin
        int f;
        f = int'(dut.effect);
        check(int'(dut.y) == want[f], $sformatf("sample %0d, effect %0d: %0d, the model %0d", n_samples, f, dut.y,
                                                want[f]));
        made.push_back(want[f]);
        n_effect[f]++;
        n_samples++;
      end
    end
  end : _score

  task automatic press(input int b);
    if (b == 1) btn_s1 <= 1'b1;
    else btn_s2 <= 1'b1;
    repeat (8 * TICK_CLKS) @(posedge dut.clk);
    btn_s1 <= 1'b0;
    btn_s2 <= 1'b0;
    repeat (8 * TICK_CLKS) @(posedge dut.clk);
  endtask

  task automatic wait_steps(input int k);
    while (n_steps < k) @(posedge dut.clk);
  endtask

  //--------------------------------------
  // The tests
  //--------------------------------------
  initial begin : tests
    m_effects_reset();
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    running = 1'b1;
    wait_steps(4);
    for (int k = 1; k < 4 && (NOTES == 0 || k <= NOTES); k++) begin
      press(1);
      check(led_n[2:0] == ~3'(k), $sformatf("effect %0d: LEDs %b", k, ~led_n));
      wait_steps(4 * k + 4);
    end
    if (NOTES == 0) begin
      press(2);
      check(led_n[2:0] == ~3'b111, $sformatf("the chords: LEDs %b, want xxx111", ~led_n));
      wait_steps(20);
      for (int k = 0; k < 4; k++) begin
        check(n_effect[k] > 0, $sformatf("no sample through effect %0d", k));
      end
    end

    // the pins: the model's samples, in order, left = right
    wait (u_amp.left.size() >= made.size() - 40);
    for (int i = 0; i < u_amp.left.size(); i++) begin
      if (int'(u_amp.left[i]) != made[i]) begin
        check(0, $sformatf("pins, sample %0d: %0d, the model %0d", i, u_amp.left[i],
                           made[i]));
        break;
      end
    end
    for (int i = 0; i < u_chk.frames.size(); i++) begin
      if (u_chk.frames[i].left != u_chk.frames[i].right) begin
        check(0, $sformatf("frame %0d: left %0d, right %0d", i, u_chk.frames[i].left,
                           u_chk.frames[i].right));
        break;
      end
    end
    check(u_chk.errors == 0, $sformatf("i2s_check: %0d errors", u_chk.errors));
    check(dut.clicked == 1'b0, "the FIFO ran empty: a click");
    check(pa_en == 1'b1, "PA_EN is low");

    $display("tb_lab_18_4: %0d samples as the model's: %0d dry, %0d echo, %0d chorus, %0d reverb; %0d steps of the tune",
             n_samples, n_effect[0], n_effect[1], n_effect[2], n_effect[3], n_steps);
    $display("tb_lab_18_4: %0d samples at the pins, %0d frames checked; %0d errors", u_amp.left.size(), u_chk.n_frames,
             errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_18_4", (errors == 0 && n_samples > 0 && u_chk.n_frames > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(8s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_18_4");
    $finish;
  end

endmodule : tb_lab_18_4

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
