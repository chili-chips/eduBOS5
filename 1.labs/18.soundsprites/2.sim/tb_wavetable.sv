// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, bench: the wave table, synth_wavetable, on lab 18's memories
// (wave_mem: block RAM, or the SDRAM through lab 12's controller and the
// SDRAM model). A sample as soon as the last is done: no I2S between.
// Every sample against the scoreboard (wavetable_model). The tests:
//   1. as recorded: the string at step 1.0, its attack, then the loop;
//      for wav_partials.py the loop's harmonics 1 to 8 against the ROM's
//      own; the key up: the release ends on time
//   2. three pitches: an octave up (2.0), a fifth up (1.498), an octave
//      down (0.5): the note where the step puts it
//   3. too high: step 7.0, harmonics past half the rate fold back:
//      aliases; the same at 1.0 has none
//   4. the stairs: step 0.37 with no line between samples, against the
//      line: the error that is not a harmonic, printed
//   5. the drum: once, to its last sample
//   6. the budget: all voices at the highest step, 7.999, a note anew on
//      voice 0 every 40 samples; the clocks a sample, the waits, the
//      memory's busy time and words, the longest answer
//   7. change: a slide, a fade to silence and back, on two voices, one of
//      them a drum: each keeps its place
// Writes wavetable.txt (the samples) and wavetable-partials.txt (the
// checks for 5.sim/0.models/wav_partials.py).
//
// SRC: 0 block RAM, 1 SDRAM. VOICES: 4, 8 or 16. WAVES=1: tb_wavetable.fst.
//==========================================================================

module tb_wavetable
  import wavetable_pkg::*;
  import sounds_pkg::*;
  import wavetable_model::*;
#(
    parameter bit SRC    = 1'b1,
    parameter int VOICES = 8,
    parameter bit WAVES  = 1'b0
);

  localparam int VW = $clog2(VOICES);

  logic                clk = 1'b0;
  logic                srst_n = 1'b0;
  logic                ce = 1'b0;
  logic                play = 1'b0;
  logic                stop = 1'b0;
  logic                change = 1'b0;
  logic       [VW-1:0] voice = '0;
  wt_note_t            note = '0;
  logic                tick = 1'b0;
  logic                idle;
  logic                done;
  logic signed  [15:0] sample;
  logic [VOICES-1:0]   sounding;
  logic                stall;
  logic                mem_vld;
  waddr_t              mem_addr;
  logic                mem_rdy;
  logic         [31:0] mem_rdat;
  logic                loaded;
  logic                use_sdram;

  logic sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_wen_n;
  logic [ 1:0] sdram_ba;
  logic [10:0] sdram_addr;
  logic [ 3:0] sdram_dqm;
  wire  [31:0] sdram_dq;

  initial begin
    forever begin
      #4.63ns clk = ~clk;  // 108 MHz
    end
  end

  always @(posedge clk) begin
    ce <= srst_n & ~ce;
  end

  synth_wavetable #(
      .VOICES  (VOICES),
      .FIFO_AW (4)
  ) dut (
      .clk      (clk),
      .srst_n   (srst_n),
      .play     (play),
      .stop     (stop),
      .change   (change),
      .voice    (voice),
      .note     (note),
      .tick     (tick),
      .idle     (idle),
      .done     (done),
      .sample   (sample),
      .sounding (sounding),
      .stall    (stall),
      .mem_vld  (mem_vld),
      .mem_addr (mem_addr),
      .mem_rdy  (mem_rdy),
      .mem_rdat (mem_rdat)
  );

  wave_mem #(
      .INIT_US (20)
  ) u_mem (
      .clk         (clk),
      .srst_n      (srst_n),
      .ce          (ce),
      .src         (SRC),
      .loaded      (loaded),
      .use_sdram   (use_sdram),
      .vld         (mem_vld),
      .addr        (mem_addr),
      .rdy         (mem_rdy),
      .rdat        (mem_rdat),
      .sdram_clk   (sdram_clk),
      .sdram_cke   (sdram_cke),
      .sdram_cs_n  (sdram_cs_n),
      .sdram_ras_n (sdram_ras_n),
      .sdram_cas_n (sdram_cas_n),
      .sdram_wen_n (sdram_wen_n),
      .sdram_ba    (sdram_ba),
      .sdram_addr  (sdram_addr),
      .sdram_dqm   (sdram_dqm),
      .sdram_dq    (sdram_dq)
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

  initial begin
    if (WAVES) begin
      $dumpfile("tb_wavetable.fst");
      $dumpvars(0, tb_wavetable);
    end
  end

  int errors = 0;
  int n = 0;  // samples so far
  int fd_s = 0;  // wavetable.txt
  int fd_c = 0;  // wavetable-partials.txt

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      if (errors <= 10) begin
        $display("ERROR %t: %s", $realtime, what);
      end
    end
  endtask

  //--------------------------------------
  // The measures: clocks a sample, waits, the memory's time
  //--------------------------------------
  bit     measuring = 1'b0;
  int     m_clks = 0;  // clocks a sample: the longest
  int     m_stall = 0;  // clocks waiting for a FIFO
  int     m_busy = 0;  // clocks with a request out
  int     m_words = 0;  // words answered
  int     m_lat = 0;  // the longest answer, clocks
  int     lat = 0;
  int     clks = 0;

  always @(posedge clk) begin : _measure
    if (mem_vld === 1'b1) begin
      lat++;
    end
    if (tick === 1'b1) begin
      clks = 0;
    end
    else begin
      clks++;
    end
    if (measuring) begin
      if (stall === 1'b1) m_stall++;
      if (mem_vld === 1'b1) m_busy++;
      if (mem_rdy === 1'b1) begin
        m_words++;
        if (lat > m_lat) m_lat = lat;
      end
      if ((done === 1'b1) && (clks > m_clks)) m_clks = clks;
    end
    if (mem_rdy === 1'b1) begin
      lat = 0;
    end
  end : _measure

  //--------------------------------------
  // The orders, to the engine and to the model
  //--------------------------------------
  task automatic play_note(input int v, input wt_note_t nt);
    @(posedge clk);
    play  <= 1'b1;
    voice <= VW'(v);
    note  <= nt;
    @(posedge clk);
    play <= 1'b0;
    m_play(v, nt);
  endtask

  task automatic change_note(input int v, input int step, input int level);
    wt_note_t nt;
    nt       = '0;
    nt.step  = wstep_t'(step);
    nt.level = 8'(level);
    @(posedge clk);
    change <= 1'b1;
    voice  <= VW'(v);
    note   <= nt;
    @(posedge clk);
    change <= 1'b0;
    m_change(v, nt);
  endtask

  task automatic stop_note(input int v);
    @(posedge clk);
    stop  <= 1'b1;
    voice <= VW'(v);
    @(posedge clk);
    stop <= 1'b0;
    m_stop(v);
  endtask

  // one sample, against the model
  task automatic one_sample();
    int want;
    @(posedge clk);
    tick <= 1'b1;
    @(posedge clk);
    tick <= 1'b0;
    @(posedge clk iff done === 1'b1);
    want = m_sample();
    check(int'(sample) == want, $sformatf("sample %0d: %0d, the model %0d", n, sample, want));
    for (int v = 0; v < VOICES; v++) begin
      check(sounding[v] === mon[v], $sformatf("sample %0d: voice %0d sounding %b, the model %b", n,
                                               v, sounding[v], mon[v]));
    end
    $fwrite(fd_s, "%0d\n", sample);
    n++;
  endtask

  task automatic samples(input int k);
    repeat (k) one_sample();
  endtask

  function automatic wt_note_t string_note(input int step, input bit nearest);
    wt_note_t nt;
    nt.sound    = STRING;
    nt.step     = wstep_t'(step);
    nt.level    = 8'd255;
    nt.rel_step = 16'd48;
    nt.nearest  = nearest;
    return nt;
  endfunction

  // the voice is quiet; its release ends a sample after the model's
  task automatic quiet(input int v);
    int k;
    k = 0;
    while (mon[v] && k < 5000) begin
      one_sample();
      k++;
    end
    check(!mon[v] && sounding[v] == 1'b0, $sformatf("voice %0d still sounds", v));
  endtask

  // a steady note: its spectrum's checks
  task automatic steady(input string name, input int step, input bit nearest, input string alias_db);
    int first;
    play_note(0, string_note(step, nearest));
    samples(int'(real'(STRING.loop_end) * 1024.0 / real'(step)) + 200);  // past the attack
    first = n;
    samples(8192);
    $fwrite(fd_c, "peak %s %0d 8192 %0.4f %0.4f\n", name, first, m_hz(wstep_t'(step)),
            m_hz(wstep_t'(step)));
    $fwrite(fd_c, "alias %s %0d 8192 %0.4f %s\n", name, first, m_hz(wstep_t'(step)), alias_db);
    stop_note(0);
    quiet(0);
  endtask

  //--------------------------------------
  // The tests
  //--------------------------------------
  initial begin : tests
    int first, t0;
    real g;
    m_reset();
    fd_s = $fopen("wavetable.txt", "w");
    fd_c = $fopen("wavetable-partials.txt", "w");
    $fwrite(fd_c, "# tb_wavetable's checks for wav_partials.py: kind, name, first sample, samples, ...\n");
    $fwrite(fd_c, "rate %0.6f\n", RATE);
    repeat (5) @(posedge clk);
    srst_n <= 1'b1;
    wait (loaded === 1'b1);
    $display("tb_wavetable: %s, %0d voices; the recordings loaded at %0t", SRC ? "SDRAM" : "block RAM",
             VOICES, $realtime);

    // 1. as recorded: the loop's harmonics, the release
    play_note(0, string_note(1024, 1'b0));
    samples(3072 + 64);
    first = n;
    samples(8192);
    g = 65535.0 / 65536.0;
    for (int h = 1; h <= 8; h++) begin
      $fwrite(fd_c, "level string_h%0d %0d 8192 %0.4f %0.2f 0.1\n", h, first, m_hz(STEP_1) * h,
              loop_amp(h) * g);
    end
    $fwrite(fd_c, "alias string_1.0 %0d 8192 %0.4f -60\n", first, m_hz(STEP_1));
    stop_note(0);
    t0 = n;
    quiet(0);
    check(n - t0 == (65535 + 47) / 48, $sformatf("the release took %0d samples, want %0d", n - t0,
                                                 (65535 + 47) / 48));

    // 2. three pitches
    steady("octave_up", 2048, 1'b0, "-");
    steady("fifth_up", 1534, 1'b0, "-");
    steady("octave_down", 512, 1'b0, "-");

    // 3. too high: aliases. 4. the stairs
    steady("too_high_7.0", 7168, 1'b0, "-");
    steady("line_0.37", 379, 1'b0, "-");
    steady("nearest_0.37", 379, 1'b1, "-");

    // 5. the drum, once
    play_note(1, '{sound: DRUM, step: STEP_1, level: 8'd255, rel_step: 16'd48, nearest: 1'b0});
    t0 = n;
    quiet(1);
    check(n - t0 == int'(DRUM.stop - DRUM.start) - 1, $sformatf("the drum played %0d samples, want %0d",
                                                             n - t0, DRUM.stop - DRUM.start - 1));

    // 6. the budget: every voice at the top step
    for (int v = 0; v < VOICES; v++) begin
      play_note(v, string_note(8191, 1'b0));
    end
    samples(8);
    measuring = 1'b1;
    for (int k = 0; k < 50; k++) begin
      samples(40);
      play_note(0, string_note(8191 - k, 1'b0));  // anew, maybe while its word is on the way
    end
    measuring = 1'b0;
    $display("tb_wavetable: budget, %0d voices at step 7.999, 2000 samples: %0d clocks a sample at most (of 4480)",
             VOICES, m_clks);
    $display("tb_wavetable: memory busy %0d clocks, %0d words (%0.2f a sample), %0.1f clocks a word, the longest answer %0d clocks; %0d clocks waiting",
             m_busy, m_words, real'(m_words) / 2000.0, real'(m_busy) / real'(m_words), m_lat, m_stall);
    $display("tb_wavetable: the memory's share of a sample's 4480 clocks: %0.1f%%",
             100.0 * real'(m_busy) / 2000.0 / 4480.0);
    for (int v = 0; v < VOICES; v++) begin
      stop_note(v);
    end
    for (int v = 0; v < VOICES; v++) begin
      quiet(v);
    end

    // 7. change: the pitch and the loudness move, the place stays
    play_note(0, string_note(600, 1'b0));
    play_note(1, '{sound: DRUM, step: 13'd300, level: 8'd200, rel_step: 16'd48, nearest: 1'b0});
    for (int k = 0; k < 64; k++) begin
      samples(25);
      change_note(0, 600 + 37 * k, (k < 32) ? 248 - 8 * k : 8 * (k - 32));
      change_note(1, 300 + 5 * k, 200 - 3 * k);
      check(sounding[0] === 1'b1, "a voice at level 0 stopped, its key down");
    end
    stop_note(0);
    quiet(0);
    stop_note(1);
    quiet(1);
    check(u_sdram.errors == 0, $sformatf("the SDRAM model: %0d violations", u_sdram.errors));

    $fclose(fd_s);
    $fclose(fd_c);
    $display("tb_wavetable: %0d samples checked against the model; %0d errors", n, errors);
    // a run that checks nothing fails too
    $display("%s: tb_wavetable", (errors == 0 && n > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(2s);
    $display("ERROR: timeout");
    $display("FAIL: tb_wavetable");
    $finish;
  end

endmodule : tb_wavetable

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
