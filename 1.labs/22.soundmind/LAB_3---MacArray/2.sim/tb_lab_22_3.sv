// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 3 bench: the whole chip (lab_22_3) and its firmware,
// composer_mac.c or voice_mac.c (+IMEM=<file>.hex), on the RGB LCD build.
// The bench is the PC on the console: it prints each line, and passes
// when the firmware's own test says "pass" and the program says "done".
// run-sim.sh checks the tunes and the gains against step 1's Python.
//==========================================================================

module tb_lab_22_3 #(
    parameter int MAC_N      = 8,     // the MAC array's lanes
    parameter int TIMEOUT_MS = 1000,  // of the board's time
    parameter bit WAVES      = 1'b0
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

  lab_22_3 #(
      .KEY_SAMPLE_US (2),
      .VIDEO_OUT     (soc_pkg::VIDEO_LCD),
      .MAC_N         (MAC_N)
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

  initial begin
    if (WAVES) begin
      $dumpfile("tb_lab_22_3.fst");
      $dumpvars(0, tb_lab_22_3);
    end
  end

  //--------------------------------------
  // The firmware: kept, and written back once the reset is on (tb_soc)
  //--------------------------------------
  soc_pkg::imem_img_t imem_img;  // words, or halfwords with PLUS_RVC_BUILD
  string       imem = "composer_mac.hex";

  initial begin
    #1ns;
    void'($value$plusargs("IMEM=%s", imem));
    $readmemh(imem, dut.u_cpu.u_imem.mem);
    imem_img = dut.u_cpu.u_imem.mem;
    wait (dut.srst_n === 1'b0);
    #1ns;
    dut.u_cpu.u_imem.mem = imem_img;
    $display("tb_lab_22_3: %s, MAC_N = %0d", imem, MAC_N);
    // the assertions: from the reset on (Verilator: vmain.cpp starts them off)
    wait (dut.srst_n === 1'b1);
    repeat (16) @(posedge dut.clk);
    $asserton;
  end

  //--------------------------------------
  // The console, line by line, from the end of the reset on
  //--------------------------------------
  string line = "";
  bit    fw_pass = 1'b0;
  bit    fw_fail = 1'b0;

  function automatic bit has(input string s, input string what);
    for (int i = 0; i + what.len() <= s.len(); i++) begin
      if (s.substr(i, i + what.len() - 1) == what) begin
        return 1'b1;
      end
    end
    return 1'b0;
  endfunction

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
        fw_pass |= has(line, ": pass");
        fw_fail |= has(line, "FAIL");
        if (has(line, ": done")) begin
          if (fw_pass && !fw_fail) begin
            $display("PASS");
          end
          else begin
            $display("FAIL: the firmware's test");
          end
          $finish;
        end
        line = "";
      end
      else if (c != 8'h0d) begin
        line = {line, string'(c)};
      end
    end
  end

  initial begin
    #(TIMEOUT_MS * 1ms);
    $display("FAIL: timeout");
    $finish;
  end

endmodule : tb_lab_22_3

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
