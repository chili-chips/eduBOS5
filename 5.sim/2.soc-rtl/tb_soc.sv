// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The eduSOC bench: the whole SoC (eduSOC) runs a program, with models
// of the Gowin primitives, the SDRAM and every device on the board
// (5.sim/0.models). The bench is the PC on the other end of the UART, the
// finger on the buttons, the monitor, the card, the pad, the BL616.
//
// +APP=<name> picks the program (default main):
//   main     4.sw/main.c (IMEM's initial value, imem.INIT.vh):
//            1. the console until the prompt: hello, "CSR: pass", "SDRAM:
//               pass"  2. a typed line comes back (the echo)  3. S1 gives
//               "[S1]"  4. the UART bus master: the CSR id, the scratch
//               register, the SDRAM, DMEM, the video frame buffer, an unmapped
//               page, a free CSR page, each with its checksum; an IMEM
//               write (IMWR): the CPU restarts
//   edid, flash, rainbow, gamepad, melody, beeps, sid, sdcard, hspi, video, rtc, irq, tetris: the
//            example 4.sw/examples/<name>.c, loaded from
//            6.build/sw_build/<name>/imem.hex at time 0; its console and
//            its device are checked (check_<name> below)
//   fcapz    main.c, with FCAPZ = 1: the bench is the PC's debugger at the
//            JTAG pins (GW_JTAG: 5.sim/0.models/gw_jtag.sv): fCAPZ's ELA
//            captures S1 pressed by its EIO and the CPU halted by it, the
//            bench reads the samples back and checks them (check_fcapz)
// Parameters: VIDEO_OUT (the bench's default: the LCD, the faster to
// simulate; 1: HDMI), SD_BUS (sd_card's mode), I2C_KHZ (i2c_master's bus
// clock, 100 or 400), FCAPZ (the on-chip debug), TIMEOUT_US, TETRIS_SHORT
// (tetris: only the start, up to the title; for JanusHDL, lab 8),
// FCAPZ_SHORT (fcapz: from 200 us on, while the firmware boots: the TAP, the
// cores, capture 2 with a shorter window; for JanusHDL, lab 5).
// PNG_FRAMES > 0: the monitor (5.sim/0.models/video_png.sv) writes that
// many frames of the screen to PNG_DIR (soc_<n>.png), OVERSCAN with the
// blanking. With HDMI it sees the TMDS pins through tmds_rx.sv, and the
// video check takes its pixels from there (not from the encoders).
// WAV: the speaker (5.sim/0.models/i2s_wav.sv) writes what it plays to a
// .wav file (+WAV=<file>, default soc.wav); MELODY_MS: the melody check
// then waits that much more sound.
// PASS or FAIL at the end; FAIL also when the time runs out (TIMEOUT).
//==========================================================================

module tb_soc
  import font_pkg::*;
#(
    parameter int    TIMEOUT_US = 40000,
    parameter int    VIDEO_OUT  = 0,      // 0: the RGB LCD, 1: HDMI
    parameter bit    SD_BUS     = 1'b0,
    parameter int    I2C_KHZ    = 100,
    parameter bit    FCAPZ      = 1'b0,   // fCAPZ, the on-chip debug on JTAG
    parameter int    PNG_FRAMES = 0,      // frames of the screen to PNG files; 0: none
    parameter string PNG_DIR    = ".",
    parameter bit    OVERSCAN   = 1'b1,   // the PNG files with the blanking
    parameter bit    WAV        = 1'b0,   // the speaker's sound to a .wav file (+WAV=<file>)
    parameter int    MELODY_MS  = 0,      // melody: this much more sound after the checks
    parameter bit    FCAPZ_SHORT  = 1'b0,  // fcapz: no wait for main.c, no capture 1
    parameter bit    TETRIS_SHORT = 1'b0,  // tetris: stop after the title
    parameter bit    PLUS_ICACHE  = soc_pkg::PLUS_ICACHE_BUILD  // the instruction cache
);
  localparam realtime BIT = 1s / 115200;
  localparam string   ECHO = "eduSOC 123";

  logic        clk_27 = 1'b0;
  logic [ 1:0] btn = '0;
  logic [ 1:0] led_n;
  logic        uart_rx = 1'b1;  // to the FPGA
  logic        uart_tx;  // from the FPGA

  logic        sdram_clk, sdram_cke, sdram_cs_n, sdram_ras_n, sdram_cas_n, sdram_wen_n;
  logic [ 1:0] sdram_ba;
  logic [10:0] sdram_addr;
  logic [ 3:0] sdram_dqm;
  wire  [31:0] sdram_dq;

  wire edid_scl, edid_sda, sd_cmd, hspi_dat, lcd_hs, lcd_vs;
  wire  [3:0] sd_dat;
  logic flash_sck, flash_cs_n, flash_mosi, flash_miso, sd_clk, ws2812;
  logic i2s_bclk, i2s_lrck, i2s_din, pa_en;
  wire  pad_clk, pad_att_n, pad_cmd, pad_dat;  // the gamepad port: the DS2 or the rocker
  wire  [3:0] rocker_n;  // the rocker's RHT, LET, DWN, UP
  logic hspi_sclk, hspi_csn, hspi_dir;
  logic [3:0] vid_p, vid_n;
  logic [1:0] lcd_r_lo;
  logic [4:0] lcd_b;
  logic lcd_g7, lcd_de, lcd_clk, lcd_bl;
  logic jtag_tck = 1'b0, jtag_tms = 1'b1, jtag_tdi = 1'b0;  // the PC's JTAG (the BL616)
  wire  jtag_tdo;

  // the board's pull-ups: DDC, microSD, the BL616 link; HDMI's hot plug
  // detect (pin 26, an input with HDMI: a monitor is there); TDO, which
  // nothing drives without FCAPZ
  pullup (jtag_tdo);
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
  // the FPGA's own pull-ups on the gamepad port (PULL_MODE=UP in eduSOC.cst)
  pullup (pad_clk);
  pullup (pad_att_n);
  pullup (pad_cmd);
  pullup (pad_dat);
  pullup (rocker_n[0]);
  pullup (rocker_n[1]);
  pullup (rocker_n[2]);
  pullup (rocker_n[3]);

  always #18.518ns clk_27 = ~clk_27;

  // Power-up, as the board's GSR does it: the reset gets an edge after time
  // 0. With LOCK low from time 0, final_rst (fpga_pll.sv) has no edge, and a
  // register at a random start value (SEED) keeps it until the first clk_108
  // edge. So srst_n and the CPU's reset flop (cpu_arst_n) start high, and
  // final_rst rises at 1 ns: both fall before the first clock
  initial begin
    force dut.u_clk_rst_gen.u_pll.srst_n    = 1'b1;
    force dut.u_clk_rst_gen.u_pll.final_rst = 1'b0;
    force dut.u_cpu.cpu_arst_n              = 1'b1;
    #1ns;
    release dut.u_clk_rst_gen.u_pll.srst_n;  // variables: stay 1 until assigned
    release dut.u_cpu.cpu_arst_n;
    release dut.u_clk_rst_gen.u_pll.final_rst;
  end

  // The pins are the design's from its reset on. On the board, the FPGA's
  // configuration starts every register at its reset value (Gowin GSR) and
  // holds the pins high (weak pull-ups) until then. Here the registers
  // start at SEED's random values (0 with SEED=off) until the reset reaches
  // them (at 1 ns, above), and those values reach the pins: at the reset
  // they jump to their reset values, a jump of 0 ns that no board makes
  // (SEED=off: SCL and SDA rise together, a stop with no setup time). The
  // models that check the pins (u_edid, u_led) start after the reset's
  // first clock (pins_on), and first check the pins' reset values (the
  // lines idle).
  logic pins_on = 1'b0;

  initial begin
    wait (dut.srst_n === 1'b0);
    @(posedge dut.clk);
    #1ns;
    pins_on = 1'b1;
  end

  eduSOC #(
      .KEY_SAMPLE_US (2),          // the bench's button is clean: debounce in 6 us
      .VIDEO_OUT     (VIDEO_OUT),
      .SD_BUS        (SD_BUS),
      .I2C_KHZ       (I2C_KHZ),
      .FCAPZ         (FCAPZ),
      .PLUS_ICACHE   (PLUS_ICACHE)
  ) dut (
      .clk_27        (clk_27),
      .jtag_tck      (jtag_tck),
      .jtag_tms      (jtag_tms),
      .jtag_tdi      (jtag_tdi),
      .jtag_tdo      (jtag_tdo),
      .btn           (btn),
      .led_n         (led_n),
      .uart_rx       (uart_rx),
      .uart_tx       (uart_tx),
      .edid_scl      (edid_scl),
      .edid_sda      (edid_sda),
      .flash_sck     (flash_sck),
      .flash_cs_n    (flash_cs_n),
      .flash_mosi    (flash_mosi),
      .flash_miso    (flash_miso),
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
      .pad_dat       (pad_dat),
      .rocker_n      (rocker_n),
      .hspi_sclk     (hspi_sclk),
      .hspi_csn      (hspi_csn),
      .hspi_dir      (hspi_dir),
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

  //--------------------------------------------------------
  // the devices
  //--------------------------------------------------------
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

  edid_model #(
      .KHZ (I2C_KHZ)
  ) u_edid (
      .scl (edid_scl),
      .sda (edid_sda),
      .en  (pins_on)
  );

  spi_flash_model u_flash (
      .sck  (flash_sck),
      .cs_n (flash_cs_n),
      .mosi (flash_mosi),
      .miso (flash_miso)
  );

  sd_card_model #(
      .FAT32 (SD_BUS)  // SPI mode with FAT16 (and an MBR), the SD bus with FAT32
  ) u_card (
      .clk (sd_clk),
      .cmd (sd_cmd),
      .dat (sd_dat)
  );

  ws2812_rx u_led (
      .din (ws2812),
      .en  (pins_on)
  );

  i2s_rx u_amp (
      .bclk  (i2s_bclk),
      .lrclk (i2s_lrck),
      .din   (i2s_din),
      .pa_en (pa_en)
  );

  if (WAV) begin : g_wav
    int NC_samples;

    i2s_wav #(
        .FILE ("soc.wav")
    ) u_wav (
        .bclk    (i2s_bclk),
        .lrclk   (i2s_lrck),
        .din     (i2s_din),
        .en      (pa_en),
        .samples (NC_samples)
    );
  end : g_wav

  // the DS2 gamepad: DAT is open drain on the pad
  logic ds2_dat;

  ds2_model u_pad (
      .clk   (pad_clk),
      .att_n (pad_att_n),
      .cmd   (pad_cmd),
      .dat   (ds2_dat)
  );

  assign pad_dat = ds2_dat ? 1'bz : 1'b0;

  // The 5-way rocker module, on the same pins: a pressed key shorts its pin
  // to COM, on GND. Bits: up, down, left, right, mid, set, rst
  logic [6:0] rk = '0;

  for (genvar i = 0; i < 4; i++) begin : g_rk_dir
    assign rocker_n[i] = rk[i] ? 1'b0 : 1'bz;
  end : g_rk_dir

  assign pad_clk   = rk[4] ? 1'b0 : 1'bz;
  assign pad_att_n = rk[5] ? 1'b0 : 1'bz;
  assign pad_dat   = rk[6] ? 1'b0 : 1'bz;

  // A pressed key's pin must read 0. A 1 or an X: the FPGA drives it, a
  // short on the board. Checked from the reset on, for every program
  int rk_fights = 0;

  always @(posedge clk_27) begin
    #1ns;
    if (pins_on && (({pad_dat, pad_att_n, pad_clk, rocker_n} & rk) !== 7'd0)) begin
      if (rk_fights == 0) begin
        $display("%t FAIL: the gamepad port drives a pressed rocker key: keys %b, pins %b",
                 $realtime, rk, {pad_dat, pad_att_n, pad_clk, rocker_n});
      end
      rk_fights++;
    end
  end

  // at power-up a rocker may be plugged in, its keys held: MID and SET
  // for 10 us from the reset, too short to count as a press
  initial begin
    wait (pins_on);
    rk[5:4] = 2'b11;
    #10us;
    rk[5:4] = 2'b00;
  end

  bl616_hspi_model u_bl616 (
      .sclk (hspi_sclk),
      .csn  (hspi_csn),
      .dir  (hspi_dir),
      .dat  (hspi_dat)
  );

  //--------------------------------------------------------
  // the program: main.c, or an example's image
  //--------------------------------------------------------
  string app = "main";
  string sw  = "6.build/sw_build";  // +SW=<dir>: the images of another build (SDRAM_CODE)
  int    ic_fetches = 0, ic_sdram = 0, ic_fills = 0, ic_waits = 0;  // PLUS_ICACHE (below)
  int    ic_fill_clocks = 0;

  // The image is kept and written back once the reset is on: until the
  // reset's first clock the registers hold their random start values (SEED),
  // and the UART loader's IMEM write enable may be one of them. A board
  // starts its registers at their reset values (Gowin GSR)
  soc_pkg::imem_img_t imem_img;  // words, or halfwords with PLUS_RVC_BUILD

  initial begin
    #1ns;  // after imem's initial block; the CPU is in reset (the PLL locks at 1 us)
    void'($value$plusargs("SW=%s", sw));
    if ($value$plusargs("APP=%s", app) && app != "main" && app != "fcapz") begin
      $readmemh({sw, "/", app, "/imem.hex"}, dut.u_cpu.u_imem.mem);
    end
    imem_img = dut.u_cpu.u_imem.mem;
    wait (dut.srst_n === 1'b0);
    #1ns;
    dut.u_cpu.u_imem.mem = imem_img;
    $display("tb_soc: APP=%s VIDEO_OUT=%0d SD_BUS=%0d I2C_KHZ=%0d", app, VIDEO_OUT, SD_BUS,
             I2C_KHZ);
  end

  //--------------------------------------------------------
  // the console: what the FPGA sends, line by line
  //--------------------------------------------------------
  string line = "", text = "", all = "";
  byte   rx_q   [$];  // every byte, for the bus master's answers
  int    n_lines = 0;
  int    n_chars = 0;  // counts up with every byte: wait_for waits on it

  // It listens from the end of the reset on, with the line idle: until the
  // reset, the pin holds a random start value (SEED)
  initial begin
    wait (dut.srst_n === 1'b0);
    forever begin
      logic [7:0] c;
      wait ((dut.srst_n === 1'b1) && (uart_tx === 1'b1));
      @(negedge uart_tx);
      #(BIT * 0.5);
      if (uart_tx !== 1'b0) begin  // a false start: no byte, as a real UART
        $display("%t FAIL: start bit not 0, dropped", $realtime);
        continue;
      end
      #(BIT);
      for (int i = 0; i < 8; i++) begin
        c[i] = uart_tx;
        #(BIT);
      end
      if (uart_tx !== 1'b1) begin
        $display("%t FAIL: no stop bit", $realtime);
      end
      text = {text, string'(c)};
      all  = {all, string'(c)};
      rx_q.push_back(c);
      n_chars++;
      if (c == 8'h0a) begin
        $display("%t UART| %s", $realtime, line);
        n_lines++;
        line = "";
      end
      else if (c != 8'h0d) begin
        line = {line, string'(c)};
      end
    end
  end

  task automatic send(input byte c);
    uart_rx = 1'b0;
    #(BIT);
    for (int i = 0; i < 8; i++) begin
      uart_rx = c[i];
      #(BIT);
    end
    uart_rx = 1'b1;
    #(BIT);
  endtask

  // what is in s, starting at from or later
  function automatic bit has(input string s, input string what, input int from = 0);
    for (int i = from; i + what.len() <= s.len(); i++) begin
      if (s.substr(i, i + what.len() - 1) == what) begin
        return 1'b1;
      end
    end
    return 1'b0;
  endfunction

  // the decimal number in s right after key; -1 if key is not there
  function automatic int num_after(input string s, input string key);
    for (int i = 0; i + key.len() <= s.len(); i++) begin
      if (s.substr(i, i + key.len() - 1) == key) begin
        int n = 0, k = i + key.len();
        if (k >= s.len() || s[k] < "0" || s[k] > "9") begin
          return -1;
        end
        while (k < s.len() && s[k] >= "0" && s[k] <= "9") begin
          n = n * 10 + (s[k] - "0");
          k++;
        end
        return n;
      end
    end
    return -1;
  endfunction

  // wait until the console has said what, or for ms milliseconds.
  // Speed: after each byte, only the new text is searched. A plain
  // wait (has(all, what)) searches the whole console again and again:
  // in Verilator, at every clock.
  task automatic wait_for(input string what, input int ms);
    fork
      begin
        int from = 0;  // where a match can still start
        while (!has(all, what, from)) begin
          // a match may begin in the last what.len() - 1 bytes
          from = all.len() - what.len() + 1;
          if (from < 0) begin
            from = 0;
          end
          @(n_chars);
        end
      end
      #(ms * 1ms);
    join_any
    disable fork;
  endtask

  //--------------------------------------------------------
  // the UART bus master: BUSR, BUSW (in a session: SOP ... EOP)
  //--------------------------------------------------------
  localparam byte C_SOP = 8'h12, C_EOP = 8'h14, C_BUSW = 8'h0E, C_BUSR = 8'h0F, C_IMWR = 8'h1A;

  task automatic answer(input int n, output byte b[]);
    fork
      wait (rx_q.size() >= n);
      #(BIT * 10 * (n + 5));
    join_any
    disable fork;
    b = new[n];
    foreach (b[i]) begin
      b[i] = (rx_q.size() > 0) ? rx_q.pop_front() : 8'h00;
    end
  endtask

  task automatic bus_read(input logic [31:0] addr, output logic [31:0] data, output bit ok);
    byte b[];
    logic [7:0] sum;
    rx_q.delete();
    send(C_BUSR);
    sum = 0;
    for (int i = 0; i < 4; i++) begin
      send(addr[i*8+:8]);
      sum += addr[i*8+:8];
    end
    answer(5, b);
    for (int i = 0; i < 4; i++) begin
      data[i*8+:8] = b[i];
      sum += b[i];
    end
    ok = (b[4] == sum);
  endtask

  task automatic bus_write(input logic [31:0] addr, input logic [31:0] data, output bit ok);
    byte b[];
    logic [7:0] sum;
    rx_q.delete();
    send(C_BUSW);
    sum = 8'h0F;
    for (int i = 0; i < 4; i++) begin
      send(addr[i*8+:8]);
      sum += addr[i*8+:8];
    end
    for (int i = 0; i < 4; i++) begin
      send(data[i*8+:8]);
      sum += data[i*8+:8];
    end
    send(8'h0F);  // all four bytes
    answer(1, b);
    ok = (b[0] == sum);
  endtask

  //--------------------------------------------------------
  // checks
  //--------------------------------------------------------
  int fails = 0;

  task automatic check(input bit ok, input string what);
    $display("%t %s: %s", $realtime, ok ? "ok  " : "FAIL", what);
    if (!ok) begin
      fails++;
    end
  endtask

  task automatic check_says(input string what);
    check(has(all, what), $sformatf("console: \"%s\"", what));
  endtask

  //--------------------------------------------------------
  // main.c: the base system
  //--------------------------------------------------------
  task automatic check_main();
    wait (has(text, "echoes.\015\n"));
    check(has(text, "eduSOC: hello from eduBOS5"), "hello");
    check(has(text, "id 65534f43, version 0.1.0, 108 MHz"), "id, version, clock");
    check(has(text, "CSR: pass"), "CSR scratch register");
    check(has(text, "SDRAM: pass"), "SDRAM");

    text = "";
    for (int i = 0; i < ECHO.len(); i++) begin
      send(ECHO[i]);
    end
    #(BIT * 30);
    check(text == ECHO, $sformatf("echo: \"%s\"", text));

    text = "";
    btn[0] = 1'b1;
    #50us;
    btn[0] = 1'b0;
    #(BIT * 50);
    check(text == "[S1]", $sformatf("button S1: \"%s\"", text));
    check(led_n[0] !== 1'bx && led_n[1] === 1'b1, "LEDs driven, LED1 off with S1 up");

    begin
      logic [31:0] d;
      bit ok;
      send(C_SOP);
      bus_read(32'h2000_0000, d, ok);
      check(ok && d == 32'h6553_4F43, $sformatf("UART bus: read csr.sys.id = %08h", d));
      bus_write(32'h2000_000C, 32'h1234_5678, ok);
      check(ok, "UART bus: write csr.sys.scratch");
      bus_read(32'h2000_000C, d, ok);
      check(ok && d == 32'h1234_5678, $sformatf("UART bus: read csr.sys.scratch = %08h", d));
      bus_write(32'h4000_1000, 32'hCAFE_F00D, ok);
      check(ok, "UART bus: write SDRAM");
      bus_read(32'h4000_1000, d, ok);
      check(ok && d == 32'hCAFE_F00D, $sformatf("UART bus: read SDRAM = %08h", d));
      // DMEM port B, while the CPU runs: a word main.c leaves alone (its
      // .data and .bss are empty, the stack is at the top)
      bus_write(32'h1000_0800, 32'h5EED_D0E5, ok);
      check(ok, "UART bus: write DMEM");
      bus_read(32'h1000_0800, d, ok);
      check(ok && d == 32'h5EED_D0E5, $sformatf("UART bus: read DMEM = %08h", d));
      bus_write(32'h3000_0008, 32'h0000_F241, ok);
      bus_read(32'h3000_0008, d, ok);
      check(ok && d == 32'h0000_F241, $sformatf("UART bus: a video cell = %08h", d));
      bus_read(32'h3001_1058, d, ok);  // glyph 'A' (0x41), row 6: word 0x416
      check(ok && d == 32'h0000_00c6, $sformatf("UART bus: a glyph row of 'A' = %08h", d));
      bus_read(32'h5000_0000, d, ok);
      check(ok && d == 32'hDEAD_BEEF, $sformatf("UART bus: read an unmapped page = %08h", d));
      bus_read(32'h2000_0F00, d, ok);
      check(ok && d == 32'h0, $sformatf("UART bus: read a free CSR page = %08h", d));

      // IMWR: the last word of IMEM (no code there); the CPU restarts
      begin
        byte b[];
        logic [15:0] a = 16'h3FFC;
        logic [31:0] w = 32'h0000_0013;  // nop
        logic [ 7:0] sum = a[7:0] + a[15:8] + w[7:0] + w[15:8] + w[23:16] + w[31:24];
        rx_q.delete();
        send(C_IMWR);
        send(a[7:0]);
        send(a[15:8]);
        for (int i = 0; i < 4; i++) begin
          send(w[i*8+:8]);
        end
        answer(1, b);
        check(b[0] == sum, "UART bus: IMWR, its checksum");
      end
      send(C_EOP);
      text = "";
      fork
        wait (has(text, "SDRAM: pass"));
        #10ms;
      join_any
      disable fork;
      check(has(text, "eduSOC: hello from eduBOS5") && has(text, "SDRAM: pass"),
            "the CPU restarted after IMWR");
      check(u_sdram.errors == 0, $sformatf("SDRAM timing: %0d violation(s)%s", u_sdram.errors,
                                           (u_sdram.errors == 0) ? "" : {", the first: ",
                                           u_sdram.first_error}));
    end
  endtask

  //--------------------------------------------------------
  // edid: the monitor's EDID, 1280x720 preferred
  //--------------------------------------------------------
  task automatic load_edid();
    logic [7:0] e  [128];
    logic [7:0] sum;
    string      name = "eduSOC-MON";
    for (int i = 0; i < 128; i++) begin
      e[i] = (i >= 1 && i <= 6) ? 8'hff : 8'h00;  // the header
    end
    e[8]  = 8'h14;  // "EDU": 5, 4, 21
    e[9]  = 8'h95;
    e[10] = 8'h34;  // product 1234
    e[11] = 8'h12;
    e[18] = 8'h01;  // EDID 1.3
    e[19] = 8'h03;
    e[35] = 8'h21;  // 640x480@60, 800x600@60
    e[36] = 8'h08;  // 1024x768@60
    for (int i = 38; i < 54; i++) begin
      e[i] = 8'h01;  // unused standard timings
    end
    e[38] = 8'h81;  // 1280x1024@60
    e[39] = 8'h80;
    e[40] = 8'hd1;  // 1920x1080@60
    e[41] = 8'hc0;
    // the preferred mode: 1280x720, 74.25 MHz, blanking 370 x 30
    e[54] = 8'h01;
    e[55] = 8'h1d;
    e[56] = 8'h00;
    e[57] = 8'h72;
    e[58] = 8'h51;
    e[59] = 8'hd0;
    e[60] = 8'h1e;
    e[61] = 8'h20;
    // the name
    e[75] = 8'hfc;
    for (int i = 0; i < 13; i++) begin
      e[77+i] = (i < name.len()) ? name[i] : (i == name.len()) ? 8'h0a : 8'h20;
    end
    sum = 0;
    for (int i = 0; i < 127; i++) begin
      sum += e[i];
    end
    e[127] = -sum;
    for (int i = 0; i < 128; i++) begin
      u_edid.mem[i] = e[i];
    end
  endtask

  task automatic check_edid();
    wait_for("edid: done", 60);
    check_says($sformatf("(I2C %0d kHz)", I2C_KHZ));
    check_says("edid: header and checksum ok");
    check_says("maker: EDU, product 1234");
    check_says("name: eduSOC-MON");
    check_says("preferred: 1280x720 @ 60 Hz, pixel clock 74 MHz");
    check_says("established: 640x480@60 800x600@60 1024x768@60");
    check_says("standard: 1280x1024@60 1920x1080@60");
    check(u_edid.n_reads == 128, $sformatf("EDID: %0d bytes read", u_edid.n_reads));
    check(u_edid.bad_timing == 0,
          $sformatf("I2C at %0d kHz: %0d timing violations%s", I2C_KHZ, u_edid.bad_timing,
                    (u_edid.bad_timing == 0) ? "" : {", the first at ", u_edid.first_bad}));
  endtask

  //--------------------------------------------------------
  // flash: the ID, the protected bitstream, a sector of the user area
  //--------------------------------------------------------
  task automatic check_flash();
    string b0 = "";
    wait_for("flash: done", 60);
    for (int i = 0; i < 16; i++) begin
      b0 = {b0, $sformatf(" %02x", 8'(8'ha5 ^ (i * 8'h11)))};
    end
    check_says("flash ID: 0b 40 17");
    check_says({"bytes at 0x000000:", b0});
    check_says("erase at 0x000000: refused");
    check_says("erase, program, read back: pass");
    check(u_flash.bad_writes == 0 && u_flash.errors == 0 && u_flash.erases == 1
          && u_flash.programs == 1,
          $sformatf("flash: %0d erase, %0d program, %0d below the bitstream's end, %0d bus errors",
                    u_flash.erases, u_flash.programs, u_flash.bad_writes, u_flash.errors));
  endtask

  //--------------------------------------------------------
  // rtc: the carry into sec_hi, against the cycle counter, never backwards
  //--------------------------------------------------------
  // The firmware sets the clock 10 us before the carry, reads it, waits
  // 20 us (cycle counter) and reads it again: the RTC itself must show
  // those times (the bench's windows allow the reads' own clocks)
  task automatic check_rtc();
    int before_ns, after_ns, rtc_ns, cyc_ns;
    wait_for("rtc: done", 30);
    before_ns = num_after(all, "before: 00000000:ffffffff s ");
    after_ns  = num_after(all, "after:  00000001:00000000 s ");
    rtc_ns    = num_after(all, "20 us: rtc ");
    cyc_ns    = num_after(all, " ns, cycle counter ");
    check(before_ns >= 999_990_000 && before_ns < 999_991_000,
          $sformatf("rtc: set 10 us before the carry, read at %0d ns", before_ns));
    check(after_ns >= 10_000 && after_ns < 12_000,
          $sformatf("rtc: the carry into sec_hi, then %0d ns", after_ns));
    check(rtc_ns >= 20_000 && rtc_ns < 21_500 && cyc_ns >= rtc_ns && cyc_ns - rtc_ns < 1000,
          $sformatf("rtc: 20 us, rtc %0d ns, cycle counter %0d ns", rtc_ns, cyc_ns));
    check_says("rtc: pass");
  endtask

  //--------------------------------------------------------
  // irq (PLUS_RTOS): timer ticks, then a byte from the PC, both taken by
  // the firmware's trap handler
  //--------------------------------------------------------
  // The firmware counts 20 ticks of 100 us (it rearms mtimecmp in the
  // handler), against mtime and the cycle counter; then the bench sends a
  // byte, and the UART's interrupt takes it
  task automatic check_irq();
    int us, cyc_us;
    wait_for("irq: send a byte", 10);
    us     = num_after(all, " ticks in ");
    cyc_us = num_after(all, " us, ");
    check(us >= 2000 && us < 2100, $sformatf("irq: 20 ticks of 100 us in %0d us", us));
    check(cyc_us >= us - 2 && cyc_us <= us + 2,
          $sformatf("irq: mtime %0d us, cycle counter %0d us", us, cyc_us));
    send(8'h52);  // "R"
    wait_for("irq: done", 5);
    check_says("irq: got 52");
    check_says("irq: pass");
  endtask

  //--------------------------------------------------------
  // freertos (PLUS_RTOS): FreeRTOS, two tasks. blink turns LED0 on or off every
  // 2 ticks (2 ms), print prints it; then a byte from the PC, taken by the
  // UART's interrupt; then the kernel's costs, measured by the firmware
  //--------------------------------------------------------
  // LED0's changes at the pin, from 0 to 1 or 1 to 0 (not from X)
  realtime led0_at[$];
  logic    led0_was = 1'bx;
  always @(led_n[0]) begin
    if (!$isunknown(led0_was) && !$isunknown(led_n[0])) begin
      led0_at.push_back($realtime);
    end
    led0_was = led_n[0];
  end

  task automatic check_freertos();
    int  tick, yield, slice, used_b, used_p, worst;
    real gap;
    wait_for("freertos: FreeRTOS", 5);
    led0_at.delete();  // from here: the reset's change is not blink's
    wait_for("freertos: send a byte", 10);
    send(8'h52);  // "R"
    wait_for("freertos: done", 80);
    check_says("freertos: FreeRTOS V11.3.3, two tasks");
    check_says("freertos: got 52");
    // the tick, at the pin: 6 changes, 2 ms apart, whatever the printer does
    worst = 0;
    for (int i = 1; i < led0_at.size(); i++) begin
      gap = (led0_at[i] - led0_at[i-1]) / 1us;
      if (gap < 1990 || gap > 2010) begin
        worst = int'(gap);
      end
    end
    check(led0_at.size() == 6 && worst == 0,
          $sformatf("freertos: LED0 changed %0d times, every 2 ms%s", led0_at.size(),
                    worst == 0 ? "" : $sformatf(" (once after %0d us)", worst)));
    tick   = num_after(all, "freertos: costs: tick ");
    yield  = num_after(all, " cycles, a yield switch ");
    slice  = num_after(all, ", a tick switch ");
    used_b = num_after(all, "in words: blink ");
    used_p = num_after(all, ", print ");
    check(tick > 0 && yield > 0 && slice > 0,
          $sformatf("freertos: costs: the tick %0d cycles, a yield switch %0d, a tick switch %0d", tick,
                    yield, slice));
    check(used_b > 0 && used_b <= 64 && used_p > 0 && used_p <= 64,
          $sformatf("freertos: stacks: blink used %0d, print %0d of 72 words (64 at most)", used_b,
                    used_p));
    check_says("freertos: pass");
  endtask

  // freertos_full: FreeRTOS with queues, mutexes, timers, heap_4 and the stack
  // check; the firmware measures what each costs, the bench reports it
  task automatic check_freertos_full();
    wait_for("freertos_full: FreeRTOS", 5);
    send(8'h52);  // a console byte: its interrupt must not stop the program
    wait_for("freertos_full: done", 80);
    check_says("freertos_full: FreeRTOS V11.3.3, the options' costs");
    check_says("freertos_full: stacks used, in words: main ");
    check_says("freertos_full: pass");  // each cost measured, each under 65536 cycles
  endtask

  //--------------------------------------------------------
  // rainbow: the first colours of the wheel on the LED
  //--------------------------------------------------------
  function automatic logic [23:0] wheel(logic [7:0] pos);
    logic [7:0] r, g, b;
    if (pos < 85) begin
      r = 8'(255 - pos * 3);
      g = 8'(pos * 3);
      b = 0;
    end
    else if (pos < 170) begin
      pos -= 85;
      r = 0;
      g = 8'(255 - pos * 3);
      b = 8'(pos * 3);
    end
    else begin
      pos -= 170;
      r = 8'(pos * 3);
      g = 0;
      b = 8'(255 - pos * 3);
    end
    return {r >> 3, g >> 3, b >> 3};
  endfunction

  task automatic check_rainbow();
    fork
      wait (u_led.rgb.size() >= 4);
      #30ms;
    join_any
    disable fork;
    check(u_led.rgb.size() >= 4, $sformatf("WS2812: %0d colours", u_led.rgb.size()));
    for (int k = 0; k < 4 && k < u_led.rgb.size(); k++) begin
      check(u_led.rgb[k] == wheel(8'(2 * k)),
            $sformatf("WS2812: colour %0d = %06h (%06h)", k, u_led.rgb[k], wheel(8'(2 * k))));
    end
    check(u_led.bad_bits == 0,
          $sformatf("WS2812: every bit 0.35 or 0.8 us%s", (u_led.bad_bits == 0) ? "" :
                    $sformatf(" (%0d bad, the first at %s)", u_led.bad_bits, u_led.first_bad)));
  endtask

  //--------------------------------------------------------
  // gamepad: analog mode, two button states
  //--------------------------------------------------------
  task automatic check_gamepad();
    u_pad.buttons = ~16'h4010;  // CROSS, UP
    u_pad.lx      = 8'h20;
    u_pad.ly      = 8'he0;
    u_pad.rx      = 8'h80;
    u_pad.ry      = 8'h7f;
    wait_for("buttons: UP CROSS; left 20,e0 right 80,7f", 40);
    check_says("gamepad: analog");
    check_says("buttons: UP CROSS; left 20,e0 right 80,7f");
    u_pad.buttons = ~16'h0008;  // START
    wait_for("buttons: START; left 20,e0 right 80,7f", 40);
    check_says("buttons: START; left 20,e0 right 80,7f");
  endtask

  //--------------------------------------------------------
  // melody: the first note, E5 (659 Hz), as a square wave
  //--------------------------------------------------------
  task automatic check_melody();
    int first, n, runs, len, sum_len, bad;
    logic signed [15:0] s, last;
    wait_for("melody: playing at 24107 Hz", 20);
    check_says("melody: playing at 24107 Hz");
    fork
      wait (u_amp.left.size() >= 450);
      #25ms;
    join_any
    disable fork;
    // from the first sample that is not silence: the half periods
    first = 0;
    while (first < u_amp.left.size() && u_amp.left[first] == 0) begin
      first++;
    end
    n       = u_amp.left.size();
    runs    = 0;
    len     = 0;
    sum_len = 0;
    bad     = 0;
    last    = (first < n) ? u_amp.left[first] : 0;
    for (int i = first; i < n; i++) begin
      s = u_amp.left[i];
      if (s != 4000 && s != -4000) begin
        bad++;
      end
      if (s != last) begin
        if (runs > 0) begin  // the first run may be cut
          sum_len += len;
        end
        runs++;
        len = 0;
      end
      len++;
      last = s;
    end
    check(n - first >= 300 && bad == 0, $sformatf("I2S: %0d samples, %0d not +-4000", n - first, bad));
    // 24107 / (2 x 659) = 18.3 samples a half period
    check(runs > 10 && sum_len * 10 >= 178 * (runs - 1) && sum_len * 10 <= 188 * (runs - 1),
          $sformatf("I2S: %0d half periods, %0d samples each (18.3)", runs - 1,
                    (runs > 1) ? sum_len / (runs - 1) : 0));
    if (MELODY_MS > 0) begin
      #(MELODY_MS * 1ms);
    end
  endtask

  //--------------------------------------------------------
  // beeps: the hardware synth (csr.synth); its first note, E4 (329.63 Hz),
  // a sine: its pitch from the upward zero crossings
  //--------------------------------------------------------
  task automatic check_beeps();
    int first, n, k, a, b;
    real f;
    wait_for("beeps: playing at 24107 Hz, A4 step 78391571", 20);
    check_says("beeps: playing at 24107 Hz, A4 step 78391571");
    fork
      wait (u_amp.left.size() >= 2000);
      #100ms;
    join_any
    disable fork;
    first = 0;
    while (first < u_amp.left.size() && u_amp.left[first] == 0) begin
      first++;
    end
    // 1500 samples of the first note (62 ms), from its 200th
    n = first + 1700;
    k = 0;
    a = 0;
    b = 0;
    for (int i = first + 201; i < n && i < u_amp.left.size(); i++) begin
      if (u_amp.left[i-1] < 0 && u_amp.left[i] >= 0) begin
        if (k == 0) begin
          a = i;
        end
        b = i;
        k++;
      end
    end
    f = (k > 1) ? (real'(k - 1) * 24107.0 / real'(b - a)) : 0.0;
    check(k > 10 && f > 327.0 && f < 332.0,
          $sformatf("beeps: the first note %0.2f Hz (%0d crossings), want 329.63", f, k));
    if (MELODY_MS > 0) begin
      #(MELODY_MS * 1ms);
    end
  endtask

  //--------------------------------------------------------
  // sid: the synth with its filter (lab 16); its first note, E4 (329.63
  // Hz), a saw through the swept low-pass: its pitch from the upward zero
  // crossings, from 166 ms in, when the cutoff has passed the note (while
  // it crosses it, the filter's moving phase bends the pitch heard)
  //--------------------------------------------------------
  task automatic check_sid();
    int first, n, k, a, b;
    real f;
    wait_for("sid: playing at 24107 Hz, cutoff 4098 to 40974", 20);
    check_says("sid: playing at 24107 Hz, cutoff 4098 to 40974");
    fork
      wait (u_amp.left.size() >= 10000);
      #500ms;
    join_any
    disable fork;
    first = 0;
    while (first < u_amp.left.size() && u_amp.left[first] == 0) begin
      first++;
    end
    // 4000 samples of the first note (166 ms), from its 4000th
    n = first + 8000;
    k = 0;
    a = 0;
    b = 0;
    for (int i = first + 4001; i < n && i < u_amp.left.size(); i++) begin
      if (u_amp.left[i-1] < 0 && u_amp.left[i] >= 0) begin
        if (k == 0) begin
          a = i;
        end
        b = i;
        k++;
      end
    end
    f = (k > 1) ? (real'(k - 1) * 24107.0 / real'(b - a)) : 0.0;
    check(k > 40 && f > 327.0 && f < 332.0,
          $sformatf("sid: the first note %0.2f Hz (%0d crossings), want 329.63", f, k));
    if (MELODY_MS > 0) begin
      #(MELODY_MS * 1ms);
    end
  endtask

  //--------------------------------------------------------
  // organ: lab 17's partials, drawbars 88 8000 000 on E4: the 16', 5 1/3'
  // and 8' sines at gain 24, the other six absent. Their levels: one
  // bin of a Fourier transform each (a Hann window, 4096 samples of the
  // first note, 1000 in)
  //--------------------------------------------------------
  function automatic real level_at(input int first, input int n, input real hz);
    real re, im, w, sw;
    re = 0.0;
    im = 0.0;
    sw = 0.0;
    for (int i = 0; i < n; i++) begin
      w = 0.5 - 0.5 * $cos(2.0 * 3.14159265358979 * i / (n - 1));
      re += w * u_amp.left[first+i] * $cos(2.0 * 3.14159265358979 * hz * i / 24107.142857);
      im += w * u_amp.left[first+i] * $sin(2.0 * 3.14159265358979 * hz * i / 24107.142857);
      sw += w;
    end
    return 2.0 * $sqrt(re * re + im * im) / sw;
  endfunction

  task automatic check_organ();
    real bar_ratio[9] = '{0.5, 1.5, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 8.0};
    real want = 32767.0 * 65535.0 / 65536.0 * 24.0 / 256.0;  // gain 24 of 255
    real e4 = 329.6276, a;
    int  first;
    wait_for("organ: drawbars 88 8000 000 at 24107 Hz", 20);
    check_says("organ: drawbars 88 8000 000 at 24107 Hz");
    fork
      wait (u_amp.left.size() >= 6000);
      #400ms;
    join_any
    disable fork;
    first = 0;
    while (first < u_amp.left.size() && u_amp.left[first] == 0) begin
      first++;
    end
    first += 1000;
    check(first + 4096 <= u_amp.left.size(), "organ: 5096 samples of its first note");
    if (first + 4096 > u_amp.left.size()) begin
      return;
    end
    foreach (bar_ratio[b]) begin
      a = level_at(first, 4096, e4 * bar_ratio[b]);
      if (b < 3) begin
        check(a > want * 0.97 && a < want * 1.03,
              $sformatf("organ: drawbar %0d (%0.1f Hz) %0.1f, want %0.1f", b + 1,
                        e4 * bar_ratio[b], a, want));
      end
      else begin
        check(a < want * 0.01, $sformatf("organ: drawbar %0d (%0.1f Hz) %0.1f, want none",
                                         b + 1, e4 * bar_ratio[b], a));
      end
    end
    if (MELODY_MS > 0) begin
      #(MELODY_MS * 1ms);
    end
  endtask

  //--------------------------------------------------------
  // lab 22: the programs end with "done"; the lab's scripts check the rest
  //--------------------------------------------------------
  // lab 22, part 0a: four tunes by rules; LAB_0a's run-sim.sh compares them
  task automatic check_rules();
    wait_for("rules: done", 200);
    check_says("rules: done");
  endtask

  // lab 22, part 0: four tunes; that lab's run-sim.sh compares their notes
  task automatic check_markov();
    wait_for("markov: done", 200);
    check_says("markov: done");
  endtask

  // lab 22, part 1: the same from a neural network; LAB_1's run-sim.sh
  // and composer_aot, part 2: TFLite Micro's model compiled ahead; LAB_2's run-aot.sh
  task automatic check_composer();
    wait_for("composer: done", 400);
    check_says("composer: done");
  endtask

  // lab 22, part 1: the voice network's gains; LAB_1's run-voice.sh
  // and voice_aot, part 2: compiled ahead the same way
  task automatic check_voice();
    wait_for("voice: done", 300);  // 21 lines of 32 gains, about 7.5 ms each
    check_says("voice: done");
  endtask

  //--------------------------------------------------------
  // synth_clocks: each block of the synth, in CPU clocks a sample
  //--------------------------------------------------------
  task automatic check_synth_clocks();
    string blocks[] = '{
        "seq_next",
        "osc_step",
        "wave_square",
        "env_step",
        "vca",
        "mix",
        "i2s_out",
        "voice_sample",
        "a sample",
        "a new note",
        "hw_play",
        "a new note, hardware",
        "svf_step",
        "hw_filter",
        "additive_step",
        "hw_partial"
    };
    wait_for("synth_clocks: done", 100);
    check_says("synth_clocks: 24107 Hz at 108 MHz: 4480 clocks a sample");
    foreach (blocks[i]) begin
      check_says({"synth_clocks: ", blocks[i], " "});
    end
  endtask

  //--------------------------------------------------------
  // sdcard: the FAT volume on the card
  //--------------------------------------------------------
  task automatic check_sdcard();
    wait_for("sdcard: done", 120);
    check_says(SD_BUS ? "sdcard: SD bus, 4 bits, SDHC" : "sdcard: SPI mode, SDHC");
    check_says(SD_BUS ? "FAT32, the root directory:" : "FAT16, the root directory:");
    check_says("  HELLO.TXT  24");
    check_says("  DATA.BIN  5000");
    check_says("  DOCS/  0");
    check(!has(all, "EDUSOC") && !has(all, "DELETED"), "sdcard: no volume label, no deleted file");
    check_says("Hello from the SD card!");
    check_says($sformatf("DATA.BIN: 5000 bytes, sum %0d", u_card.sum_data));
    check(u_card.bad_cmds == 0 && u_card.errors == 0,
          $sformatf("sdcard: %0d bad commands, %0d bus errors", u_card.bad_cmds, u_card.errors));
  endtask

  //--------------------------------------------------------
  // hspi: bytes to the FPGA, and back + 1
  //--------------------------------------------------------
  task automatic check_hspi();
    byte b[];
    wait_for("hspi: ready", 10);
    u_bl616.write('{8'h61, 8'h62, 8'h63, 8'h64});
    wait_for("hspi: got 64", 10);
    check_says("hspi: got 61");
    check_says("hspi: got 64");
    u_bl616.read(4, b);
    check(b[0] == 8'h62 && b[1] == 8'h63 && b[2] == 8'h64 && b[3] == 8'h65,
          $sformatf("hspi: read back %02x %02x %02x %02x", b[0], b[1], b[2], b[3]));
    u_bl616.read(1, b);
    check(b[0] == 8'h00, $sformatf("hspi: a read with nothing to send: %02x", b[0]));
  endtask

  //--------------------------------------------------------
  // video: the screen's top left, pixel by pixel, against the cells the
  // example writes and the font (font_pkg's FONT)
  //--------------------------------------------------------
  localparam int VW = 320, VH = 112;  // the part checked: 40 cells x 7 rows
  logic [23:0] seen[VH][VW];
  int vx = 0, vy = -1, vlines = 0;
  bit capture = 0;

  localparam logic [23:0] PAL[16] = '{
      24'h000000, 24'h0000AA, 24'h00AA00, 24'h00AAAA, 24'hAA0000, 24'hAA00AA, 24'hAA5500,
      24'hAAAAAA, 24'h555555, 24'h5555FF, 24'h55FF55, 24'h55FFFF, 24'hFF5555, 24'hFF55FF,
      24'hFFFF55, 24'hFFFFFF};

  // a pixel as it comes out: RGB888 (HDMI) or RGB565 on 8 bits (the LCD)
  function automatic logic [23:0] as_out(logic [23:0] c);
    return (VIDEO_OUT != 0) ? c : {c[23:19], 3'b000, c[15:10], 2'b00, c[7:3], 3'b000};
  endfunction

  // one pixel of the screen; the scan restarts at each vertical sync
  task automatic pixel(input bit de, input bit vs, input logic [23:0] c);
    if (vs) begin
      vy = -1;
      vx = 0;
      return;
    end
    if (de) begin
      if (vx == 0) begin
        vy++;
      end
      if (capture && vy >= 0 && vy < VH && vx < VW) begin
        seen[vy][vx] = c;
      end
      vx++;
    end
    else if (vx != 0) begin
      vx = 0;
      if (capture && vy >= 0) begin
        vlines++;
      end
    end
  endtask

  // the screen to PNG files: from the video check on; the frames so far
  bit png_en = 1'b0;
  int png_frames;

  if (VIDEO_OUT == 0) begin : g_lcd_scan
    logic [23:0] lcd_rgb;

    assign lcd_rgb = {vid_n[2], vid_p[3], vid_n[3], lcd_r_lo, 3'b000,
                      lcd_g7, vid_p[0], vid_n[0], vid_p[1], vid_n[1], vid_p[2], 2'b00,
                      lcd_b, 3'b000};

    // the panel takes the pins on the clock's falling edge
    always @(negedge lcd_clk) begin
      pixel(lcd_de, lcd_vs === 1'b0, lcd_rgb);
    end

    if (PNG_FRAMES > 0) begin : g_png
      video_png #(
          .NAME     ("soc"),
          .DIR      (PNG_DIR),
          .FRAMES   (PNG_FRAMES),
          .OVERSCAN (OVERSCAN)
      ) u_png (
          .en     (png_en),
          .clk    (~lcd_clk),
          .de     (lcd_de),
          .hs     (lcd_hs),
          .vs     (lcd_vs),
          .rgb    (lcd_rgb),
          .frames (png_frames)
      );
    end : g_png
  end : g_lcd_scan
  else if (PNG_FRAMES > 0) begin : g_hdmi_rx
    // the monitor at the pins: TMDS decoded, then PNG files; the video
    // check sees what it sees
    logic        rx_clk, rx_de, rx_hs, rx_vs, rx_locked;
    logic [23:0] rx_rgb;

    tmds_rx u_rx (
        .clk_p   (vid_p[0]),
        .dat_p   (vid_p[3:1]),
        .pix_clk (rx_clk),
        .de      (rx_de),
        .hs      (rx_hs),
        .vs      (rx_vs),
        .rgb     (rx_rgb),
        .locked  (rx_locked)
    );

    video_png #(
        .NAME     ("soc"),
        .DIR      (PNG_DIR),
        .FRAMES   (PNG_FRAMES),
        .OVERSCAN (OVERSCAN)
    ) u_png (
        .en     (png_en),
        .clk    (rx_clk),
        .de     (rx_de),
        .hs     (rx_hs),
        .vs     (rx_vs),
        .rgb    (rx_rgb),
        .frames (png_frames)
    );

    always @(posedge rx_clk) begin
      pixel(rx_de, ~rx_de & rx_vs, rx_rgb);
    end
  end : g_hdmi_rx
  else begin : g_hdmi_scan
    // the TMDS symbols into the serializers, decoded (DVI 1.0, 3.3.3)
    function automatic logic [7:0] tmds_dec(logic [9:0] s);
      logic [7:0] d = s[9] ? ~s[7:0] : s[7:0];
      logic [7:0] o;
      o[0] = d[0];
      for (int i = 1; i < 8; i++) begin
        o[i] = s[8] ? (d[i] ^ d[i-1]) : ~(d[i] ^ d[i-1]);
      end
      return o;
    endfunction

    function automatic bit is_ctl(logic [9:0] s);
      return s inside {10'h354, 10'h0ab, 10'h154, 10'h2ab};
    endfunction

    always @(posedge dut.u_video.clk_pix) begin
      logic [9:0] b, g, r;
      b = dut.u_video.g_hdmi.enc[0];
      g = dut.u_video.g_hdmi.enc[1];
      r = dut.u_video.g_hdmi.enc[2];
      pixel(!is_ctl(b), is_ctl(b) && (b == 10'h154 || b == 10'h2ab),
            {tmds_dec(r), tmds_dec(g), tmds_dec(b)});
    end
  end : g_hdmi_scan

  task automatic check_video();
    int          cols = (VIDEO_OUT != 0) ? 160 : 100;
    int          rows = (VIDEO_OUT != 0) ? 45 : 30;
    string       out = (VIDEO_OUT != 0) ? "HDMI" : "LCD";
    string       title = $sformatf("eduSOC video: %0dx%0d cells, %s", cols, rows, out);
    string       row6 = "A ball bounces along row 8:";
    logic [15:0] cells[7][40];  // {bg, fg, glyph} of the cells checked
    int          bad = 0;

    wait_for("video: done", 30);
    check_says({"video: ", title});
    // what the example drew: video.c
    for (int y = 0; y < 7; y++) begin
      for (int x = 0; x < 40; x++) begin
        cells[y][x] = {4'd1, 4'd15, 8'h00};  // blank, on blue
      end
    end
    for (int x = 0; x < title.len(); x++) begin
      cells[0][x] = {4'd1, 4'd15, 8'(title[x])};
    end
    for (int c = 0; c < 16; c++) begin
      cells[2][2+2*c] = {4'(c), 4'd15, 8'h20};
      cells[2][3+2*c] = {4'(c), 4'd15, 8'h20};
    end
    for (int g = 1; g < 16; g++) begin
      cells[4][1+2*g] = {4'd0, 4'd14, 8'(g)};
    end
    for (int x = 0; x < row6.len(); x++) begin
      cells[6][x] = {4'd1, 4'd11, 8'(row6[x])};
    end
    // the next frame, from its vertical sync on (vy is -1 from the sync to
    // the first line of the picture)
    capture = 0;
    wait (vy != -1);
    wait (vy == -1);
    capture = 1;
    png_en  = 1'b1;
    vlines  = 0;
    fork
      wait (vlines >= VH);
      #40ms;
    join_any
    disable fork;
    check(vlines >= VH, $sformatf("video: %0d lines seen", vlines));
    for (int y = 0; y < VH; y++) begin
      for (int x = 0; x < VW; x++) begin
        logic [15:0] c = cells[y/16][x/8];
        logic [ 7:0] row = FONT[c[7:0]*16+y%16];
        logic [23:0] want = as_out(PAL[row[7-x%8] ? c[11:8] : c[15:12]]);
        if (seen[y][x] !== want) begin
          if (bad < 5) begin
            $display("video: pixel (%0d,%0d) = %06h, want %06h", x, y, seen[y][x], want);
          end
          bad++;
        end
      end
    end
    check(bad == 0, $sformatf("video: %0d x %0d pixels as drawn, %0d wrong", VW, VH, bad));
    if (VIDEO_OUT != 0) begin
      check(dut.u_video.hpd_s[1] === 1'b1, "video: HDMI hot plug detect");
    end
    else begin
      check(lcd_bl === 1'b1, "video: the LCD backlight on");
    end
    if (PNG_FRAMES > 0) begin
      fork
        wait (png_frames >= PNG_FRAMES);
        #((PNG_FRAMES + 3) * 20ms);
      join_any
      disable fork;
      check(png_frames >= PNG_FRAMES, $sformatf("video: %0d frame(s) to PNG files", png_frames));
    end
  endtask

  //--------------------------------------------------------
  // tetris, tetris_rtos: a short game with the fixed seed (4.sw/examples/tetris_game.h)
  //--------------------------------------------------------
  // The pieces the fixed seed gives, and the moves for each, planned so that
  // piece 15 fills column 18: r rotate, w up, s down, then the drop. The
  // game starts on the rocker (RST); piece 1 is played on the gamepad (g
  // gives it the pins, g again takes them back), piece 4 on the rocker, the
  // rest on the console. HDMI, several times slower to simulate, plays
  // piece 1 on the console and stops after it falls. The checks read the screen from the
  // frame buffer: a block is known by its fill colour, the background of its
  // top left cell.
  localparam int T_N = 15;
  localparam string T_SPAWN[T_N+1] = '{
      "O R y6", "O L y11", "S L y18", "J L y7", "O L y2", "S L y17", "J R y14", "I R y3",
      "S L y12", "Z L y2", "S L y3", "S L y15", "I R y18", "L L y3", "Z L y18", "T L y16"};
  localparam string T_MOVES[T_N] = '{
      "rw", "wwwwwwwwwww", "rwwwwwwwwwwwwwww", "rs", "ssssssss", "rwwwwwwwwwwww", "", "", "rs",
      "rssssssssssssssssss", "rssssssssssss", "rss", "", "rrrsss", "rs"};
  // the screen's layout (tetris_game.h, tetris_init): cells a row, a block's cells, the
  // field's first cell and first row shown
  localparam int T_COLS = (VIDEO_OUT != 0) ? 160 : 100;
  localparam int T_BW = (VIDEO_OUT != 0) ? 4 : 2, T_BH = (VIDEO_OUT != 0) ? 2 : 1;
  localparam int T_COL0 = (VIDEO_OUT != 0) ? 0 : 10, T_ROW0 = (VIDEO_OUT != 0) ? 1 : 2;
  localparam int T_YTOP = (VIDEO_OUT != 0) ? 1 : 0;
  localparam int T_STATUS_N = 46;  // the status line: its text, 3 hearts, the next piece

  // the cells' colour bytes ({background, foreground}) and glyphs, as the
  // fabric writes them into the frame buffer. A copy, not a look into the video
  // RAM: a hierarchical read of that RAM makes the whole bench several
  // times slower in Verilator
  logic [7:0] t_colours[8192], t_glyphs[8192];

  always @(posedge dut.bus_video.clk) begin
    if (dut.bus_video.vld === 1'b1 && dut.bus_video.addr[16] === 1'b0) begin
      if (dut.bus_video.we[1] === 1'b1) begin
        t_colours[dut.bus_video.addr[14:2]] <= dut.bus_video.wdat[15:8];
      end
      if (dut.bus_video.we[0] === 1'b1) begin
        t_glyphs[dut.bus_video.addr[14:2]] <= dut.bus_video.wdat[7:0];
      end
    end
  end

  // block (x, y) of the field on the screen: its ID (0 empty, 1-7 the
  // pieces, 9 the wall, 15 a flashing column); -1 for another colour
  function automatic int block_at(input int x, input int y);
    int         i = (T_ROW0 + (y - T_YTOP) * T_BH) * T_COLS + T_COL0 + x * T_BW;
    logic [3:0] bg = t_colours[i][7:4];
    unique case (bg)
      4'd0:  return 0;  // black
      4'd10: return 1;  // light green: I
      4'd9:  return 2;  // light blue: T
      4'd12: return 3;  // light red: O
      4'd14: return 4;  // yellow: Z
      4'd5:  return 5;  // magenta: S
      4'd13: return 6;  // light magenta: L
      4'd6:  return 7;  // brown: J
      4'd7:  return 9;  // light grey: the wall
      4'd15: return 15;  // white: a full column
      default: return -1;
    endcase
  endfunction

  // the blocks of the pieces in the field (rows 1-22, not the wall)
  function automatic int t_blocks();
    int n = 0;
    for (int y = 1; y <= 22; y++) begin
      for (int x = 0; x < 40; x++) begin
        int b = block_at(x, y);
        if (x != 19 && x != 20 && b >= 1 && b <= 7) begin
          n++;
        end
      end
    end
    return n;
  endfunction

  // the middle wall, whole
  function automatic bit t_wall_ok();
    for (int y = 1; y <= 22; y++) begin
      if (block_at(19, y) != 9 || block_at(20, y) != 9) begin
        return 1'b0;
      end
    end
    return 1'b1;
  endfunction

  // the columns that hold blocks of the right half (21-39): the outermost
  function automatic int t_right_edge();
    for (int x = 39; x >= 21; x--) begin
      for (int y = 1; y <= 22; y++) begin
        int b = block_at(x, y);
        if (b >= 1 && b <= 7) begin
          return x;
        end
      end
    end
    return -1;
  endfunction

  // the status line (row 0), from the field's first cell: its text, a heart
  // as "*" (VIDEO_HEART, 0x0d) when lit (light red), "-" when lost (dark grey)
  function automatic string t_status(input int n);
    string s = "";
    for (int c = T_COL0; c < T_COL0 + n; c++) begin
      if (t_glyphs[c] == 8'h0d) begin
        s = {s, t_colours[c][3:0] == 4'd12 ? "*" : t_colours[c][3:0] == 4'd8 ? "-" : "?"};
      end
      else if (t_glyphs[c] >= 8'h20 && t_glyphs[c] < 8'h7f) begin
        s = {s, string'(t_glyphs[c])};
      end
      else begin
        s = {s, "#"};  // one of the program's own glyphs (the next piece)
      end
    end
    return s;
  endfunction

  // the field as the screen shows it, rows 0-23 (HDMI: 1-22), to the log, a
  // character a block: . empty, the piece's letter, = the wall, # a full
  // column (lab 8 draws it: 1.labs/08.TetriSaraj-Bare/2.sim/draw-sim.py)
  task automatic t_field_log(input string tag);
    string ids = ".ITOZSLJ?=?????#";
    for (int y = T_YTOP; y <= (T_YTOP != 0 ? 22 : 23); y++) begin
      string s = "";
      for (int x = 0; x < 40; x++) begin
        int b = block_at(x, y);
        s = {s, b < 0 ? "?" : string'(ids[b])};
      end
      $display("tetris: field %s %2d %s", tag, y, s);
    end
  endtask

  // n frames: each has drawn in its blanking (csr.video.frame counts)
  task automatic t_frames(input int n);
    int f0 = dut.u_video.frame_cnt;
    wait (dut.u_video.frame_cnt >= f0 + n);
  endtask

  // the next frame of the screen to a PNG file: the monitor on from one
  // vertical blank to the next. It writes a frame out when the next one
  // starts, so it stays on after the last one until then. The first time,
  // it first sees a bit of a picture: it learns the sync polarities there
  bit t_png_seen = 1'b0;

  task automatic t_png(input bit last);
    if (PNG_FRAMES == 0) begin
      return;
    end
    if (!t_png_seen) begin
      t_frames(1);
      #4ms;
      png_en = 1'b1;
      #1ms;
      png_en     = 1'b0;
      t_png_seen = 1'b1;
    end
    t_frames(1);
    png_en = 1'b1;
    t_frames(1);
    if (last) begin
      fork
        wait (png_frames >= PNG_FRAMES);
        #40ms;
      join_any
      disable fork;
    end
    png_en = 1'b0;
  endtask

  task automatic t_keys(input string s);
    for (int i = 0; i < s.len(); i++) begin
      send(s[i]);
    end
  endtask

  // a gamepad button (DS2 bit), held then released: each into the next
  // frame and 5 ms on: the pad is polled every 4 ms in a frame's first 13 ms
  task automatic t_pad(input logic [15:0] b);
    u_pad.buttons = ~b;
    t_frames(1);
    #5ms;
    u_pad.buttons = '1;
    t_frames(1);
    #5ms;
  endtask

  // the board's buttons: S1 the volume down, S2 up
  task automatic t_btn(input logic [1:0] b);
    btn = b;
    #1ms;
    btn = '0;
    #1ms;
  endtask

  // a rocker key (rk's bit), pressed then released: 2 ms each, more than
  // tetris_rtos's 1 ms input tick
  localparam int K_UP = 0, K_DOWN = 1, K_LEFT = 2, K_RIGHT = 3, K_MID = 4, K_SET = 5, K_RST = 6;

  task automatic t_rk(input int k);
    rk[k] = 1'b1;
    #2ms;
    rk[k] = 1'b0;
    #2ms;
  endtask

  task automatic check_tetris();
    string cfg = (VIDEO_OUT != 0) ? "160x45 cells, HDMI, blocks of 4x2 cells" :
                                    "100x30 cells, LCD, blocks of 2x1 cells";
    bit    lcd = (VIDEO_OUT == 0);
    int    xr, amp0, loud, mixed, over, n, peak;
    string s;

    wait_for("tetris: press RST", 30);
    check_says({"tetris: TetriSaraj, ", cfg});
    t_frames(2);
    // the title: TETRI in blue, SARAJ in orange, START in green
    check(block_at(0, 4) == 2 && block_at(21, 4) == 7 && block_at(11, 13) == 1 &&
          block_at(3, 4) == 0, "tetris: the title on the screen");
    t_png(1'b0);
    if (TETRIS_SHORT) begin
      return;  // the start only: the title (JanusHDL, lab 8)
    end

    // a game with the fixed seed, started on the rocker: its pins from the
    // reset on (on the console with HDMI)
    t_keys("0");
    wait_for("fixed seed", 5);
    if (lcd) begin
      t_rk(K_RST);
    end
    else begin
      send(8'h0d);  // Enter
    end
    wait_for(T_SPAWN[0], 30);
    check_says("tetris: game 1, seed 2026edb5");
    check_says("tetris: music: Ja posetah sefteli sokakom (Moja je seftelija bolja)");

    // piece 1, from the right: moved, then 5 steps toward the wall, then the drop
    check_says({"piece 1: ", T_SPAWN[0]});
    if (lcd) begin
      t_keys("g");  // the pins to the gamepad
      wait_for("tetris: gamepad on, pins 17-20", 10);
      check_says("tetris: gamepad on, pins 17-20");
    end
    t_frames(2);
    t_field_log("entry1");
    for (int i = 0; i < T_MOVES[0].len(); i++) begin
      if (lcd) begin
        t_pad(T_MOVES[0][i] == "r" ? 16'h4000 : 16'h0010);  // CROSS, UP
      end
      else begin
        send(T_MOVES[0][i]);
      end
    end
    t_frames(2);
    xr = t_right_edge();
    t_keys("aaaaa");
    t_frames(2);
    check(xr == 38 && t_right_edge() == 33 && t_blocks() == 4,
          $sformatf("tetris: piece 1 falls 5 steps: its edge at column %0d, then %0d", xr,
                    t_right_edge()));
    t_field_log("piece1");
    s = t_status(T_STATUS_N);
    check(s == " SCORE 000000  LINES 000  LIVES ***  NEXT ####",
          {"tetris: the status line: \"", s, "\" (* a heart, # the next piece)"});
    if (!lcd) begin
      // HDMI, several times slower to simulate: the layout is checked; the
      // rest of the game runs on the LCD build
      t_png(1'b1);
      if (PNG_FRAMES > 0) begin
        check(png_frames >= 2, $sformatf("tetris: %0d frame(s) to PNG files", png_frames));
      end
      return;
    end
    t_pad(16'h8000);  // SQUARE: the drop

    // the pins back to the rocker; piece 4 on it, the rest on the console
    wait_for({"piece 2: ", T_SPAWN[1]}, 30);
    t_keys("g");
    wait_for("tetris: gamepad off: the rocker", 10);
    check_says("tetris: gamepad off: the rocker");
    for (int k = 1; k < T_N; k++) begin
      wait_for($sformatf("piece %0d: %s", k + 1, T_SPAWN[k]), 30);
      check_says($sformatf("piece %0d: %s", k + 1, T_SPAWN[k]));
      if (k == 1) begin
        t_frames(2);
        t_field_log("entry2");
      end
      if (k == T_N - 1) begin
        // the pieces stack: 14 of them and piece 15, 4 blocks each, none cleared
        t_frames(2);
        check(t_blocks() == 4 * T_N && t_wall_ok(),
              $sformatf("tetris: %0d pieces stacked, piece %0d entered: %0d blocks (%0d)", T_N - 1,
                        T_N, t_blocks(), 4 * T_N));
        t_field_log("stacked");
        amp0 = u_amp.left.size();
      end
      if (k == 3) begin
        // MID rotates, DWN moves, RHT a step toward the wall, SET drops
        for (int i = 0; i < T_MOVES[k].len(); i++) begin
          t_rk(T_MOVES[k][i] == "r" ? K_MID : T_MOVES[k][i] == "w" ? K_UP : K_DOWN);
        end
        t_rk(K_RIGHT);
        t_rk(K_SET);
      end
      else begin
        t_keys({T_MOVES[k], " "});
      end
    end

    // piece 15 fills column 18: it flashes, then clears; 15 pieces + 2 x 20
    wait_for($sformatf("lines 1: score %0d", T_N + 40), 30);
    check_says($sformatf("lines 1: score %0d", T_N + 40));
    // the column flashes for 6 frames: white, all 22 blocks of it
    t_frames(2);
    t_field_log("flash");
    n = 0;  // column 18, counted from 1: x = 17
    for (int y = 1; y <= 22; y++) begin
      n += (block_at(17, y) == 15);
    end
    check(n == 22, $sformatf("tetris: column 18 full, it flashes: %0d of 22 blocks white", n));
    wait_for($sformatf("piece %0d: %s", T_N + 1, T_SPAWN[T_N]), 200);
    check_says($sformatf("piece %0d: %s", T_N + 1, T_SPAWN[T_N]));
    // 15 pieces less the 22 blocks of the column, and piece 16
    t_frames(2);
    check(t_blocks() == 4 * T_N - 22 + 4 && t_wall_ok(),
          $sformatf("tetris: the column cleared: %0d blocks (%0d)", t_blocks(), 4 * T_N - 22 + 4));
    s = "";
    for (int x = 0; x < 19; x++) begin
      s = {s, $sformatf("%0d", block_at(x, 1) < 0 ? 8 : block_at(x, 1) % 10)};
    end
    check(s == "0000000000000000003", {"tetris: row 1 after the clear: ", s});
    t_field_log("cleared");
    s = t_status(T_STATUS_N);
    check(s == " SCORE 000055  LINES 001  LIVES ***  NEXT ####",
          {"tetris: the status line: \"", s, "\""});
    check(!has(all, "game over"), "tetris: no life lost");
    t_png(1'b1);

    // the line's sound: the amplifier got the notes. An effect is +-3000,
    // the music added to it at most +-1200: above 1500 is an effect's
    // sample, and the music moves it off +-3000, never past 4200
    loud  = 0;
    mixed = 0;
    over  = 0;
    for (int i = amp0; i < u_amp.left.size(); i++) begin
      if (u_amp.left[i] > 1500 || u_amp.left[i] < -1500) begin
        loud++;
        if (u_amp.left[i] != 3000 && u_amp.left[i] != -3000) begin
          mixed++;
        end
        if (u_amp.left[i] > 4200 || u_amp.left[i] < -4200) begin
          over++;
        end
      end
    end
    check(loud > 3000, $sformatf("tetris: %0d samples of sound since piece 15", loud));
    check(mixed > loud / 2 && over == 0,
          $sformatf("tetris: the music under it: %0d of them mixed, %0d over 4200", mixed, over));

    // S2: the volume a step up, x 1.456. Piece 16 dropped, its click at
    // +-4371, the music at most +-1748: over 4200, never over 6119
    t_btn(2'b10);
    wait_for("tetris: volume 6 of 8", 5);
    check_says("tetris: volume 6 of 8");
    amp0 = u_amp.left.size();
    t_keys(" ");
    wait_for("piece 17:", 30);
    #20ms;
    peak = 0;
    for (int i = amp0; i < u_amp.left.size(); i++) begin
      n    = (u_amp.left[i] < 0) ? -u_amp.left[i] : u_amp.left[i];
      peak = (n > peak) ? n : peak;
    end
    check(peak > 4200 && peak <= 6119,
          $sformatf("tetris: the volume up a step: the click's peak %0d (4371 to 6119)", peak));

    // RST on the rocker pauses the game
    t_rk(K_RST);
    t_frames(2);
    s = t_status(T_STATUS_N + 8);
    check(s.substr(T_STATUS_N, T_STATUS_N + 7) == "  PAUSED", {"tetris: RST pauses: \"", s, "\""});
    if (PNG_FRAMES > 0) begin
      check(png_frames >= 2, $sformatf("tetris: %0d frame(s) to PNG files", png_frames));
    end
  endtask

  //--------------------------------------------------------
  // fcapz: the PC's debugger at the JTAG pins (FCAPZ = 1)
  //--------------------------------------------------------
  // The host's side of fCAPZ, as its Python package does it: the GW_JTAG
  // TAP, its user chain ER1 (IR 0x42), a 49-bit register scan (fCAPZ's
  // jtag_reg_iface_gowin): {write, addr[15:0], data[31:0]}, LSB first. A
  // read scan sets the address; the next scan brings its data. The ELA's
  // registers from 0x0000, the EIO's from 0x8000. The probe map:
  // 6.build/eduSOC.fcapz.prob. TCK: 2.5 MHz (fCAPZ's Gowin TAP needs its
  // clock, clk_dbg at 27 MHz, at 10 x TCK or more)
  localparam realtime TCK_HALF = 200ns;
  // the samples before and after the trigger: capture 1 looks back far
  // enough to see S1 rise (the firmware prints "[S1]" before it lights LED1:
  // about 370 samples), capture 2 a little each way
  localparam int ELA_PRE1 = 480, ELA_POST1 = 16, ELA_PRE2 = 16, ELA_POST2 = 16;
  localparam logic [15:0] ELA_CTRL = 16'h0004, ELA_STATUS = 16'h0008, ELA_SAMPLE_W = 16'h000C,
                          ELA_DEPTH = 16'h0010, ELA_PRETRIG = 16'h0014, ELA_POSTTRIG = 16'h0018,
                          ELA_CAPTURE_LEN = 16'h001C, ELA_TRIG_MODE = 16'h0020,
                          ELA_TRIG_VALUE = 16'h0024, ELA_TRIG_MASK = 16'h0028,
                          ELA_DATA = 16'h0100, EIO = 16'h8000;
  // the probe bits (eduSOC.fcapz.prob)
  localparam int P_HALT = 15, P_HALTED = 16, P_DMEM_VLD = 17, P_BUS_VLD = 18, P_WRITE = 20,
                 P_LED1 = 23, P_S1 = 24;
  int ela_pre, ela_post;  // the window of the capture armed last

  // one TCK: TMS and TDI change while TCK is low, TDO is read before it rises
  task automatic tck(input logic tms, input logic tdi, output logic tdo);
    jtag_tms = tms;
    jtag_tdi = tdi;
    #(TCK_HALF);
    tdo      = jtag_tdo;
    jtag_tck = 1'b1;
    #(TCK_HALF);
    jtag_tck = 1'b0;
  endtask

  // from Run-Test/Idle through a scan of the IR (ir) or a DR, n bits, back
  // to Run-Test/Idle, and two clocks there
  task automatic scan(input bit ir, input int n, input logic [63:0] din,
                      output logic [63:0] dout);
    logic d;
    dout = '0;
    tck(1'b1, 1'b0, d);  // Select-DR-Scan
    if (ir) begin
      tck(1'b1, 1'b0, d);  // Select-IR-Scan
    end
    tck(1'b0, 1'b0, d);  // Capture
    tck(1'b0, 1'b0, d);  // Shift
    for (int i = 0; i < n; i++) begin
      tck(i == n - 1, din[i], d);  // the last bit leaves for Exit1
      dout[i] = d;
    end
    tck(1'b1, 1'b0, d);  // Update
    tck(1'b0, 1'b0, d);  // Run-Test/Idle
    tck(1'b0, 1'b0, d);
  endtask

  // a register scan of fCAPZ's chain; returns what the scan before asked for
  task automatic reg_scan(input logic [15:0] addr, input logic [31:0] data, input bit wr,
                          output logic [31:0] rd);
    logic [63:0] o;
    scan(1'b0, 49, {15'b0, wr, addr, data}, o);
    rd = o[31:0];
  endtask

  task automatic fc_write(input logic [15:0] addr, input logic [31:0] data);
    logic [31:0] NC_rd;
    reg_scan(addr, data, 1'b1, NC_rd);
  endtask

  task automatic fc_read(input logic [15:0] addr, output logic [31:0] data);
    reg_scan(addr, '0, 1'b0, data);
    reg_scan(addr, '0, 1'b0, data);
  endtask

  // the capture, n samples of 64 bits from the DATA window, oldest first; the
  // reads overlap (each scan brings the word the scan before asked for)
  task automatic ela_samples(input int n, output logic [63:0] s[]);
    logic [31:0] w;
    s = new[n];
    reg_scan(ELA_DATA, '0, 1'b0, w);
    for (int i = 0; i < 2 * n; i++) begin
      reg_scan(16'(ELA_DATA + 4 * (i + 1)), '0, 1'b0, w);
      s[i/2][(i%2)*32+:32] = w;
    end
  endtask

  // arm the ELA: trigger when the probe bit is 1 (a value match on it); pre
  // and post samples kept before and after it
  task automatic ela_arm(input int bit_i, input int pre, input int post);
    logic [31:0] st;
    ela_pre  = pre;
    ela_post = post;
    fc_write(ELA_CTRL, 32'h2);  // reset
    fc_write(ELA_PRETRIG, pre);
    fc_write(ELA_POSTTRIG, post);
    fc_write(ELA_TRIG_MODE, 32'h1);  // value match
    fc_write(ELA_TRIG_VALUE, 32'(1) << bit_i);
    fc_write(ELA_TRIG_MASK, 32'(1) << bit_i);
    fc_write(ELA_CTRL, 32'h1);  // arm
    fc_read(ELA_STATUS, st);
    check(st[0] == 1'b1, $sformatf("fcapz: ELA armed, trigger on probe bit %0d", bit_i));
  endtask

  // wait for the capture, read it back
  int n_capture = 0;

  task automatic ela_capture(output logic [63:0] s[]);
    logic [31:0] st, len;
    st = '0;
    for (int i = 0; i < 100 && st[2] == 1'b0; i++) begin
      fc_read(ELA_STATUS, st);
    end
    fc_read(ELA_CAPTURE_LEN, len);
    check(st[2:1] == 2'b11 && len == ela_pre + ela_post + 1,
          $sformatf("fcapz: ELA triggered and done, %0d samples", len));
    ela_samples(ela_pre + ela_post + 1, s);
    // the samples to the log, as the PC reads them (lab 5 draws them):
    // their number from the trigger (0), each 64 bits
    n_capture++;
    foreach (s[i]) begin
      $display("fcapz: capture %0d sample %0d %016h", n_capture, i - ela_pre, s[i]);
    end
  endtask

  task automatic check_fcapz();
    logic [63:0] o, s[];
    logic [31:0] d;
    bit ok;
    int n, n_uart, r_s1;
    string chars;

    if (!FCAPZ) begin
      check(0, "fcapz: the bench was built without FCAPZ");
      return;
    end
    if (FCAPZ_SHORT) begin
      #200us;  // the CPU boots main.c: it printed its first byte at 173 us
    end
    else begin
      wait (has(text, "echoes.\015\n"));
      check(has(text, "SDRAM: pass"), "main.c is up");
    end

    // the TAP: IDCODE after Test-Logic-Reset, then ER1, fCAPZ's chain
    for (int i = 0; i < 5; i++) begin
      tck(1'b1, 1'b0, o[0]);
    end
    tck(1'b0, 1'b0, o[0]);
    scan(1'b0, 32, '0, o);
    check(o[31:0] == 32'h0000_081B, $sformatf("fcapz: JTAG IDCODE %08h (GW2AR-18)", o[31:0]));
    scan(1'b1, 8, 64'h42, o);
    check(o[1:0] == 2'b01, "fcapz: IR scan, ER1");
    // fCAPZ's Gowin TAP has flags no reset sets: the first scan does
    fc_read(16'h0000, d);

    // what the cores are
    fc_read(16'h0000, d);
    check(d == 32'h0005_4C41, $sformatf("fcapz: ELA version %08h (0.5, LA)", d));
    fc_read(ELA_SAMPLE_W, d);
    ok = (d == 64);
    fc_read(ELA_DEPTH, d);
    check(ok && d == 2048, $sformatf("fcapz: ELA 64 bits x %0d samples", d));
    fc_read(EIO, d);
    check(d == 32'h0005_494F, $sformatf("fcapz: EIO version %08h (0.5, IO)", d));
    fc_read(EIO + 16'h0004, d);
    ok = (d == 5);
    fc_read(EIO + 16'h0008, d);
    check(ok && d == 3, "fcapz: EIO 5 inputs, 3 outputs");
    fc_read(EIO + 16'h0010, d);
    check(d[0] == 1'b0, $sformatf("fcapz: EIO inputs %05b, the CPU runs", d[4:0]));

    // 2. only (FCAPZ_SHORT): each sample read back takes 4 scans, 88 us
    if (FCAPZ_SHORT) begin
      check_fcapz_halt(12, 4);
      return;
    end

    // 1. S1 pressed through the EIO: the firmware prints "[S1]" and lights
    // LED1. Trigger on LED1; before it, in this order: S1 rises (debounced),
    // the CPU stores [, S, 1, ] to the UART (0x2000_0104), then LED1's bit to
    // the LED register (0x2000_0200), then LED1. A store starts at the first
    // sample with bus_vld and write
    text = "";
    ela_arm(P_LED1, ELA_PRE1, ELA_POST1);
    fc_write(EIO + 16'h0100, 32'b010);
    ela_capture(s);
    check(s[ela_pre][P_LED1] == 1'b1 && s[ela_pre-1][P_LED1] == 1'b0,
          "fcapz: the trigger sample is LED1's rise");
    r_s1 = -1;
    for (int i = 1; i < ela_pre; i++) begin
      if (s[i][P_S1] && !s[i-1][P_S1]) begin
        r_s1 = i;
      end
    end
    check(r_s1 > 0 && s[ela_pre][P_S1], $sformatf(
          "fcapz: 1. S1 rises, %0d samples before the trigger, and stays", ela_pre - r_s1));
    chars = "";
    n_uart = -1;
    n = -1;
    for (int i = (r_s1 > 0 ? r_s1 : 0); i < ela_pre; i++) begin
      if (s[i][P_BUS_VLD] && s[i][P_WRITE] && !(s[i-1][P_BUS_VLD] && s[i-1][P_WRITE])) begin
        if (s[i][47:32] == 16'h2104 && n < 0) begin
          chars  = {chars, string'(s[i][55:48])};
          n_uart = i;
        end
        else if (s[i][47:32] == 16'h2200 && s[i][49]) begin
          n = i;
        end
      end
    end
    check(chars == "[S1]" && n_uart < n, $sformatf(
          "fcapz: 2. then the CPU stores \"%s\" to the UART, %0d samples before", chars,
          ela_pre - n_uart));
    check(n > n_uart, $sformatf(
          "fcapz: 3. then the store to 0x2000_0200 with LED1, %0d samples before; 4. LED1",
          ela_pre - n));
    ok = 1'b0;
    for (int i = 1; i <= ela_pre + ela_post; i++) begin
      ok |= (s[i][14:0] != s[0][14:0]);
    end
    check(ok, "fcapz: the pc moves, the CPU runs");
    fc_read(EIO + 16'h0010, d);
    check(d[3] == 1'b1 && d[2] == 1'b1, $sformatf("fcapz: EIO inputs %05b: S1, LED1", d[4:0]));
    fc_write(EIO + 16'h0100, 32'b000);
    wait_for("[S1]", 1);
    check(has(text, "[S1]"), "fcapz: the firmware saw S1");

    check_fcapz_halt(ELA_PRE2, ELA_POST2);
    text = "";
    send("x");
    #(BIT * 20);
    check(text == "", "fcapz: no echo while halted");
    fc_write(EIO + 16'h0100, 32'b000);
    fc_read(EIO + 16'h0010, d);
    check(d[0] == 1'b0, "fcapz: released, EIO reads running");
    #(BIT * 20);
    check(text == "x", $sformatf("fcapz: the echo after the release: \"%s\"", text));
  endtask

  // 2. halt through the EIO: trigger on halted. Before it the request, after
  // it the CPU stopped: the pc holds, no load or store. It stays halted
  task automatic check_fcapz_halt(input int pre, input int post);
    logic [63:0] s[];
    logic [31:0] d;
    bit ok;
    int r_halt;

    ela_arm(P_HALTED, pre, post);
    fc_write(EIO + 16'h0100, 32'b001);
    ela_capture(s);
    // halt first (or in the same sample, when the CPU is between two
    // instructions), then halted; halted never without halt
    r_halt = -1;
    ok   = s[ela_pre][P_HALTED] && !s[ela_pre-1][P_HALTED];
    for (int i = 0; i <= ela_pre + ela_post; i++) begin
      ok &= !s[i][P_HALTED] || s[i][P_HALT];
      if (r_halt < 0 && s[i][P_HALT]) begin
        r_halt = i;
      end
    end
    check(ok && r_halt >= 0 && r_halt <= ela_pre, $sformatf(
          "fcapz: halt, then halted %0d sample(s) later", ela_pre - r_halt));
    ok = 1'b1;
    for (int i = ela_pre; i <= ela_pre + ela_post; i++) begin
      ok &= s[i][P_HALTED] && s[i][14:0] == s[ela_pre][14:0] && !s[i][P_BUS_VLD]
            && !s[i][P_DMEM_VLD];
    end
    check(ok, $sformatf("fcapz: stopped at pc %04h, no access", s[ela_pre][14:0]));
    fc_read(EIO + 16'h0010, d);
    check(d[0] == 1'b1, "fcapz: EIO reads halted");
  endtask

  //--------------------------------------------------------
  // the test
  //--------------------------------------------------------
  initial begin
    load_edid();
    #2ns;
    unique case (app)
      "main":    check_main();
      "edid":    check_edid();
      "flash":   check_flash();
      "rainbow": check_rainbow();
      "gamepad": check_gamepad();
      "melody":  check_melody();
      "beeps":   check_beeps();
      "sid":     check_sid();
      "organ":   check_organ();
      "synth_clocks": check_synth_clocks();
      "rules":   check_rules();
      "markov":  check_markov();
      "composer", "composer_aot": check_composer();
      "voice", "voice_aot":       check_voice();
      "sdcard":  check_sdcard();
      "hspi":    check_hspi();
      "video":   check_video();
      "rtc":     check_rtc();
      "irq":     check_irq();
      "freertos":    check_freertos();
      "freertos_full": check_freertos_full();
      "tetris", "tetris_rtos": check_tetris();
      "fcapz":   check_fcapz();
      default:   check(0, {"no checks for APP=", app});
    endcase
    if (rk_fights > 0) begin
      check(0, $sformatf("the gamepad port drove a pressed rocker key, %0d clocks", rk_fights));
    end
    if (PLUS_ICACHE) begin
      $display("icache: %0d fetches, %0d from the SDRAM, %0d line fills (%0d clocks), %0d clocks waited",
               ic_fetches, ic_sdram, ic_fills, ic_fill_clocks, ic_waits);
    end
    $display("%s: tb_soc APP=%s, %0d check(s) failed", fails == 0 ? "PASS" : "FAIL", app, fails);
    $finish;
  end

  // PLUS_ICACHE: the fetches the core took, and what the cache cost them.
  // +ICACHE_TRACE=<file>: the address of each fetch from the SDRAM, in hex
  // (CPU123 lab 18's sweep). SOC_CPU_MODEL: VProc or FemtoRV, no fetch to count
`ifndef SOC_CPU_MODEL
  if (PLUS_ICACHE) begin : g_icache_count
    int ft = 0;
    initial begin
      string f;
      if ($value$plusargs("ICACHE_TRACE=%s", f)) begin
        ft = $fopen(f, "w");
      end
    end
    always @(posedge dut.u_cpu.bus.clk) begin
      if (dut.u_cpu.g_icache.fetch_take) begin  // once, not in each clock a store holds it
        ic_fetches++;
        ic_sdram += int'(dut.u_cpu.g_icache.fetch_sdram);
        if ((ft != 0) && dut.u_cpu.g_icache.fetch_sdram) begin
          $fdisplay(ft, "%h", {dut.u_cpu.g_icache.u_icache.q_word, 2'b00});
        end
      end
      ic_fill_clocks += int'(dut.u_cpu.g_icache.u_icache.state == dut.u_cpu.g_icache.u_icache.FILL);
      ic_waits += int'(dut.u_cpu.fetch_vld & ~dut.u_cpu.fetch_rdy);
      ic_fills += int'(dut.u_cpu.g_icache.u_icache.miss);
    end
  end : g_icache_count
`endif

  initial begin
    #(TIMEOUT_US * 1us);
    $display("FAIL: tb_soc APP=%s, timeout after %0d us; the console so far:\n%s", app, TIMEOUT_US,
             all);
    $finish;
  end

endmodule : tb_soc

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
