// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 9 bench: the whole chip (lab_22_9) and its firmware,
// arranger.c. The microSD card holds BANK.BIN (bank2board.py --small),
// SONGS.BIN (downbeat.py data) and ARRANGE.TXT: a few songs to learn
// from, one tune, a few bars, at a fast tempo.
//   - every order the CPU gives the voices goes to orders.txt, with its
//     sample: run-sim.sh compares them with the arranger's notes
//   - every frame gets its sample in time; the music is not silent
//   - the console: the firmware's lines, until "arranger: done"
//==========================================================================

module tb_lab_22_9 #(
    parameter string IMEM       = "arranger.hex",
    parameter string FILES      = "sd/files.lst",
    parameter int    TIMEOUT_MS = 6000,  // of the board's time
    parameter bit    WAVES      = 1'b0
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
  logic [3:0] vid_p, vid_n;
  logic [1:0] lcd_r_lo;
  logic [4:0] lcd_b;
  logic lcd_g7, lcd_de, lcd_clk, lcd_bl;

  pullup (pad_clk);
  pullup (pad_att_n);
  pullup (pad_cmd);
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

  lab_22_9 #(
      .KEY_SAMPLE_US (2),
      .VIDEO_OUT     (soc_pkg::VIDEO_LCD)  // the faster to simulate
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

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_22_9.fst");
      $dumpvars(0, tb_lab_22_9);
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

  function automatic bit has(input string s, input string what);
    for (int i = 0; i + what.len() <= s.len(); i++) begin
      if (s.substr(i, i + what.len() - 1) == what) begin
        return 1'b1;
      end
    end
    return 1'b0;
  endfunction

  string line = "";
  bit    fw_done = 1'b0;  // the program's last line

  initial begin
    wait (dut.srst_n === 1'b0);
    forever begin
      logic [7:0] c;
      wait ((dut.srst_n === 1'b1) && (uart_tx === 1'b1));
      @(negedge uart_tx);
      #(BIT * 0.5);
      if (uart_tx !== 1'b0) begin  // a false start: no byte, as a real UART
        continue;
      end
      #(BIT);
      for (int i = 0; i < 8; i++) begin
        c[i] = uart_tx;
        #(BIT);
      end
      if (c == 8'h0a) begin
        $display("%t UART| %s", $realtime, line);
        if (has(line, "arranger: done")) fw_done = 1'b1;
        line = "";
      end
      else if (c != 8'h0d) begin
        line = {line, string'(c)};
      end
    end
  end

  //--------------------------------------
  // The orders, as the voices take them; the frames
  //--------------------------------------
  int  fd_orders, n_order = 0, n_play = 0, peak = 0, clks = 0, m_clks = 0;
  bit  making = 1'b0;

  initial fd_orders = $fopen("orders.txt", "w");

  always @(posedge dut.clk) begin : _engine
    if (dut.srst_n === 1'b1) begin
      if (dut.u_wave.u_voices.done === 1'b1) begin
        int s;
        s      = int'(dut.wave_sample);
        s      = s < 0 ? -s : s;
        peak   = s > peak ? s : peak;
        making = 1'b0;
        m_clks = clks > m_clks ? clks : m_clks;
      end
      clks++;
      if (dut.wave_tick === 1'b1) begin
        check(!making, "a frame starts, its sample not done");
        making = 1'b1;
        clks   = 0;
      end
      if (dut.u_wave.go === 1'b1) begin
        wavetable_pkg::wt_note_t nt;
        nt = dut.u_wave.note;
        // the sample, voice, order; step, level, the recording, the fall
        $fdisplay(fd_orders, "%0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                  dut.u_wave.ticks, dut.u_wave.from_csr.order.voice.value, dut.u_wave.what,
                  nt.step, nt.level, nt.sound.start, nt.sound.stop, nt.sound.loop_start,
                  nt.sound.loop_end, nt.rel_step);
        n_order++;
        n_play += int'(dut.u_wave.what == 2'd0);
      end
    end
  end : _engine

  //--------------------------------------
  // The end
  //--------------------------------------
  initial begin : _main
    wait (fw_done);
    $fclose(fd_orders);
    check(n_play > 0 && peak > 1000, $sformatf("no music: %0d notes, peak %0d", n_play, peak));
    check(u_sdram.errors == 0, $sformatf("the SDRAM model: %0d violations", u_sdram.errors));
    $display("tb_lab_22_9: %0d orders, %0d notes; peak %0d", n_order, n_play, peak);
    $display("tb_lab_22_9: a sample ready after %0d clocks at most, of 4480", m_clks);
    $display("tb_lab_22_9: %0d errors", errors);
    $display("%s: tb_lab_22_9", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

  initial begin
    #(TIMEOUT_MS * 1ms);
    $display("ERROR: timeout");
    $display("FAIL: tb_lab_22_9");
    $finish;
  end

endmodule : tb_lab_22_9

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
