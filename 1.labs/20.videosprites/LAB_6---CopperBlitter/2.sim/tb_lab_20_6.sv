// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 20, part 6, bench: the whole chip (lab_20_6) running
// sprites_copper.c. Checked:
//   - the Copper, with the CPU idle: frames where the Copper makes all 68
//     writes and the CPU makes no access to the sprites' page; in each,
//     32 balls from 8 sprites, each whole (64 lines), and the body colour
//     of each band at its middle line
//   - the bobs: from the first blit on, 6 frames of the screen's tile
//     pixels against a model of the cell and glyph RAMs: the blitter on
//     the glyph RAM's second port never disturbs the screen, and the
//     glyphs it writes are the ones shown. The program blits in the
//     picture once, in the third of these frames, from line 200: each
//     blit then waits for a line's blanking. The text rows' last column
//     is a solid glyph: a blitter on port B a clock early changes its
//     last pixel
//   - the program's own test, pass on the UART: the soft bob's glyphs and
//     the blitter's the same, for 12 frames; the clocks each costs
// Two frames as PNG files: lab20-6-copper_0001.png, lab20-6-bobs_0001.png.
//==========================================================================

module tb_lab_20_6 #(
    parameter string IMEM  = "sprites_copper.hex",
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

  lab_20_6 #(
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
      $dumpfile("tb_lab_20_6.fst");
      $dumpvars(0, tb_lab_20_6);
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
        fw_pass |= has(line, "sprites_copper: pass");
        fw_fail |= has(line, "sprites_copper: FAIL");
        line = "";
      end
      else if (c != 8'h0d) begin
        line = {line, string'(c)};
      end
    end
  end


  //--------------------------------------
  // A frame, as the engine counts it: from line 720 to line 720
  //--------------------------------------
  localparam int COP_ENTRIES = 68;  // the list: 4 bands of 8 X, 8 Y, 1 colour
  localparam int BAND_H = 180;
  localparam int BODY[4] = '{12'hf44, 12'h4f4, 12'h48f, 12'hfc2};

  wire  clk_pix = dut.clk_pix;
  int   lines[longint];  // {number, X, Y}: lines drawn this frame
  int   cop_writes = 0;  // the Copper's writes this frame
  int   cpu_acc = 0;  // the CPU's accesses to the sprites' page this frame
  int   body_ok = 0;  // the bands whose colour was right at their middle
  int   n_cop = 0;  // frames of the Copper alone
  bit   blitted = 1'b0;  // the blitter has run
  int   n_tile = 0;  // frames of the bobs checked, pixel by pixel
  bit   tile_on = 1'b0;
  int   tile_px = 0;  // pixels checked
  int   tile_bad = 0;
  int   pic_writes = 0;  // CPU writes to the cells or glyphs in the picture
  logic png_cop = 1'b0;  // the PNG files: a Copper frame, a bobs frame
  logic png_bob = 1'b0;
  int   png_cop_n;
  int   png_bob_n;

  task automatic frame_done();
    int cut = 0;
    if ((cop_writes == COP_ENTRIES) && (cpu_acc == 0)) begin
      foreach (lines[k]) begin
        cut += int'(lines[k] != 64);
      end
      check(lines.num() == 32, $sformatf("Copper: %0d balls drawn, want 32", lines.num()));
      check(cut == 0, $sformatf("Copper: %0d balls cut short", cut));
      check(body_ok == 4, $sformatf("Copper: %0d bands with their colour, want 4", body_ok));
      n_cop++;
      png_cop <= 1'b1;
    end
    if (tile_on) begin
      n_tile++;
    end
    if (blitted && (n_tile < 6)) begin
      tile_on = 1'b1;
    end
    else begin
      tile_on = 1'b0;
    end
    lines.delete();
    cop_writes = 0;
    cpu_acc    = 0;
    body_ok    = 0;
  endtask

  always @(posedge clk_pix) begin
    if (dut.u_spr.u_spr.fstate == 2'd2) begin  // F_LOAD: a sprite's line
      int id;
      id = int'(dut.u_spr.u_spr.vid);
      lines[(longint'(id) << 24) | (longint'(dut.u_spr.u_spr.x_mem[id]) << 12)
            | longint'(dut.u_spr.u_spr.y_mem[id])]++;
    end
    cop_writes += int'(dut.u_spr.cop_take === 1'b1);
    cpu_acc += int'(dut.u_spr.req === 1'b1);
    if ((dut.u_spr.x == '0) && (int'(dut.u_spr.y) % BAND_H == BAND_H / 2)
        && (int'(dut.u_spr.y) < 4 * BAND_H)) begin
      body_ok += int'(int'(dut.u_spr.u_spr.pal_mem[2]) == BODY[int'(dut.u_spr.y) / BAND_H]);
    end
    blitted |= (dut.rst_pix_n === 1'b1) && (dut.u_spr.u_blt.busy === 1'b1);
    if (dut.u_spr.u_spr.frame_end === 1'b1) begin
      frame_done();
    end
  end

  //--------------------------------------
  // The tiles, pixel by pixel: the cell and glyph RAMs make each one
  //--------------------------------------
  always @(posedge clk_pix) begin
    if (tile_on && (dut.u_video.act2 === 1'b1)) begin
      int          px;
      int          py;
      logic [15:0] tcell;  // the cell: {bg, fg, glyph}
      logic [ 7:0] row;
      video_pkg::rgb_t want;
      px   = int'(dut.u_video.pix_x);
      py   = int'(dut.u_video.pix_y);
      tcell = {dut.u_video.g_cell_ram[1].mem[(py / 16) * 160 + px / 8],
              dut.u_video.g_cell_ram[0].mem[(py / 16) * 160 + px / 8]};
      row  = dut.u_video.glyph_mem[{tcell[7:0], 4'(py % 16)}];
      want = video_pkg::PALETTE[row[7 - px % 8] ? tcell[11:8] : tcell[15:12]];
      tile_px++;
      if (dut.u_video.tile !== want) begin
        tile_bad++;
        check(1'b0, $sformatf("tile at x %0d, y %0d: %h, want %h", px, py, dut.u_video.tile,
                              want));
      end
    end
  end

  // the bobs' frames: the CPU writes the screen only in the blanking
  always @(posedge dut.clk) begin
    if (tile_on && (int'(dut.u_video.vcnt) < 720)) begin
      pic_writes += int'((dut.u_video.glyph_we === 1'b1) || (dut.u_video.cell_we != 2'b00));
    end
  end

  //--------------------------------------
  // Two frames as PNG files
  //--------------------------------------
  video_png #(
      .NAME     ("lab20-6-copper"),
      .FRAMES   (1),
      .OVERSCAN (1'b0)
  ) u_png_cop (
      .en     (png_cop),
      .clk    (dut.clk_pix),
      .de     (dut.u_video.de3),
      .hs     (dut.u_video.hs3),
      .vs     (dut.u_video.vs3),
      .rgb    (dut.u_video.rgb3),
      .frames (png_cop_n)
  );

  video_png #(
      .NAME     ("lab20-6-bobs"),
      .FRAMES   (1),
      .OVERSCAN (1'b0)
  ) u_png_bob (
      .en     (png_bob),
      .clk    (dut.clk_pix),
      .de     (dut.u_video.de3),
      .hs     (dut.u_video.hs3),
      .vs     (dut.u_video.vs3),
      .rgb    (dut.u_video.rgb3),
      .frames (png_bob_n)
  );

  always @(posedge clk_pix) begin
    if (png_cop_n > 0) begin
      png_cop <= 1'b0;
    end
    png_bob <= (n_tile >= 3) && (png_bob_n == 0);
  end

  //--------------------------------------
  // The end
  //--------------------------------------
  initial begin : _main
    wait (fw_pass || fw_fail);
    wait (n_tile >= 6);
    check(fw_pass, "the firmware's test: pass on the UART");
    check(n_cop >= 3, $sformatf("%0d frames of the Copper alone, want 3 or more", n_cop));
    check(pic_writes == 0, $sformatf("%0d CPU writes to the screen in the picture", pic_writes));
    check(tile_px == 6 * 1280 * 720, $sformatf("%0d tile pixels checked", tile_px));
    check(u_sdram.errors == 0, $sformatf("the SDRAM model: %0d violations", u_sdram.errors));
    $display("tb_lab_20_6: %0d frames of the Copper alone: 32 balls from 8 sprites, 4 colours,",
             n_cop);
    $display("tb_lab_20_6:   no CPU access to the sprites");
    $display("tb_lab_20_6: %0d frames of bobs, %0d tile pixels as the RAMs say, %0d not", n_tile,
             tile_px, tile_bad);
    $display("tb_lab_20_6: frames written to lab20-6-copper_0001.png, lab20-6-bobs_0001.png; %0d errors",
             errors);
    $display("%s: tb_lab_20_6", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

  initial begin
    #(600ms);
    $display("ERROR: timeout, %0d Copper frames, %0d bob frames", n_cop, n_tile);
    $display("FAIL: tb_lab_20_6");
    $finish;
  end

endmodule : tb_lab_20_6

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
