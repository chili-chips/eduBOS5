// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 20, part 5, bench: the whole chip (part 4's lab_20_4) running
// sprites_multiplex.c. The bench watches the engine fetch, and counts each
// sprite's appearances in a frame: a number, X and Y, and how many lines
// were drawn from it. Checked:
//   - multiplexing: 64 balls a frame from 32 sprites, each whole (64
//     lines): a move that came late would cut a ball
//   - flicker: 24 balls on one line, 16 drawn a frame. Numbers not turned:
//     the same 16 (balls 0 to 15) each frame. Turned by 8 a frame: ball v
//     on sprite (v + 8 t) % 24, kept while that is below 16; every ball is
//     drawn in 2 of 3 frames
//   - the program's own test, pass on the UART
// One multiplexing frame as a PNG file, lab20-5_0001.png.
//==========================================================================

module tb_lab_20_5 #(
    parameter string IMEM  = "sprites_multiplex.hex",
    parameter bit    WAVES = 1'b0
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

  lab_20_4 #(
      .KEY_SAMPLE_US (2)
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
      $dumpfile("tb_lab_20_5.fst");
      $dumpvars(0, tb_lab_20_5);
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

  // from the end of the reset on, with the line idle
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
        fw_pass |= has(line, "sprites_multiplex: pass");
        fw_fail |= has(line, "sprites_multiplex: FAIL");
        line = "";
      end
      else if (c != 8'h0d) begin
        line = {line, string'(c)};
      end
    end
  end

  //--------------------------------------
  // The engine's fetch: who is drawn, at F_LOAD, one clock a sprite a line
  //--------------------------------------
  int  lines[longint];  // {number, X, Y}: lines drawn this frame
  int  n_mux = 0;  // multiplexing frames
  int  n_flk = 0;  // flicker frames
  int  flk_mask[$];  // the balls drawn in each flicker frame
  wire clk_pix = dut.clk_pix;
  bit  started = 1'b0;  // the program's first raster interrupt: from then on

  // the balls of the flicker scene drawn when the numbers turn by 8 t
  function automatic int flk_want(input int t);
    int m = 0;
    for (int v = 0; v < 24; v++) begin
      if ((v + 8 * t) % 24 < 16) begin
        m |= 1 << v;
      end
    end
    return m;
  endfunction

  task automatic frame_done();
    int  ys[int];
    int  mask = 0;
    int  cut = 0;
    if (lines.num() == 0) begin
      return;
    end
    foreach (lines[k]) begin
      ys[int'(k % 4096)] = 1;
      cut += int'(lines[k] != 64);
      mask |= 1 << ((int'((k >> 12) % 4096) - 20) / 52);
    end
    check(cut == 0, $sformatf("%0d balls cut short in a frame", cut));
    if (ys.num() == 1) begin  // one line of balls: flicker
      check(lines.num() == 16, $sformatf("flicker: %0d balls drawn, want 16", lines.num()));
      flk_mask.push_back(mask);
      n_flk++;
    end
    else begin
      check(lines.num() == 64, $sformatf("multiplexing: %0d balls drawn, want 64", lines.num()));
      n_mux++;
    end
    lines.delete();
  endtask

  always @(posedge clk_pix) begin
    if (dut.u_spr.irq === 1'b1) begin  // at line 720: the next frame is whole
      started <= 1'b1;
    end
    if ((started == 1'b1) && (dut.u_spr.u_spr.fstate == 2'd2)) begin  // F_LOAD
      int id;
      id = int'(dut.u_spr.u_spr.vid);
      lines[(longint'(id) << 24) | (longint'(dut.u_spr.u_spr.x_mem[id]) << 12)
            | longint'(dut.u_spr.u_spr.y_mem[id])]++;
    end
    if (dut.u_spr.u_spr.frame_end === 1'b1) begin
      frame_done();
    end
  end

  //--------------------------------------
  // A multiplexing frame as a PNG
  //--------------------------------------
  logic png_en = 1'b0;
  int   png_n;

  video_png #(
      .NAME     ("lab20-5"),
      .FRAMES   (1),
      .OVERSCAN (1'b0)
  ) u_png (
      .en     (png_en),
      .clk    (dut.clk_pix),
      .de     (dut.u_video.de3),
      .hs     (dut.u_video.hs3),
      .vs     (dut.u_video.vs3),
      .rgb    (dut.u_video.rgb3),
      .frames (png_n)
  );

  //--------------------------------------
  // The end
  //--------------------------------------
  initial begin : _main
    wait (n_mux >= 3);
    png_en = 1'b1;
    wait (fw_pass || fw_fail);
    wait (n_flk >= 9);
    check(fw_pass, "the firmware's test: pass on the UART");
    check(n_mux >= 7, $sformatf("%0d multiplexing frames, want 7 or more", n_mux));
    // 3 frames not turned, then 6 turned: t = 0, 1, 2, 0, 1, 2
    for (int i = 0; i < 9; i++) begin
      int t;
      t = (i < 3) ? 0 : (i - 3) % 3;  // assigned: an initializer here runs once
      check(flk_mask[i] == flk_want(t), $sformatf("flicker frame %0d: balls %h, want %h", i,
                                                  flk_mask[i], flk_want(t)));
    end
    check(u_sdram.errors == 0, $sformatf("the SDRAM model: %0d violations", u_sdram.errors));
    $display("tb_lab_20_5: %0d multiplexing frames of 64 whole balls from 32 sprites", n_mux);
    $display("tb_lab_20_5: %0d flicker frames of 16 of 24 balls; turned, each ball in 2 of 3",
             n_flk);
    $display("tb_lab_20_5: frame written to lab20-5_0001.png; %0d errors", errors);
    $display("%s: tb_lab_20_5", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

  initial begin
    #(600ms);
    $display("ERROR: timeout, %0d multiplexing and %0d flicker frames", n_mux, n_flk);
    $display("FAIL: tb_lab_20_5");
    $finish;
  end

endmodule : tb_lab_20_5

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
