// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 17, bench: the whole chip, lab_17, from its pins, with the
// scoreboard of additive_model.
//   - each partial the player sets and each note it plays go into the
//     model; each sample of the synth must equal the model's, exactly;
//     so must each partial's phase, level and stage
//   - the pins: the amplifier model (i2s_rx) must get those samples, in
//     order; i2s_check the I2S rules (lab 14's); i2s_wav writes lab17.wav
//   - the spectrum: for each steady note, the checks for wav_partials.py
//     (run-sim.sh), in lab17-partials.txt: the level of each drawbar's
//     partial against its setting, the bars pulled in to 0 absent; the
//     additive square and saw against their gains; lab 15's square and
//     saw against the Fourier series, and their aliases
// The tests: power-up (88 8000 000), then S1 after every second note,
// through all nine presets; then S2, the percussion, for two notes. All
// along: every sample checked; no click; the LEDs.
//
// NOTES=n: only the tune's first n notes (JanusHDL: the whole script
// takes it hours). 0: all. WAVES=1: tb_lab_17.fst.
//==========================================================================

module tb_lab_17
  import synth_pkg::*;
  import lab_17_pkg::*;
  import additive_model::*;
#(
    parameter int UNIT_SAMPLES = 600,  // samples a unit of the tune (the board: 3929)
    parameter int TICK_CLKS    = 20,   // button samples (the board: 540 000)
    parameter int NOTES        = 0,    // 0: the whole script; n: the first n notes
    parameter bit WAVES        = 1'b0
);

  //--------------------------------------
  // The chip and the listeners
  //--------------------------------------
  logic       clk_27 = 1'b0;
  logic       btn_s1 = 1'b0;
  logic       btn_s2 = 1'b0;
  logic       i2s_bclk;
  logic       i2s_lrck;
  logic       i2s_din;
  logic       pa_en;
  logic [5:0] led_n;
  int         n_wav;

  initial begin
    forever begin
      #18.519ns clk_27 = ~clk_27;
    end
  end

  lab_17 #(
      .UNIT_SAMPLES (UNIT_SAMPLES),
      .TICK_CLKS    (TICK_CLKS)
  ) dut (
      .clk_27   (clk_27),
      .btn_s1   (btn_s1),
      .btn_s2   (btn_s2),
      .i2s_bclk (i2s_bclk),
      .i2s_lrck (i2s_lrck),
      .i2s_din  (i2s_din),
      .pa_en    (pa_en),
      .led_n    (led_n)
  );

  i2s_rx u_amp (
      .bclk  (i2s_bclk),
      .lrclk (i2s_lrck),
      .din   (i2s_din),
      .pa_en (pa_en)
  );

  i2s_wav #(
      .FILE ("lab17.wav")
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
      $dumpfile("tb_lab_17.fst");
      $dumpvars(0, tb_lab_17);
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
  // The scoreboard: what the player tells the synth, into the model
  //--------------------------------------
  int           n_samples = 0;  // the synth's samples so far
  int           n_notes = 0;
  int           n_clipped = 0;
  int           n_pre[PRESETS] = '{default: 0};  // notes played with each preset
  int           n_perc = 0;  // notes with the percussion
  int           made[$];  // the synth's samples, for the pins
  bit           running = 1'b0;  // the reset has ended: the chip's outputs count
  int           fd_c = 0;  // lab17-partials.txt
  int           fd_n = 0;  // notes.csv
  int           n_checks = 0;  // spectrum checks written

  // the note now, for its spectrum checks once it has ended
  partial_cfg_t note_cfg[PARTIALS];
  bit           note_on = 1'b0;
  int           note_at, note_len;
  bit    [31:0] note_step;
  preset_t      note_pre;
  bit           note_perc;

  always @(posedge dut.clk) begin : _orders
    if (running && (dut.u_synth.set === 1'b1)) begin
      m_set(int'(dut.u_synth.part), dut.u_synth.pcfg);
    end
    if (running && (dut.u_synth.play === 1'b1)) begin
      flush_note();
      m_play(0, dut.u_synth.step, int'(dut.u_synth.length));
      note_on   = 1'b1;
      note_at   = n_samples;
      note_len  = int'(dut.u_synth.length);
      note_step = dut.u_synth.step;
      note_pre  = dut.u_player.have;
      note_perc = dut.u_player.have_perc;
      for (int p = 0; p < PARTIALS; p++) begin
        note_cfg[p] = mc[p];
      end
      n_notes++;
      n_pre[int'(note_pre)]++;
      n_perc += int'(note_perc);
      $fwrite(fd_n, "%0d,%0d,%0d,%0d,%0d\n", note_at, note_step, note_len, note_pre, note_perc);
    end
  end : _orders

  // each sample of the synth against the model's; each partial's state
  always @(posedge dut.clk) begin : _samples
    int             want, got;
    partial_state_t s;
    if (running && (dut.u_synth.done === 1'b1)) begin
      want = m_sample();
      got  = int'(dut.u_synth.sample);
      check(got == want, $sformatf("sample %0d: %0d, want %0d", n_samples, got, want));
      for (int p = 0; p < PARTIALS; p++) begin
        s = partial_state_t'(dut.u_synth.state_ram[p]);
        check(s.phase == mphase[p] && int'(s.level) == mlevel[p] && int'(s.stage) == mstage[p],
              $sformatf("sample %0d, partial %0d: phase %h level %0d stage %0d, want %h %0d %0d",
                        n_samples, p, s.phase, s.level, s.stage, mphase[p], mlevel[p],
                        mstage[p]));
      end
      n_clipped += int'(want == 32767 || want == -32767);
      made.push_back(got);
      n_samples++;
    end
  end : _samples

  //--------------------------------------
  // The spectrum checks of a note, from its steady part: after its
  // attack, before its key goes up
  //--------------------------------------
  function automatic void flush_note();
    int  first, n, k;
    real hz, a, b, f;
    bit  used;
    if (!note_on) begin
      return;
    end
    note_on = 1'b0;
    first   = note_at + 150;
    n       = note_len - 180;
    if (note_perc || n < 800 || first + n > n_samples) begin
      return;
    end
    f = real'(note_step) * RATE / 4294967296.0;
    unique case (note_pre)
      PRE_JAZZ, PRE_FULL, PRE_HOLLOW, PRE_SQUARE, PRE_SAW: begin
        for (int p = 0; p < PARTIALS; p++) begin
          hz = m_hz(note_step, note_cfg[p]);
          if (note_cfg[p].gain != '0 && hz < RATE / 2.0) begin
            $fwrite(fd_c, "level n%0d_%s_p%0d %0d %0d %0.4f %0.2f 0.5\n", n_notes, note_pre.name(),
                    p, first, n, hz, AMP1 * real'(note_cfg[p].gain));
            n_checks++;
          end
        end
        // the drawbars pulled in to 0: absent (40 dB below a bar at 8)
        if (note_pre <= PRE_HOLLOW) begin
          for (int bar = 0; bar < BARS; bar++) begin
            used = 1'b0;
            for (int p = 0; p < BARS; p++) begin
              used |= (note_cfg[p].ratio == bar_ratio(4'(bar))) && (note_cfg[p].gain != '0);
            end
            if (!used) begin
              $fwrite(fd_c, "absent n%0d_%s_bar%0d %0d %0d %0.4f %0.2f\n", n_notes,
                      note_pre.name(), bar, first, n, f * real'(bar_ratio(4'(bar))) / 1024.0,
                      AMP1 * 24.0 / 100.0);
              n_checks++;
            end
          end
        end
        if (note_pre == PRE_SQUARE || note_pre == PRE_SAW) begin
          $fwrite(fd_c, "alias n%0d_%s %0d %0d %0.4f -60\n", n_notes, note_pre.name(), first, n, f);
          n_checks++;
        end
      end
      PRE_SQUARE15, PRE_SAW15: begin
        // the Fourier series: a square 4 / (pi k), odd k; a saw 2 / (pi k)
        a = AMP1 * real'(note_cfg[0].gain);
        for (k = 1; k <= 7; k++) begin
          if (note_pre == PRE_SQUARE15 && k % 2 == 0) begin
            continue;
          end
          b = a * ((note_pre == PRE_SQUARE15) ? 4.0 : 2.0) / (PI * real'(k));
          $fwrite(fd_c, "level n%0d_%s_h%0d %0d %0d %0.4f %0.2f 1.0\n", n_notes, note_pre.name(), k,
                  first, n, f * real'(k), b);
          n_checks++;
        end
        $fwrite(fd_c, "alias n%0d_%s %0d %0d %0.4f -\n", n_notes, note_pre.name(), first, n, f);
        n_checks++;
      end
      default: begin  // pluck and bell die as they sound: tb_additive times them
      end
    endcase
  endfunction

  //--------------------------------------
  // The tests' tools
  //--------------------------------------
  task automatic wait_notes(input int k);
    while (n_notes < k) begin
      @(posedge dut.clk);
    end
  endtask

  task automatic wait_made(input int k);
    while (n_samples < k) begin
      @(posedge dut.clk);
    end
  endtask

  // a button held long enough for the debouncer (3 ticks in a row)
  task automatic press(input int s);
    if (s == 1) begin
      btn_s1 <= 1'b1;
    end
    else begin
      btn_s2 <= 1'b1;
    end
    repeat (10 * TICK_CLKS) @(posedge dut.clk);
    btn_s1 <= 1'b0;
    btn_s2 <= 1'b0;
    repeat (10 * TICK_CLKS) @(posedge dut.clk);
  endtask

  // the samples a note of the tune lasts, to its next step
  function automatic int units_of(input int notes);
    int u;
    u = 0;
    for (int i = 0; i < notes; i++) begin
      u += int'(tune(TUNE_W'(i % TUNE_LEN)).after);
    end
    return u * UNIT_SAMPLES;
  endfunction

  //--------------------------------------
  // The tests
  //--------------------------------------
  initial begin : tests
    int first;
    m_reset();
    fd_c = $fopen("lab17-partials.txt", "w");
    $fwrite(fd_c, "# tb_lab_17's checks for wav_partials.py: kind, name, first sample, samples, ...\n");
    $fwrite(fd_c, "rate %0.6f\n", RATE);
    fd_n = $fopen("notes.csv", "w");
    $fwrite(fd_n, "sample,step,length,preset,perc\n");
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    running = 1'b1;

    if (NOTES > 0) begin
      // only the first notes, as they power up
      wait_made(units_of(NOTES));
      check(led_n[4:0] == '1, $sformatf("power-up: LEDs %b, want x00000", ~led_n));
    end
    else begin
      // S1 after each second note: the next preset from the next note on
      for (int k = 1; k < PRESETS; k++) begin
        wait_notes(2 * k);
        press(1);
      end
      // then the percussion, for two notes
      wait_notes(2 * PRESETS);
      press(2);
      wait_notes(2 * PRESETS + 2);
      wait_made(n_samples + 2 * UNIT_SAMPLES);
      check(led_n[4:0] == ~5'b11000, $sformatf("at the end: LEDs %b, want x11000", ~led_n));
      for (int k = 0; k < PRESETS; k++) begin
        check(n_pre[k] > 0, $sformatf("no note played with preset %0d", k));
      end
      check(n_perc > 0, "no note with the percussion");
    end
    flush_note();

    // the pins: the synth's samples, in order, left = right
    wait (u_amp.left.size() >= made.size() - 40);
    for (int i = 0; i < u_amp.left.size(); i++) begin
      if (int'(u_amp.left[i]) != made[i]) begin
        check(0, $sformatf("pins, sample %0d: %0d, the synth made %0d", i, u_amp.left[i],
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

    // where the synth's samples are in lab17.wav: 16 of them, a note in
    first = units_of(1) / 2;
    $fwrite(fd_c, "align %0d", first);
    for (int i = first; i < first + 16; i++) begin
      $fwrite(fd_c, " %0d", made[i]);
    end
    $fwrite(fd_c, "\n");
    $fclose(fd_c);
    $fclose(fd_n);
    $display("tb_lab_17: %0d samples checked against the model, %0d clipped; %0d notes, %0d with the percussion",
             n_samples, n_clipped, n_notes, n_perc);
    $display("tb_lab_17: %0d samples at the pins, %0d frames checked; %0d spectrum checks written; %0d errors",
             u_amp.left.size(), u_chk.n_frames, n_checks, errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_17", (errors == 0 && n_samples > 0 && u_chk.n_frames > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(8s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_17");
    $finish;
  end

endmodule : tb_lab_17

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 17: soundmath-plus
// -----------------------------------------------------------------------------
