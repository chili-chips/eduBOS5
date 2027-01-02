// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, bench: the whole chip, lab_18, from its pins, with the SDRAM
// model and the scoreboard of wavetable_model.
//   - each note the player plays and stops goes into the model; each
//     sample of the wave table must equal the model's, exactly, from
//     block RAM and from the SDRAM alike
//   - the pins: the amplifier model (i2s_rx) must get those samples, in
//     order; i2s_check the I2S rules (lab 14's); i2s_wav writes lab18.wav
//   - the spectrum: the tune's first note, for wav_partials.py
//     (run-sim.sh), in lab18-partials.txt: its pitch
// The tests: power-up (the tune, block RAM); S2 after two notes (the
// SDRAM); S1 after every third note, through the four scenes. All along:
// every sample checked; no click; the LEDs.
//
// NOTES=n: only the first n notes, S2 after the second (JanusHDL: the
// whole script takes it hours). 0: all. WAVES=1: tb_lab_18.fst.
//==========================================================================

module tb_lab_18
  import wavetable_pkg::*;
  import lab_18_pkg::*;
  import wavetable_model::*;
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

  logic sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_wen_n;
  logic [ 1:0] sdram_ba;
  logic [10:0] sdram_addr;
  logic [ 3:0] sdram_dqm;
  wire  [31:0] sdram_dq;

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_18 #(
      .UNIT_SAMPLES (UNIT_SAMPLES),
      .TICK_CLKS    (TICK_CLKS),
      .INIT_US      (20)
  ) dut (
      .clk_27        (clk_27),
      .btn_s1        (btn_s1),
      .btn_s2        (btn_s2),
      .i2s_bclk      (i2s_bclk),
      .i2s_lrck      (i2s_lrck),
      .i2s_din       (i2s_din),
      .pa_en         (pa_en),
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

  sdram_model #(
      .T_INIT_US (20)
  ) u_sdram (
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

  i2s_rx u_amp (
      .bclk  (i2s_bclk),
      .lrclk (i2s_lrck),
      .din   (i2s_din),
      .pa_en (pa_en)
  );

  i2s_wav #(
      .FILE ("lab18.wav")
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
      $dumpfile("tb_lab_18.fst");
      $dumpvars(0, tb_lab_18);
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
  // The scoreboard: what the player tells the wave table, into the model
  //--------------------------------------
  int     n_samples = 0;  // the wave table's samples so far
  int     n_steps = 0;  // the tune's steps begun
  int     n_sdram = 0;  // samples made from the SDRAM
  int     n_scene[4] = '{default: 0};  // notes played in each scene
  int     made[$];  // the wave table's samples, for the pins
  bit     running = 1'b0;
  int     fd_c = 0;  // lab18-partials.txt
  int     n_checks = 0;

  always @(posedge dut.clk) begin : _orders
    if (running) begin
      if (dut.u_synth.play === 1'b1) begin
        m_play(int'(dut.u_synth.voice), dut.u_synth.note);
      end
      if (dut.u_synth.stop === 1'b1) begin
        m_stop(int'(dut.u_synth.voice));
      end
      if (int'(dut.u_player.state) == 1) begin  // P_STEP
        n_steps++;
      end
      if (dut.u_synth.done === 1'b1) begin
        int want;
        want = m_sample();
        check(int'(dut.u_synth.sample) == want, $sformatf("sample %0d: %0d, the model %0d", n_samples,
                                                           dut.u_synth.sample, want));
        for (int v = 0; v < WT_VOICES; v++) begin
          check(dut.u_synth.sounding[v] === mon[v], $sformatf(
                "sample %0d: voice %0d sounding %b, the model %b", n_samples, v,
                dut.u_synth.sounding[v], mon[v]));
        end
        made.push_back(int'(dut.u_synth.sample));
        n_samples++;
        if (dut.use_sdram === 1'b1) n_sdram++;
      end
    end
  end : _orders

  // a note's spectrum: the tune's first note, after the drum. The other
  // scenes' notes are short; tb_wavetable measures their lessons
  always @(posedge dut.clk) begin : _spectrum
    if (running && (dut.u_synth.play === 1'b1) && (dut.u_synth.voice != 3'(DRUM_V))) begin
      n_scene[dut.u_player.sc]++;
      if (n_steps == 1) begin
        $fwrite(fd_c, "peak first_note %0d 2048 %0.4f %0.4f\n", n_samples + 1100,
                m_hz(dut.u_synth.note.step), m_hz(dut.u_synth.note.step));
        n_checks++;
      end
    end
  end : _spectrum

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
    int first;
    m_reset();
    fd_c = $fopen("lab18-partials.txt", "w");
    $fwrite(fd_c, "# tb_lab_18's checks for wav_partials.py: kind, name, first sample, samples, ...\n");
    $fwrite(fd_c, "rate %0.6f\n", RATE);
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    running = 1'b1;
    @(posedge dut.loaded);
    repeat (4) @(posedge dut.clk);  // the LEDs follow a clock later
    $display("tb_lab_18: the recordings in the SDRAM at %0t", $realtime);
    check(led_n[3:0] == ~4'b1000, $sformatf("loaded: LEDs %b, want xx1000", ~led_n));

    if (NOTES > 0) begin
      wait_steps(3);
      press(2);  // the SDRAM from now
      wait_steps(NOTES + 1);
      check(led_n[3:0] == ~4'b1100, $sformatf("the SDRAM: LEDs %b, want xx1100", ~led_n));
    end
    else begin
      wait_steps(3);
      press(2);
      for (int k = 1; k < 4; k++) begin
        wait_steps(3 * k + 2);
        press(1);
      end
      wait_steps(3 * 4 + 3);
      check(led_n[3:0] == ~4'b1111, $sformatf("at the end: LEDs %b, want xx1111", ~led_n));
      for (int k = 0; k < 4; k++) begin
        check(n_scene[k] > 0, $sformatf("no note played in scene %0d", k));
      end
    end
    check(n_sdram > 0, "no sample from the SDRAM");
    check(n_sdram < n_samples, "no sample from block RAM");

    // the pins: the wave table's samples, in order, left = right
    wait (u_amp.left.size() >= made.size() - 40);
    for (int i = 0; i < u_amp.left.size(); i++) begin
      if (int'(u_amp.left[i]) != made[i]) begin
        check(0, $sformatf("pins, sample %0d: %0d, the wave table made %0d", i, u_amp.left[i],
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
    check(u_sdram.errors == 0, $sformatf("the SDRAM model: %0d violations", u_sdram.errors));

    // where the wave table's samples are in lab18.wav: 16 of them, a note in
    first = UNIT_SAMPLES * 2;
    $fwrite(fd_c, "align %0d", first);
    for (int i = first; i < first + 16; i++) begin
      $fwrite(fd_c, " %0d", made[i]);
    end
    $fwrite(fd_c, "\n");
    $fclose(fd_c);
    $display("tb_lab_18: %0d samples checked against the model, %0d of them from the SDRAM; %0d steps of the tune",
             n_samples, n_sdram, n_steps);
    $display("tb_lab_18: %0d samples at the pins, %0d frames checked; %0d spectrum checks written; %0d errors",
             u_amp.left.size(), u_chk.n_frames, n_checks, errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_18", (errors == 0 && n_samples > 0 && u_chk.n_frames > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(8s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_18");
    $finish;
  end

endmodule : tb_lab_18

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
