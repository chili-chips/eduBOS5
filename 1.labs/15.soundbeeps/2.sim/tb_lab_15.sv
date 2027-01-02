// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 15, bench: the whole chip, lab_15, from its pins, with a model of
// the synthesizer as its scoreboard.
//   - the scoreboard: each note the tune player gives a voice (the play
//     port) goes into a model written from the lab's rules (the phase,
//     the waveforms, ADSR, the level, the pan, the mix, clipping); each
//     sample the synth makes, left and right, must equal the model's within
//     a few a voice: the model takes the true sine and cosine, the chip
//     CORDIC's (AM for the CORDIC sine, the pan for every voice)
//   - the pins: the amplifier model (i2s_rx) must get those samples, in
//     order; i2s_check the I2S rules (lab 14's); i2s_wav writes lab15.wav
//   - the notes: lab15-tune.h, the tune's first line as {Hz, ms}, for
//     wav_notes.py (run-sim.sh) to measure each note's pitch in cents
// The tests: the tune once as it powers up (the table's sine, pluck); then
// S2 (organ) and S1 five times, a waveform each: sine by CORDIC, square,
// saw, triangle, pulse. All along: every sample checked, every
// waveform played, some samples clipped, no click, the LEDs.
//
// NOTES=n: only the tune's first n notes, then the checks of the samples
// and the pins (JanusHDL: the whole script takes it hours). 0: all.
// WAVES=1: tb_lab_15.fst. TRACE=1: notes.csv (each note given: the
// sample, voice, wave, step, length) and samples.csv (every sample), for
// the drawings.
//==========================================================================

module tb_lab_15
  import synth_pkg::*;
  import lab_15_pkg::*;
#(
    parameter int UNIT_SAMPLES = 300,  // samples a unit of the tune (the board: 3929)
    parameter int TICK_CLKS    = 20,   // button samples (the board: 540 000)
    parameter int NOTES        = 0,    // 0: the whole script; n: the first n notes
    parameter bit TRACE        = 1'b0,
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

  lab_15 #(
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
      .FILE ("lab15.wav")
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
      $dumpfile("tb_lab_15.fst");
      $dumpvars(0, tb_lab_15);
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
  // The model: a voice as the lab describes it
  //--------------------------------------
  localparam int EMAX = 2 ** 22 - 1;  // the envelope's full scale
  localparam real PI = 3.14159265358979;
  localparam real RATE = 108.0e6 / (64.0 * real'(BCLK_HALF));

  typedef struct {
    voice_cfg_t c;
    bit [31:0]  phase;
    int         level;
    int         stage;  // 0 idle, 1 attack, 2 decay, 3 sustain, 4 release
    bit         key;
    int         left;
    bit         start;
  } mvoice_t;

  mvoice_t m[VOICES];
  int      n_samples = 0;  // the synth's samples so far
  int      n_clipped = 0;
  int      n_wave[8] = '{default: 0};  // notes played of each waveform
  int      made[$];  // the synth's samples, for the pins: left
  int      made_r[$];  // ... right
  int      fd_notes = 0;
  int      fd_samples = 0;

  function automatic int floor_shift(input longint x, input int n);  // x >>> n
    return int'(x >>> n);
  endfunction

  function automatic int wave_of(input voice_cfg_t c, input bit [31:0] p, output int tol);
    int t;
    tol = 0;
    unique case (c.wave)
      WAVE_SQUARE: return p[31] ? -32767 : 32767;
      WAVE_SAW:    return int'(p[31:16]) - 32768;
      WAVE_TRI: begin
        t = p[31] ? (32767 - int'(p[30:16])) : int'(p[30:16]);
        return 2 * t - 32768;
      end
      WAVE_PULSE:  return (int'(p[31:24]) < int'(c.width)) ? 32767 : -32767;
      WAVE_SINE:
      return int'($rtoi($floor(32767.0 * $sin(2.0 * PI * (real'(p[31:22]) + 0.5) / 1024.0) + 0.5)));
      WAVE_CORDIC: begin
        tol = 3;
        return int'($rtoi($floor(32767.0 * $sin(2.0 * PI * real'(p) / 4294967296.0) + 0.5)));
      end
      default:     return 0;
    endcase
  endfunction

  // one voice, one sample on; its part of the mix
  function automatic int voice_sample(input int i, output int tol);
    int sus, w, vca;
    bit [31:0] p;
    sus = int'(sustain_bits(m[i].c.env.sustain_level));
    if (m[i].start) begin
      m[i].start = 1'b0;
      m[i].stage = 1;
      m[i].key   = 1'b1;
      m[i].left  = int'(m[i].c.env.length);
      m[i].phase = '0;
    end
    else if (m[i].key && (m[i].left == 1)) begin
      m[i].key  = 1'b0;
      m[i].left = 0;
      if (m[i].stage != 0) begin
        m[i].stage = 4;
      end
    end
    else if (m[i].key && (m[i].left != 0)) begin
      m[i].left--;
    end
    unique case (m[i].stage)
      1: begin
        m[i].level += int'(m[i].c.env.attack_step);
        if (m[i].level > EMAX) begin
          m[i].level = EMAX;
          m[i].stage = 2;
        end
      end
      2: begin
        if (m[i].level > sus + int'(m[i].c.env.decay_step)) begin
          m[i].level -= int'(m[i].c.env.decay_step);
        end
        else begin
          m[i].level = sus;
          m[i].stage = 3;
        end
      end
      3: m[i].level = sus;
      4: begin
        if (m[i].level > int'(m[i].c.env.release_step)) begin
          m[i].level -= int'(m[i].c.env.release_step);
        end
        else begin
          m[i].level = 0;
          m[i].stage = 0;
        end
      end
      default: m[i].level = 0;
    endcase
    p = m[i].phase;
    m[i].phase += m[i].c.step;
    w = wave_of(m[i].c, p, tol);
    if (m[i].c.wave == WAVE_CORDIC) begin  // AM in the CORDIC: the envelope's top 15 bits x sin
      vca = int'($rtoi($floor(real'(m[i].level >> 7) * $sin(2.0 * PI * real'(p) / 4294967296.0)
                              + 0.5)));
    end
    else begin
      vca = floor_shift(longint'(w) * longint'(m[i].level >> 6), 16);
    end
    return floor_shift(longint'(vca) * longint'(m[i].c.level), 8);
  endfunction

  // the sustain level on the 22-bit scale: the byte three times over
  function automatic logic [21:0] sustain_bits(input logic [7:0] s);
    return {s, s, s[7:2]};
  endfunction

  // a note given: the model's voice starts with the next sample
  always @(posedge dut.clk) begin : _notes
    if (dut.u_synth.play === 1'b1) begin
      m[dut.u_synth.voice].c     = dut.u_synth.cfg;
      m[dut.u_synth.voice].start = 1'b1;
      n_wave[dut.u_synth.cfg.wave]++;
      if (fd_notes != 0) begin
        $fwrite(fd_notes, "%0d,%0d,%0d,%0d,%0d\n", n_samples, dut.u_synth.voice,
                dut.u_synth.cfg.wave, dut.u_synth.cfg.step, dut.u_synth.cfg.env.length);
      end
    end
  end : _notes

  function automatic int clip(input int x);
    return (x > 32767) ? 32767 : (x < -32767) ? -32767 : x;
  endfunction

  // each sample of the synth against the model's: each voice turned to its
  // pan, left = a cos, right = a sin (CORDIC: within 3 of each)
  always @(posedge dut.clk) begin : _samples
    int sum, sum_r, tol, t, a, want, want_r, got, got_r;
    real th;
    if (dut.u_synth.done === 1'b1) begin
      sum   = 0;
      sum_r = 0;
      tol   = 0;
      for (int i = 0; i < VOICES; i++) begin
        a   = voice_sample(i, t);
        th  = 2.0 * PI * real'(m[i].c.pan) / 1024.0;  // pan x 90 / 256 degrees
        sum   += int'($rtoi($floor(real'(a) * $cos(th) + 0.5)));
        sum_r += int'($rtoi($floor(real'(a) * $sin(th) + 0.5)));
        tol   += t + 3;
      end
      want   = clip(sum);
      want_r = clip(sum_r);
      n_clipped += int'(want != sum);
      got   = int'(dut.u_synth.sample);
      got_r = int'(dut.u_synth.sample_r);
      check((got >= want - tol) && (got <= want + tol),
            $sformatf("sample %0d, left: %0d, want %0d (+-%0d)", n_samples, got, want, tol));
      check((got_r >= want_r - tol) && (got_r <= want_r + tol),
            $sformatf("sample %0d, right: %0d, want %0d (+-%0d)", n_samples, got_r, want_r, tol));
      made.push_back(got);
      made_r.push_back(got_r);
      if (fd_samples != 0) begin
        $fwrite(fd_samples, "%0d,%0d,%0d\n", n_samples, got, got_r);
      end
      n_samples++;
    end
  end : _samples

  //--------------------------------------
  // The tests' tools
  //--------------------------------------
  task automatic wait_made(input int n);
    while (n_samples < n) begin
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

  // the tune's first line for wav_notes.py: {Hz, ms} a step
  task automatic write_tune();
    int fd;
    tune_step_t t;
    real hz;
    fd = $fopen("lab15-tune.h", "w");
    $fwrite(fd, "// the tune's first line, as tb_lab_15 played it: {Hz, ms}\n");
    $fwrite(fd, "static const note_t tune[] = {\n");
    for (int i = 0; i < ((NOTES > 0) ? NOTES : 11); i++) begin
      t  = tune(5'(i));
      hz = 440.0 * $pow(2.0, (real'(12 * (int'(t.pitch.octave) + 1) + int'(t.pitch.semi)) - 69.0) /
                    12.0);
      $fwrite(fd, "    {%0.3f, %0.3f},\n", hz,
              1000.0 * real'(int'(t.after) * UNIT_SAMPLES) / RATE);
    end
    $fwrite(fd, "};\n");
    $fclose(fd);
  endtask

  //--------------------------------------
  // The tests
  //--------------------------------------
  localparam int LOOP = 40 * UNIT_SAMPLES;  // the tune: 40 units

  initial begin : tests
    int units;
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    write_tune();
    if (TRACE) begin
      fd_notes = $fopen("notes.csv", "w");
      $fwrite(fd_notes, "sample,voice,wave,step,length\n");
      fd_samples = $fopen("samples.csv", "w");
      $fwrite(fd_samples, "n,sample,right\n");
    end

    if (NOTES > 0) begin
      // only the first notes: as they power up
      units = 0;
      for (int i = 0; i < NOTES; i++) begin
        units += int'(tune(5'(i)).after);
      end
      wait_made(units * UNIT_SAMPLES);
      check(led_n[3:0] == ~4'b0100, $sformatf("power-up: LEDs %b, want xx0100", ~led_n));
    end
    else begin
      // 1. the tune once, as it powers up: the table's sine, pluck
      wait_made(LOOP);
      check(led_n[3:0] == ~4'b0100, $sformatf("power-up: LEDs %b, want xx0100", ~led_n));

      // 2. the organ, then a waveform after the other
      press(2);
      for (int k = 1; k <= 5; k++) begin
        wait_made(LOOP + k * LOOP / 6);
        press(1);
      end
      wait_made(2 * LOOP + UNIT_SAMPLES);
      check(led_n[3:0] == ~4'b1011, $sformatf("at the end: LEDs %b, want xx1011", ~led_n));
      for (int k = 0; k <= int'(WAVE_CORDIC); k++) begin
        check(n_wave[k] > 0, $sformatf("no note played with waveform %0d", k));
      end
      check(n_clipped > 0, "no sample clipped: the mixer's limit is not tested");
    end

    // the pins: the synth's samples, in order: the amplifier's left, and
    // both words of each frame, from the first (it carries the first sample)
    wait (u_amp.left.size() >= made.size() - 40);
    for (int i = 0; i < u_amp.left.size(); i++) begin
      if (int'(u_amp.left[i]) != made[i]) begin
        check(0, $sformatf("pins, sample %0d: %0d, the synth made %0d", i, u_amp.left[i],
                           made[i]));
        break;
      end
    end
    for (int i = 0; (i < u_chk.frames.size()) && (i < made.size()); i++) begin
      if ((int'($signed(16'(u_chk.frames[i].left))) != made[i]) ||
          (int'($signed(16'(u_chk.frames[i].right))) != made_r[i])) begin
        check(0, $sformatf("frame %0d: left %0d, right %0d; the synth made %0d, %0d", i,
                           $signed(16'(u_chk.frames[i].left)), $signed(16'(u_chk.frames[i].right)),
                           made[i], made_r[i]));
        break;
      end
    end
    check(u_chk.errors == 0, $sformatf("i2s_check: %0d errors", u_chk.errors));
    check(dut.clicked == 1'b0, "the FIFO ran empty: a click");
    check(pa_en == 1'b1, "PA_EN is low");

    if (fd_notes != 0) begin
      $fclose(fd_notes);
      $fclose(fd_samples);
    end
    $display("tb_lab_15: %0d samples checked against the model, %0d clipped; notes of each wave %0d %0d %0d %0d %0d %0d",
             n_samples, n_clipped, n_wave[0], n_wave[1], n_wave[2], n_wave[3], n_wave[4],
             n_wave[5]);
    $display("tb_lab_15: %0d samples at the pins, %0d frames checked, %0d errors",
             u_amp.left.size(), u_chk.n_frames, errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_15", (errors == 0 && n_samples > 0 && u_chk.n_frames > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(5s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_15");
    $finish;
  end

endmodule : tb_lab_15

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 15: soundbeeps
// -----------------------------------------------------------------------------
