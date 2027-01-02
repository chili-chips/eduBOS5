// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 3, bench: the whole SoC and its firmware, mod_player.c. The
// microSD card holds TEST.MOD (make_mod.py), a song with every effect.
//   - the orders: what the CPU tells the wave table, against mod_ref.py's
//     list: the same orders, in order, each at its sample, at most LATE late
//   - the recordings: each order's address, pitch and level go to
//     wavetable_model too, with mod_ref.py's own 16-bit recordings. Every
//     sample the voices make must be the model's
//   - the pins: the amplifier gets the same samples
//   - no voice ever waits for the SDRAM long enough to miss a frame
// Writes lab18_3.wav. WAVES=1: tb_lab_18_3.fst. SONG_MS: stop after that
// many ms of the song (JanusHDL); 0: all of it.
//==========================================================================

module tb_lab_18_3
  import wavetable_pkg::*;
  import wavetable_model::*;
#(
    parameter string IMEM    = "mod_player.hex",
    parameter string FILES   = "sd/files.lst",
    parameter string REF     = "sd/TEST.MOD",
    parameter int    PCM_AT  = 32'h200000,  // the recordings: a sample address
    parameter int    LATE    = 12,          // samples: 0.5 ms
    parameter int    SONG_MS = 0,
    parameter bit    WAVES   = 1'b0
);
  localparam realtime BIT = 1s / 115200;

  //--------------------------------------
  // The board
  //--------------------------------------
  logic        clk_27 = 1'b0;
  logic [ 1:0] led_n;
  logic        uart_tx;
  logic        sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_wen_n;
  logic [ 1:0] sdram_ba;
  logic [10:0] sdram_addr;
  logic [ 3:0] sdram_dqm;
  wire  [31:0] sdram_dq;
  wire edid_scl, edid_sda, sd_cmd, hspi_dat, lcd_hs, lcd_vs;
  wire  [3:0] sd_dat;
  logic flash_sck, flash_cs_n, flash_mosi, sd_clk, ws2812;
  logic i2s_bclk, i2s_lrck, i2s_din, pa_en;
  wire pad_clk, pad_att_n, pad_cmd;  // the gamepad port: nothing on it, pulled up
  pullup (pad_clk);
  pullup (pad_att_n);
  pullup (pad_cmd);
  logic [3:0] vid_p, vid_n;
  logic [1:0] lcd_r_lo;
  logic [4:0] lcd_b;
  logic lcd_g7, lcd_de, lcd_clk, lcd_bl;

  pullup (edid_scl);
  pullup (edid_sda);
  pullup (sd_cmd);
  pullup (sd_dat[0]);
  pullup (sd_dat[1]);
  pullup (sd_dat[2]);
  pullup (sd_dat[3]);
  pullup (hspi_dat);
  pullup (lcd_hs);
  pullup (lcd_vs);

  always #18.518ns clk_27 = ~clk_27;

  // power-up as tb_soc has it (5.sim/2.soc-rtl): the reset gets an edge
  initial begin
    force dut.u_clk_rst_gen.u_pll.srst_n    = 1'b1;
    force dut.u_clk_rst_gen.u_pll.final_rst = 1'b0;
    force dut.u_cpu.cpu_arst_n              = 1'b1;
    #1ns;
    release dut.u_clk_rst_gen.u_pll.srst_n;
    release dut.u_cpu.cpu_arst_n;
    release dut.u_clk_rst_gen.u_pll.final_rst;
  end

  lab_18_3 #(
      .KEY_SAMPLE_US (2),
      .VIDEO_OUT     (0)  // the LCD: the faster to simulate
  ) dut (
      .clk_27        (clk_27),
      .btn           (2'b00),
      .led_n         (led_n),
      .uart_rx       (1'b1),
      .uart_tx       (uart_tx),
      .edid_scl      (edid_scl),
      .edid_sda      (edid_sda),
      .flash_sck     (flash_sck),
      .flash_cs_n    (flash_cs_n),
      .flash_mosi    (flash_mosi),
      .flash_miso    (1'b1),
      .sd_clk        (sd_clk),
      .sd_cmd        (sd_cmd),
      .sd_dat        (sd_dat),
      .ws2812        (ws2812),
      .i2s_bclk      (i2s_bclk),
      .i2s_lrck      (i2s_lrck),
      .i2s_din       (i2s_din),
      .pa_en         (pa_en),
      .pad_clk       (pad_clk),
      .pad_att_n     (pad_att_n),
      .pad_cmd       (pad_cmd),
      .pad_dat       (1'b1),
      .rocker_n      (4'hf),
      .hspi_sclk     (1'b0),
      .hspi_csn      (1'b1),
      .hspi_dir      (1'b0),
      .hspi_dat      (hspi_dat),
      .vid_p         (vid_p),
      .vid_n         (vid_n),
      .lcd_r_lo      (lcd_r_lo),
      .lcd_g7        (lcd_g7),
      .lcd_b         (lcd_b),
      .lcd_de        (lcd_de),
      .lcd_clk       (lcd_clk),
      .lcd_bl        (lcd_bl),
      .lcd_hs        (lcd_hs),
      .lcd_vs        (lcd_vs),
      .O_sdram_clk   (sdram_clk),
      .O_sdram_cke   (sdram_cke),
      .O_sdram_cs_n  (sdram_cs_n),
      .O_sdram_ras_n (sdram_ras_n),
      .O_sdram_cas_n (sdram_cas_n),
      .O_sdram_wen_n (sdram_wen_n),
      .O_sdram_ba    (sdram_ba),
      .O_sdram_addr  (sdram_addr),
      .O_sdram_dqm   (sdram_dqm),
      .IO_sdram_dq   (sdram_dq)
  );

  sdram_model u_sdram (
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

  sd_card_model #(
      .FILES (FILES)
  ) u_card (
      .clk (sd_clk),
      .cmd (sd_cmd),
      .dat (sd_dat)
  );

  i2s_rx u_amp (
      .bclk  (i2s_bclk),
      .lrclk (i2s_lrck),
      .din   (i2s_din),
      .pa_en (pa_en)
  );

  int n_wav;

  i2s_wav #(
      .FILE ("lab18_3.wav")
  ) u_wav (
      .bclk    (i2s_bclk),
      .lrclk   (i2s_lrck),
      .din     (i2s_din),
      .en      (pa_en),
      .samples (n_wav)
  );

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_18_3.fst");
      $dumpvars(0, tb_lab_18_3);
    end
  end

  int errors = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      if (errors <= 20) begin
        $display("ERROR %t: %s", $realtime, what);
      end
    end
  endtask

  //--------------------------------------
  // The firmware, and the console
  //--------------------------------------
  soc_pkg::imem_img_t imem_img;  // words, or halfwords with PLUS_RVC_BUILD

  initial begin
    #1ns;
    $readmemh(IMEM, dut.u_cpu.u_imem.mem);
    imem_img = dut.u_cpu.u_imem.mem;
    wait (dut.srst_n === 1'b0);
    #1ns;
    dut.u_cpu.u_imem.mem = imem_img;
    // the assertions: from the reset on (Verilator: vmain.cpp starts them off)
    wait (dut.srst_n === 1'b1);
    repeat (16) @(posedge dut.clk);
    $asserton;
  end

  string line = "";
  bit    fw_done = 1'b0;  // the program's last line

  // the console: from the end of the reset on, with the line idle (until the
  // reset, the pin holds a random start value)
  initial begin
    wait (dut.srst_n === 1'b0);
    forever begin
      logic [7:0] c;
      wait ((dut.srst_n === 1'b1) && (uart_tx === 1'b1));
      @(negedge uart_tx);
      #(BIT * 0.5);
      if (uart_tx !== 1'b0) begin  // a false start: no byte, as a real UART
        $display("%t UART: start bit not 0, dropped", $realtime);
        continue;
      end
      #(BIT);
      for (int i = 0; i < 8; i++) begin
        c[i] = uart_tx;
        #(BIT);
      end
      if (c == 8'h0a) begin
        $display("%t UART| %s", $realtime, line);
        if (has(line, "mod_player: done")) fw_done = 1'b1;
        line = "";
      end
      else if (c != 8'h0d) begin
        line = {line, string'(c)};
      end
    end
  end

  function automatic bit has(input string s, input string what);
    for (int i = 0; i + what.len() <= s.len(); i++) begin
      if (s.substr(i, i + what.len() - 1) == what) begin
        return 1'b1;
      end
    end
    return 1'b0;
  endfunction

  //--------------------------------------
  // The reference: the orders, the recordings
  //--------------------------------------
  typedef struct {
    int at, what, voice, step, level, first, last, loop_start, loop_end;
  } order_t;

  order_t want[$];

  initial begin
    int fd, v;
    int pcm[$];
    order_t o;
    m_reset();
    fd = $fopen({REF, ".orders"}, "r");
    while ($fscanf(fd, "%d %d %d %d %d %d %d %d %d", o.at, o.what, o.voice, o.step, o.level, o.first,
                   o.last, o.loop_start, o.loop_end) == 9) begin
      want.push_back(o);
    end
    $fclose(fd);
    fd = $fopen({REF, ".pcm"}, "r");
    while ($fscanf(fd, "%d", v) == 1) begin
      pcm.push_back(v);
    end
    $fclose(fd);
    m_ram  = new[pcm.size()];
    m_base = PCM_AT;
    foreach (pcm[i]) begin
      m_ram[i] = pcm[i];
    end
    check(want.size() > 0 && pcm.size() > 0, "no reference: mod_ref.py's files");
  end

  //--------------------------------------
  // The orders and the samples, as the engine sees them
  //--------------------------------------
  int n_order = 0, n_sample = 0, n_tick = 0, song_at = -1, late = 0, worst = 0;
  int n_stall = 0, clks = 0, m_clks = 0, peak = 0;
  bit making = 1'b0;
  int sent[$];  // the samples made, to compare with the pins

  always @(posedge dut.clk) begin : _engine
    if (dut.srst_n === 1'b1) begin
      // first the sample that is done, then an order for the next one
      if (dut.u_wave.u_voices.done === 1'b1) begin
        int w;
        w = m_sample();
        check(int'(dut.wave_sample) == w, $sformatf("sample %0d: %0d, the model %0d", n_sample,
                                                    dut.wave_sample, w));
        if (w > peak) peak = w;
        n_sample++;
        making = 1'b0;
        if (clks > m_clks) m_clks = clks;
      end
      clks++;
      n_stall += int'(dut.u_wave.stall === 1'b1);
      if (dut.wave_tick === 1'b1) begin
        check(!making, "a frame starts, its sample not done");
        making = 1'b1;
        clks   = 0;
        n_tick++;
        if (dut.pa_en === 1'b1) sent.push_back(int'(dut.wave_sample));
      end
      if (dut.u_wave.go === 1'b1) begin
        wt_note_t nt;
        int v, what;
        nt   = dut.u_wave.note;
        v    = int'(dut.u_wave.from_csr.order.voice.value);
        what = int'(dut.u_wave.what);
        case (what)
          0: m_play(v, nt);
          1: m_stop(v);
          default: m_change(v, nt);
        endcase
        if (song_at < 0) song_at = n_tick;
        if (n_order < want.size()) begin
          order_t o;
          o    = want[n_order];
          late = n_tick - song_at - o.at;
          if (late > worst) worst = late;
          check(what == o.what && v == o.voice, $sformatf("order %0d: %0d for voice %0d, want %0d for %0d",
                                                         n_order, what, v, o.what, o.voice));
          check(late >= -1 && late <= LATE, $sformatf("order %0d: %0d samples late", n_order, late));
          if (what != 1) begin
            check(int'(nt.step) == o.step && int'(nt.level) == o.level, $sformatf(
                  "order %0d: step %0d level %0d, want %0d %0d", n_order, nt.step, nt.level, o.step,
                  o.level));
          end
          if (what == 0) begin
            check(int'(nt.sound.start) == o.first && int'(nt.sound.stop) == o.last &&
                  int'(nt.sound.loop_start) == o.loop_start && int'(nt.sound.loop_end) == o.loop_end &&
                  nt.sound.loop == (o.loop_end != 0), $sformatf("order %0d: the recording", n_order));
          end
        end
        n_order++;
      end
    end
  end : _engine

  //--------------------------------------
  // The end
  //--------------------------------------
  initial begin : _main
    int lag, bad, best;
    if (SONG_MS != 0) begin
      wait (song_at >= 0);
      #(SONG_MS * 1ms);
    end
    else begin
      wait (fw_done);
      #(15ms);  // the last notes fade
      check(n_order == want.size(), $sformatf("%0d orders, want %0d", n_order, want.size()));
      for (int v = 0; v < 4; v++) begin
        check(dut.u_wave.sounding[v] === 1'b0, $sformatf("voice %0d still sounds", v));
      end
    end
    check(n_order > 0 && peak > 1000, "no music");
    check(u_sdram.errors == 0, $sformatf("the SDRAM model: %0d violations", u_sdram.errors));
    // the pins: the samples of the frames, from the amplifier's first on
    best = 1 << 30;
    lag  = 0;
    for (int k = -3; k <= 3; k++) begin
      bad = 0;
      for (int i = 8; i < u_amp.left.size() - 8; i++) begin
        if (i + k < sent.size()) bad += int'(int'(u_amp.left[i]) != sent[i+k]);
      end
      if (bad < best) begin
        best = bad;
        lag  = k;
      end
    end
    check(best == 0 && u_amp.left.size() > 100, $sformatf("%0d of %0d samples at the pins differ", best,
                                                         u_amp.left.size()));
    $display("tb_lab_18_3: %0d orders as mod_ref.py's, at most %0d samples late", n_order, worst);
    $display("tb_lab_18_3: %0d samples as the model's, peak %0d; %0d at the pins (lag %0d)", n_sample,
             peak, u_amp.left.size(), lag);
    $display("tb_lab_18_3: a sample ready after %0d clocks at most, of 4480; %0d clocks waiting for the SDRAM",
             m_clks, n_stall);
    $display("tb_lab_18_3: %0d errors", errors);
    // a run that checks nothing fails too
    $display("%s: tb_lab_18_3", (errors == 0 && n_sample > 0 && u_amp.left.size() > 0) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin
    #(4s);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_18_3");
    $finish;
  end

endmodule : tb_lab_18_3

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
