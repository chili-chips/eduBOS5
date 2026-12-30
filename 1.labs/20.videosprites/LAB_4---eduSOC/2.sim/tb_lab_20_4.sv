// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 20, part 4, bench: the whole chip (lab_20_4) and its firmware,
// sprites_bounce.c, on HDMI (hdmi_fast: the pixel clock without the
// serializers). Checked, while the balls bounce:
//   - the firmware's own test, on the UART: frame 2's collisions (balls 0
//     and 1 touch, 0 in front; ball 2 on a wall)
//   - the raster interrupt: it rises 3 pixel clocks into line 720, then
//     360, then 720, ..., and the handler clears it within that line
//   - the split: the balls' body colours are written in the line of their
//     interrupt, 360 or 720, or the next
//   - the flash: balls 0 and 1 get the flash palette (3) after a frame
//     where they touched
// One frame as a PNG file, lab20-4.png: the third with the balls.
//==========================================================================

module tb_lab_20_4 #(
    parameter string IMEM  = "sprites_bounce.hex",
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
      $dumpfile("tb_lab_20_4.fst");
      $dumpvars(0, tb_lab_20_4);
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
        fw_pass |= has(line, "sprites_bounce: pass");
        fw_fail |= has(line, "sprites_bounce: FAIL");
        line = "";
      end
      else if (c != 8'h0d) begin
        line = {line, string'(c)};
      end
    end
  end

  //--------------------------------------
  // The raster interrupt, the split, the flash: at the sprites' side
  //--------------------------------------
  int  irqs = 0;  // rises seen
  int  want_line = 720;  // the next one's line
  int  irq_y = -1;  // the line of the last rise
  int  irq_at = 0;  // its pixel clock
  int  lat_max = 0;  // pixel clocks from a rise to its clear, the most
  int  pix_clk = 0;
  int  splits = 0;  // body colours written
  int  flashes = 0;  // sprites 0 and 1 written with palette 3
  bit  irq_q = 1'b0;
  wire clk_pix = dut.clk_pix;

  always @(posedge clk_pix) begin
    int a;
    int d;
    pix_clk++;
    if (dut.u_spr.irq === 1'b1 && !irq_q) begin
      irqs++;
      irq_y  = int'(dut.u_spr.y);
      irq_at = pix_clk;
      check(irq_y == want_line, $sformatf("raster interrupt %0d at line %0d, want %0d", irqs, irq_y,
                                          want_line));
      check(int'(dut.u_spr.x) == 3, $sformatf("raster interrupt %0d at x %0d, want 3", irqs,
                                              int'(dut.u_spr.x)));
      want_line = (want_line == 720) ? 360 : 720;
    end
    if (dut.u_spr.irq !== 1'b1 && irq_q) begin
      lat_max = (pix_clk - irq_at > lat_max) ? pix_clk - irq_at : lat_max;
      check(pix_clk - irq_at < 1650, "the handler clears the interrupt within its line");
    end
    irq_q = (dut.u_spr.irq === 1'b1);
    if (dut.u_spr.req === 1'b1 && dut.u_spr.we === 1'b1) begin
      a = int'(dut.u_spr.addr);
      d = int'(dut.u_spr.wdata);
      // a body colour (entry 2 of palettes 0..2), once the interrupts run
      if (irqs > 0 && a >= 'h100 && a < 'h130 && a % 16 == 2) begin
        splits++;
        check(int'(dut.u_spr.y) == irq_y || int'(dut.u_spr.y) == irq_y + 1,
              $sformatf("a body colour written at line %0d, its interrupt at %0d",
                        int'(dut.u_spr.y), irq_y));
      end
      if ((a == 2 || a == 6) && (d >> 4) % 4 == 3) begin
        flashes++;
      end
    end
  end

  //--------------------------------------
  // A frame as a PNG: the third with the balls
  //--------------------------------------
  logic png_en = 1'b0;
  int   png_n;

  video_png #(
      .NAME     ("lab20-4"),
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
    wait (irqs >= 4);  // the 2nd frame with the balls is out
    png_en = 1'b1;
    wait (fw_pass || fw_fail);
    wait (png_n >= 1);
    check(fw_pass, "the firmware's test: pass on the UART");
    check(splits >= 6, $sformatf("%0d body colours written, want 6 or more", splits));
    check(flashes >= 2, $sformatf("balls 0 and 1 flash: %0d writes", flashes));
    check(u_sdram.errors == 0, $sformatf("the SDRAM model: %0d violations", u_sdram.errors));
    $display("tb_lab_20_4: %0d raster interrupts, each cleared within %0d pixel clocks at most",
             irqs, lat_max);
    $display("tb_lab_20_4: %0d body colours written at their line; %0d flash writes", splits,
             flashes);
    $display("tb_lab_20_4: frame written to lab20-4_1.png; %0d errors", errors);
    $display("%s: tb_lab_20_4", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

  initial begin
    #(400ms);
    $display("ERROR: timeout, %0d raster interrupts", irqs);
    $display("FAIL: tb_lab_20_4");
    $finish;
  end

endmodule : tb_lab_20_4

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
