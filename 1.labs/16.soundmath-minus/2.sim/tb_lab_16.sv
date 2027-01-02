// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 16, bench: the whole chip, lab_16, from its pins, with a model of
// the synthesizer and its filter as the scoreboard.
//   - the scoreboard: each note the player gives a voice (the play port)
//     goes into a model written from the lab's rules: lab 15's voice
//     (phase, waveform, ADSR, level), plus noise (its own LFSR, stepped
//     each 16th of a turn), hard sync and ring modulation (the voice
//     before, as the sample began), the filter (the one-pole and the
//     state-variable filter in integers, the limits, saturation, the
//     modes added) on the voices routed to it, and the mix, clipped. The
//     filter's settings are the ones the chip gives it, sample by sample
//     (the sweep). Each sample of the synth must equal the model's,
//     exactly; so must each voice's phase and LFSR
//   - hard sync, measured on the chip: the synced voice's phase starts
//     again (holds its step) each sample after its master wrapped
//   - the pins: the amplifier model (i2s_rx) must get those samples, in
//     order; i2s_check the I2S rules (lab 14's); i2s_wav writes lab16.wav
//   - the notes: lab16-tune.h, the tune's first line as {Hz, ms}, for
//     wav_notes.py (run-sim.sh) to measure each note's pitch in cents
// The tests: the script once as it powers up (low-pass, soft); then S2
// (the peak) and S1 four times, a mode each: band-pass, high-pass, notch,
// one-pole. All along: every sample checked; every sound played; noise,
// ring and sync heard; no click; the LEDs.
//
// NOTES=n: only the tune's first n notes, then the checks of the samples
// and the pins (JanusHDL: the whole script takes it hours). 0: all.
// WAVES=1: tb_lab_16.fst. TRACE=1: voices.csv (each voice's part of each
// sample, and the filter's in and out, from the chip) and notes.csv (each
// note given: the sample, voice, wave, step, length), for the drawings.
//==========================================================================

module tb_lab_16
  import synth_pkg::*;
  import lab_16_pkg::*;
#(
    parameter int UNIT_SAMPLES = 300,  // samples a unit of the tune (the board: 3929)
    parameter int TICK_CLKS    = 20,   // button samples (the board: 540 000)
    parameter int NOTES        = 0,    // 0: the whole script; n: the first n notes
    parameter bit TRACE        = 1'b0,
    parameter bit WAVES        = 1'b0,
    parameter bit ENV_PIPE     = 1'b0   // 1: the bonus, the envelope pipelined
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

  lab_16 #(
      .UNIT_SAMPLES (UNIT_SAMPLES),
      .TICK_CLKS    (TICK_CLKS),
      .ENV_PIPE     (ENV_PIPE)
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
      .FILE ("lab16.wav")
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
      $dumpfile("tb_lab_16.fst");
      $dumpvars(0, tb_lab_16);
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
  // The model: a voice as the labs describe it
  //--------------------------------------
  localparam int EMAX = 2 ** 22 - 1;  // the envelope's full scale
  localparam real PI = 3.14159265358979;
  localparam real RATE = 108.0e6 / (64.0 * real'(BCLK_HALF));
  localparam longint SMAX = 2 ** 23 - 1;  // a filter state's limit

  typedef struct {
    voice_cfg_t  c;
    bit [31:0]   phase;
    bit          wrap;  // the phase wrapped at its last step
    bit [22:0]   lfsr;
    int          level;
    int          stage;  // 0 idle, 1 attack, 2 decay, 3 sustain, 4 release
    bit          key;
    int          left;
    bit          start;
  } mvoice_t;

  mvoice_t     m[VOICES];
  filter_cfg_t m_fcfg;  // the filter's settings this sample, as the chip gave them
  longint      m_lp1, m_low, m_band, m_high;
  int          n_samples = 0;  // the synth's samples so far
  int          n_clipped = 0;
  int          n_sound[5] = '{default: 0};  // notes played of each sound
  int          n_ring = 0;  // samples a ring voice's sign was flipped
  int          n_sync = 0;  // the synced voice started again (on the chip)
  int          n_noise = 0;  // noise steps
  int          made[$];  // the synth's samples, for the pins
  int          fd_notes = 0;
  int          fd_voices = 0;
  int          part[VOICES];  // the chip's voices, each its part of the sample (TRACE)
  bit          running = 1'b0;  // the reset has ended: the chip's outputs count

  function automatic int floor_shift(input longint x, input int n);  // x >>> n
    return int'(x >>> n);
  endfunction

  function automatic int wave_of(input voice_cfg_t c, input bit [31:0] p, input bit [22:0] r);
    int t;
    unique case (c.wave)
      WAVE_SQUARE: return p[31] ? -32767 : 32767;
      WAVE_SAW:    return int'(p[31:16]) - 32768;
      WAVE_TRI: begin
        t = p[31] ? (32767 - int'(p[30:16])) : int'(p[30:16]);
        return 2 * t - 32768;
      end
      WAVE_PULSE:  return (int'(p[31:24]) < int'(c.width)) ? 32767 : -32767;
      WAVE_SINE, WAVE_CORDIC:  // lab 16 has no CORDIC: both the table's
      return int'($rtoi($floor(32767.0 * $sin(2.0 * PI * (real'(p[31:22]) + 0.5) / 1024.0) + 0.5)));
      WAVE_NOISE:  // bits 20, 18, 14, 11, 9, 5, 2, 0: the top byte
      return 256 * int'($signed({r[20], r[18], r[14], r[11], r[9], r[5], r[2], r[0]}));
      default:     return 0;
    endcase
  endfunction

  // the sustain level on the 22-bit scale: the byte three times over
  function automatic int sustain_of(input logic [7:0] s);
    return int'({s, s, s[7:2]});
  endfunction

  // one voice, one sample on; its part of the mix. top, wrapped: the
  // voices' phases as the sample began
  function automatic int voice_sample(input int i, input bit top[VOICES], input bit wrapped[VOICES]);
    int        sus, w, vca, src;
    bit [31:0] p;
    bit [32:0] nxt;
    src = (i + VOICES - 1) % VOICES;
    sus = sustain_of(m[i].c.env.sustain_level);
    if (m[i].start) begin
      m[i].key   = 1'b1;
      m[i].stage = 1;
      m[i].left  = int'(m[i].c.env.length);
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
    // the phase: 0 for a new note, and for hard sync
    p = (m[i].start || (m[i].c.sync && wrapped[src])) ? '0 : m[i].phase;
    m[i].start = 1'b0;
    w = wave_of(m[i].c, p, m[i].lfsr);
    if (m[i].c.ring && top[src]) begin
      w = -w - 1;
      n_ring++;
    end
    nxt = {1'b0, p} + {1'b0, m[i].c.step};
    m[i].phase = nxt[31:0];
    m[i].wrap  = nxt[32];
    if (nxt[31:28] != p[31:28]) begin  // a 16th of a turn passed: the noise steps
      m[i].lfsr = {m[i].lfsr[21:0], m[i].lfsr[22] ^ m[i].lfsr[17]};
      n_noise += int'(m[i].c.wave == WAVE_NOISE);
    end
    vca = floor_shift(longint'(w) * longint'(m[i].level >> 6), 16);
    return floor_shift(longint'(vca) * longint'(m[i].c.level), 8);
  endfunction

  function automatic longint msat(input longint v);
    return (v > SMAX) ? SMAX : (v < -SMAX - 1) ? -SMAX - 1 : v;
  endfunction

  function automatic int clip(input longint v);
    return int'((v > 32767) ? 32767 : (v < -32767) ? -32767 : v);
  endfunction

  // the filter, a sample: the lab's equations in integers, the limits first
  function automatic int filter_sample(input int xin, input filter_cfg_t c);
    longint f, d, xs, s;
    f      = (c.cutoff > 16'd57344) ? 57344 : longint'(c.cutoff);
    d      = (c.damping < 8'd8) ? 8 : (c.damping > 8'd192) ? 192 : longint'(c.damping);
    xs     = longint'(xin) * 16;
    m_lp1  = msat(m_lp1 + (((xs - m_lp1) * f + 32768) >>> 16));  // round half up
    m_low  = msat(m_low + ((m_band * f) >>> 16));
    m_high = msat(xs - m_low - ((m_band * d * 512) >>> 16));
    m_band = msat(m_band + ((m_high * f) >>> 16));
    s      = (c.mode.lp1 ? m_lp1 : 0) + (c.mode.low ? m_low : 0) + (c.mode.band ? m_band : 0) +
        (c.mode.high ? m_high : 0);
    return clip(s >>> 4);
  endfunction

  // a note given: the model's voice starts with the next sample
  always @(posedge dut.clk) begin : _notes
    if (running && (dut.u_synth.play === 1'b1)) begin
      m[dut.u_synth.voice].c     = dut.u_synth.cfg;
      m[dut.u_synth.voice].start = 1'b1;
      for (int k = 0; k < 5; k++) begin
        if (dut.u_player.t.sound == sound_t'(k)) begin
          n_sound[k]++;
        end
      end
      if (fd_notes != 0) begin
        $fwrite(fd_notes, "%0d,%0d,%0d,%0d,%0d\n", n_samples, dut.u_synth.voice,
                dut.u_synth.cfg.wave, dut.u_synth.cfg.step, dut.u_synth.cfg.env.length);
      end
    end
  end : _notes

  // the filter's settings, as the chip starts it
  always @(posedge dut.clk) begin : _fcfg
    if (running && (dut.u_synth.f_start === 1'b1)) begin
      m_fcfg = dut.u_filter.cfg;
    end
  end : _fcfg

  // each voice's part, as the chip adds it (TRACE)
  always @(posedge dut.clk) begin : _parts
    if (dut.u_synth.step == 4'd7) begin  // S_MIX
      part[dut.u_synth.v] = int'(dut.u_synth.amp >>> 8);
    end
  end : _parts

  // each sample of the synth against the model's
  always @(posedge dut.clk) begin : _samples
    int  dry, wet, fy, want, got, t;
    bit  top[VOICES], wrapped[VOICES], synced;
    if (running && (dut.u_synth.done === 1'b1)) begin
      for (int i = 0; i < VOICES; i++) begin
        top[i]     = m[i].phase[31];
        wrapped[i] = m[i].wrap;
      end
      dry = 0;
      wet = 0;
      for (int i = 0; i < VOICES; i++) begin
        synced = m[i].c.sync && wrapped[(i + VOICES - 1) % VOICES] && !m[i].start;
        t = voice_sample(i, top, wrapped);
        if (m[i].c.filt) begin
          wet += t;
        end
        else begin
          dry += t;
        end
        // the chip's voice: its phase and LFSR as the model's
        check(dut.u_synth.vs[i].phase == m[i].phase && dut.u_synth.vs[i].noise == m[i].lfsr,
              $sformatf("sample %0d, voice %0d: phase %h noise %h, want %h %h", n_samples, i,
                        dut.u_synth.vs[i].phase, dut.u_synth.vs[i].noise, m[i].phase, m[i].lfsr));
        // hard sync on the chip: the phase started again, so it holds its step
        if (synced) begin
          n_sync += int'(dut.u_synth.vs[i].phase == dut.u_synth.cfg_r[i].step);
        end
      end
      fy   = filter_sample(clip(wet), m_fcfg);
      want = clip(longint'(dry) + longint'(fy));
      n_clipped += int'(want != dry + fy);
      got = int'(dut.u_synth.sample);
      check(got == want, $sformatf("sample %0d: %0d, want %0d", n_samples, got, want));
      check(int'(dut.u_filter.y) == fy,
            $sformatf("sample %0d: the filter %0d, want %0d", n_samples, dut.u_filter.y, fy));
      made.push_back(got);
      if (fd_voices != 0) begin
        $fwrite(fd_voices, "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d\n", n_samples, part[0], part[1],
                part[2], part[3], dut.u_synth.f_x, dut.u_filter.y, dut.u_filter.c.cutoff, got);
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
    fd = $fopen("lab16-tune.h", "w");
    $fwrite(fd, "// the tune's first line, as tb_lab_16 played it: {Hz, ms}\n");
    $fwrite(fd, "static const note_t tune[] = {\n");
    for (int i = 0; i < ((NOTES > 0) ? NOTES : 11); i++) begin
      t  = tune(TUNE_W'(i));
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
  localparam int LOOP = 60 * UNIT_SAMPLES;  // the script: 60 units

  initial begin : tests
    int units;
    for (int i = 0; i < VOICES; i++) begin
      m[i]      = '{default: 0};
      m[i].lfsr = NOISE_SEED;
    end
    m_fcfg = '0;
    m_lp1  = 0;
    m_low  = 0;
    m_band = 0;
    m_high = 0;
    @(posedge dut.srst_n);  // the reset ends: the PLL is locked
    running = 1'b1;
    write_tune();
    if (TRACE) begin
      fd_notes = $fopen("notes.csv", "w");
      $fwrite(fd_notes, "sample,voice,wave,step,length\n");
      fd_voices = $fopen("voices.csv", "w");
      $fwrite(fd_voices, "n,v0,v1,v2,v3,filter_in,filter_out,cutoff,sample\n");
    end

    if (NOTES > 0) begin
      // only the first notes: as they power up
      units = 0;
      for (int i = 0; i < NOTES; i++) begin
        units += int'(tune(TUNE_W'(i)).after);
      end
      wait_made(units * UNIT_SAMPLES);
      check(led_n[4:0] == ~5'b00100, $sformatf("power-up: LEDs %b, want x00100", ~led_n));
    end
    else begin
      // 1. the script once, as it powers up: low-pass, soft
      wait_made(LOOP);
      check(led_n[4:0] == ~5'b00100, $sformatf("power-up: LEDs %b, want x00100", ~led_n));

      // 2. the peak, then a mode after the other
      press(2);
      for (int k = 1; k <= 4; k++) begin
        wait_made(LOOP + k * LOOP / 5);
        press(1);
      end
      wait_made(2 * LOOP + UNIT_SAMPLES);
      check(led_n[4:0] == ~5'b11000, $sformatf("at the end: LEDs %b, want x11000", ~led_n));
      for (int k = 0; k < 5; k++) begin
        check(n_sound[k] > 0, $sformatf("no note played with sound %0d", k));
      end
      check(n_ring > 0, "no sample ring-modulated");
      check(n_sync > 0, "no hard sync seen on the chip");
      check(n_noise > 0, "the noise never stepped");
    end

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

    if (fd_notes != 0) begin
      $fclose(fd_notes);
      $fclose(fd_voices);
    end
    $display("tb_lab_16: %0d samples checked against the model, %0d clipped; notes of each sound %0d %0d %0d %0d %0d",
             n_samples, n_clipped, n_sound[0], n_sound[1], n_sound[2], n_sound[3], n_sound[4]);
    $display("tb_lab_16: %0d samples ring-modulated, %0d hard syncs on the chip, %0d noise steps",
             n_ring, n_sync, n_noise);
    $display("tb_lab_16: %0d samples at the pins, %0d frames checked, %0d errors",
             u_amp.left.size(), u_chk.n_frames, errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_16", (errors == 0 && n_samples > 0 && u_chk.n_frames > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(8s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_16");
    $finish;
  end

endmodule : tb_lab_16

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 16: soundmath-minus
// -----------------------------------------------------------------------------
