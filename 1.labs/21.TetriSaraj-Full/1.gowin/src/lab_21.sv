// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 21: TetriSaraj's chip, on the Tang Nano 20K, HDMI. eduSOC with lab
//   19's Sound Blaster (its part 8, lab_21) and:
//
//     page_split     the CPU's bus by page: 5 the card, 6 the sprites, 7
//                    the sequencer
//     song_seq       plays a song from the SDRAM on the OPL3
//     opl_share      the CPU and the sequencer on the card's one bus
//     sprite_engine  lab 20's 32 sprites over the tiles, on the pixel clock
//     spr_bridge     the CPU's bus to that clock
//     sdram_arb      twice: the song's reads and the DMA's, then the
//                    fabric's
//
//   I2S at BCLK_HALF 34: 49632 Hz, one frame per OPL3 sample (2176
//   clocks). No fCAPZ, no LCD: the sprites need HDMI's line.
//==========================================================================

module lab_21
  import soc_pkg::*;
  import csr_pkg::*;
  import video_pkg::*;
  import hdmi_pkg::*;
  import spr_pkg::*;
#(
    parameter int KEY_SAMPLE_US = 5000,  // gpio, gamepad_port: between two key samples
    parameter int UART_TIMEOUT_LOG2 = 21,  // uart: the bus-master timeout, 2**N us
    parameter int I2C_KHZ = 100,  // i2c_master: 100 or 400 kHz
    parameter bit SD_BUS = 1'b0,  // sd_card: 0 SPI mode, 1 the SD bus
    parameter int SPR_LINE = 24,  // sprite_engine: sprites on one line
    parameter bit PLUS_RTOS = PLUS_RTOS_BUILD,  // 1: traps, interrupts, mtimer (FreeRTOS)
    parameter int BCLK_HALF = 34,  // i2s_audio: 49632 Hz, an OPL3 sample a frame
    parameter int SAMPLE_CLKS = 544,  // sb_card: the OPL3's steps a sample
    parameter int RESET_US = 20  // sb_card: the DSP's reset to aa
) (
    input  logic        clk_27,         // 27 MHz oscillator

    input  logic [1:0]  btn,            // S2, S1: high while pressed
    output logic [1:0]  led_n,          // LED1, LED0: low lights

    input  logic        uart_rx,        // from the BL616 USB-UART
    output logic        uart_tx,        // to the BL616 USB-UART

    inout  wire         edid_scl,       // HDMI DDC (I2C), open drain
    inout  wire         edid_sda,

    output logic        flash_sck,      // the SPI flash (MSPI pins)
    output logic        flash_cs_n,
    output logic        flash_mosi,
    input  logic        flash_miso,

    output logic        sd_clk,         // microSD
    inout  wire         sd_cmd,
    inout  wire  [3:0]  sd_dat,

    output logic        ws2812,         // the RGB LED's DIN

    output logic        i2s_bclk,       // the MAX98357A amplifier
    output logic        i2s_lrck,
    output logic        i2s_din,
    output logic        pa_en,

    inout  wire         pad_clk,        // DS2 gamepad, or the rocker's MID, SET, RST
    inout  wire         pad_att_n,      // (on LED2-LED5's pins): gamepad_port
    inout  wire         pad_cmd,
    input  logic        pad_dat,
    input  logic [3:0]  rocker_n,       // the rocker's RHT, LET, DWN, UP: low pressed

    input  logic        hspi_sclk,      // the BL616 link
    input  logic        hspi_csn,
    input  logic        hspi_dir,
    inout  wire         hspi_dat,

    output logic [3:0]  vid_p,          // HDMI pairs, or LCD bits (video.sv)
    output logic [3:0]  vid_n,
    output logic [1:0]  lcd_r_lo,       // the LCD: R4, R3
    output logic        lcd_g7,
    output logic [4:0]  lcd_b,          // B7 to B3
    output logic        lcd_de,
    output logic        lcd_clk,
    output logic        lcd_bl,
    inout  wire         lcd_hs,         // HDMI: CEC
    inout  wire         lcd_vs,         // HDMI: hot plug detect

    output logic        O_sdram_clk,
    output logic        O_sdram_cke,
    output logic        O_sdram_cs_n,
    output logic        O_sdram_ras_n,
    output logic        O_sdram_cas_n,
    output logic        O_sdram_wen_n,
    output logic [ 1:0] O_sdram_ba,
    output logic [10:0] O_sdram_addr,
    output logic [ 3:0] O_sdram_dqm,
    inout  wire  [31:0] IO_sdram_dq
);

  //--------------------------------------------------------
  // clock, reset, time base
  //--------------------------------------------------------
  logic clk, srst_n, strobe_54, tick_1us;

  clk_rst_gen u_clk_rst_gen (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .clk_108   (clk),
      .srst_n    (srst_n),
      .strobe_54 (strobe_54),
      .tick_1us  (tick_1us)
  );

  //--------------------------------------------------------
  // the buses
  //--------------------------------------------------------
  soc_if bus_cpu (  // the CPU, to the fabric
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_uart (  // the UART bus master, to the fabric
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_dmem_cpu (  // DMEM port A: the CPU, direct
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_dmem (  // DMEM port B: the fabric
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_csr (
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_video (
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_sdram (  // the fabric's, to the arbiter
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_cpu_fab (  // the CPU's, but pages 5 to 7, to the fabric
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_io (  // page 5: the I/O ports
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_card (  // ... and the sequencer's writes, to the card
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_spr (  // page 6: the sprites
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_seq (  // page 7: the sequencer
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_song (  // the sequencer's reads
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_dev (  // the sequencer's and the DMA's, to the arbiter
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_dma (  // the DMA's reads, to the arbiter
      .arst_n (srst_n),
      .clk    (clk)
  );
  soc_if bus_mem (  // the arbiter's, to the SDRAM
      .arst_n (srst_n),
      .clk    (clk)
  );

  csr__out_t from_csr;
  csr__in_t  to_csr;

  //--------------------------------------------------------
  // CPU, memories, fabric, CSR
  //--------------------------------------------------------
  imem_wr_t  imem_wr;
  logic      cpu_rst_n;

  logic irq_timer, irq_ext;  // PLUS_RTOS: the interrupts (below)

  soc_cpu #(
      .PLUS_RTOS (PLUS_RTOS)
  ) u_cpu (
      .bus        (bus_cpu),
      .dmem       (bus_dmem_cpu),
      .imem_wr    (imem_wr),
      .cpu_rst_n  (cpu_rst_n),
      .irq_timer  (irq_timer),
      .irq_ext    (irq_ext),
      .halt       (1'b0),
      .halted     (  /*LINT:OK*/),  // no debugger in this build
      .fetch_addr (  /*LINT:OK*/),
      .cfu_req    (  /*LINT:OK*/)   // no custom-0 unit (PLUS_CFU)
  );

  soc_ram u_dmem (
      .cpu    (bus_dmem_cpu),
      .fabric (bus_dmem)
  );

  // pages 5 to 7 to the lab's blocks, the rest to the fabric
  page_split u_page_split (
      .cpu    (bus_cpu),
      .fabric (bus_cpu_fab),
      .card   (bus_io),
      .spr    (bus_spr),
      .seq    (bus_seq)
  );

  soc_fabric u_fabric (
      .uart  (bus_uart),
      .cpu   (bus_cpu_fab),
      .dmem  (bus_dmem),
      .csr   (bus_csr),
      .video (bus_video),
      .sdram (bus_sdram)
  );

  soc_csr u_csr (
      .bus      (bus_csr),
      .hwif_in  (to_csr),
      .hwif_out (from_csr)
  );

  //--------------------------------------------------------
  // the base peripherals
  //--------------------------------------------------------
  uart #(
      .TIMEOUT_LOG2 (UART_TIMEOUT_LOG2)
  ) u_uart (
      .arst_n         (srst_n),
      .clk            (clk),
      .tick_1us       (tick_1us),
      .uart_rx        (uart_rx),
      .uart_tx        (uart_tx),
      .from_csr       (from_csr),
      .to_csr         (to_csr.uart),
      .imem_cpu_rst_n (cpu_rst_n),
      .imem_wr        (imem_wr),
      .bus            (bus_uart)
  );


  gpio #(
      .SAMPLE_US (KEY_SAMPLE_US)
  ) u_gpio (
      .arst_n   (srst_n),
      .clk      (clk),
      .tick_1us (tick_1us),
      .btn      (btn),
      .btn_dbg  (2'b00),
      .led_n    (led_n),
      .from_csr (from_csr),
      .to_csr   (to_csr.gpio)
  );

  rtc u_rtc (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.rtc)
  );

  //--------------------------------------------------------
  // PLUS_RTOS: the interrupts. The timer: mtimer, mtime >= mtimecmp. The
  // external one: the UART holds a received byte (csr.uart.rx.valid), a
  // level the firmware clears by reading the bytes. Both are levels on clk,
  // and the core registers them again (mip). Without PLUS_RTOS: no timer,
  // csr.mtimer.mtime reads 0
  //--------------------------------------------------------
  if (PLUS_RTOS == 1'b1) begin : g_mtimer
    mtimer u_mtimer (
        .arst_n    (srst_n),
        .clk       (clk),
        .tick_1us  (tick_1us),
        .from_csr  (from_csr),
        .to_csr    (to_csr.mtimer),
        .irq_timer (irq_timer)
    );

    assign irq_ext = to_csr.uart.rx.valid.next;
  end : g_mtimer

  else begin : g_no_mtimer
    assign to_csr.mtimer = '0;
    assign irq_timer     = 1'b0;
    assign irq_ext       = 1'b0;
  end : g_no_mtimer

  // the SDRAM: the song's and the DMA's reads, then the fabric's
  sdram_arb u_dev_arb (
      .fabric (bus_song),
      .dma    (bus_dma),
      .sdram  (bus_dev)
  );

  sdram_arb u_sdram_arb (
      .fabric (bus_sdram),
      .dma    (bus_dev),
      .sdram  (bus_mem)
  );

  soc_sdram u_sdram (
      .sdram_clk   (O_sdram_clk),
      .sdram_cke   (O_sdram_cke),
      .sdram_cs_n  (O_sdram_cs_n),
      .sdram_ras_n (O_sdram_ras_n),
      .sdram_cas_n (O_sdram_cas_n),
      .sdram_wen_n (O_sdram_wen_n),
      .sdram_ba    (O_sdram_ba),
      .sdram_addr  (O_sdram_addr),
      .sdram_dqm   (O_sdram_dqm),
      .sdram_dq    (IO_sdram_dq),
      .bus         (bus_mem),
      .ce          (strobe_54)
  );

  //--------------------------------------------------------
  // the peripherals of the board
  //--------------------------------------------------------
  i2c_master #(
      .I2C_KHZ (I2C_KHZ)
  ) u_i2c (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.i2c),
      .scl      (edid_scl),
      .sda      (edid_sda)
  );

  // the SPI flash: mode 0, MSB first
  spi_master u_spi (
      .arst_n  (srst_n),
      .clk     (clk),
      .div     (from_csr.spi.ctrl.div.value),
      .cs      (from_csr.spi.ctrl.cs.value),
      .start   (from_csr.spi.tx_trigger.write.value),
      .tx_data (from_csr.spi.tx.data.value),
      .rx_data (to_csr.spi.rx.data.next),
      .busy    (to_csr.spi.rx.busy.next),
      .sck     (flash_sck),
      .mosi    (flash_mosi),
      .cs_n    (flash_cs_n),
      .miso    (flash_miso)
  );

  sd_card #(
      .SD_BUS (SD_BUS)
  ) u_sd (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.sd),
      .sd_clk   (sd_clk),
      .sd_cmd   (sd_cmd),
      .sd_dat   (sd_dat)
  );

  ws2812 u_ws2812 (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.ws2812),
      .dout     (ws2812)
  );

  logic               synth_tick;
  logic signed [15:0] synth_sample;
  logic signed [15:0] sb_l, sb_r;

  i2s_audio #(
      .BCLK_HALF (BCLK_HALF)
  ) u_i2s (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.i2s),
      .bclk     (i2s_bclk),
      .lrclk    (i2s_lrck),
      .din      (i2s_din),
      .pa_en    (pa_en),
      .tick     (synth_tick),
      .synth_l  (sb_l),
      .synth_r  (sb_r)
  );

  // the Sound Blaster: its mix into each I2S frame, the synth its PC speaker.
  // The DSP's underrun has no LED: LED2-LED5 carry the gamepad. The bench
  // reads it
  sb_card #(
      .SAMPLE_CLKS (SAMPLE_CLKS),
      .RESET_US    (RESET_US)
  ) u_sb (
      .bus      (bus_card),
      .mem      (bus_dma),
      .tick_1us (tick_1us),
      .tick     (synth_tick),
      .spk      (synth_sample),
      .out_l    (sb_l),
      .out_r    (sb_r),
      .underrun (  /*LINT:OK*/)
  );

  // the music: the sequencer keys the notes, the CPU's writes go between
  logic opl_vld, opl_rdy;
  logic [8:0] opl_reg;
  logic [7:0] opl_dat;

  song_seq u_seq (
      .bus      (bus_seq),
      .mem      (bus_song),
      .tick_1us (tick_1us),
      .opl_vld  (opl_vld),
      .opl_rdy  (opl_rdy),
      .opl_reg  (opl_reg),
      .opl_dat  (opl_dat)
  );

  opl_share u_opl_share (
      .cpu     (bus_io),
      .card    (bus_card),
      .seq_vld (opl_vld),
      .seq_rdy (opl_rdy),
      .seq_reg (opl_reg),
      .seq_dat (opl_dat)
  );

  // the synthesizer (labs 15, 16): its sample to the card, the PC speaker
  synth_audio u_synth (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.synth),
      .tick     (synth_tick),
      .sample   (synth_sample)
  );

  // the DS2 gamepad, or the 5-way rocker module on its pins
  gamepad_port #(
      .SAMPLE_US (KEY_SAMPLE_US)
  ) u_gamepad (
      .arst_n    (srst_n),
      .clk       (clk),
      .tick_1us  (tick_1us),
      .from_csr  (from_csr),
      .to_csr    (to_csr.gamepad),
      .pad_clk   (pad_clk),
      .pad_att_n (pad_att_n),
      .pad_cmd   (pad_cmd),
      .pad_dat   (pad_dat),
      .rocker_n  (rocker_n)
  );

  hspi u_hspi (
      .arst_n   (srst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr.hspi),
      .sclk     (hspi_sclk),
      .csn      (hspi_csn),
      .dir      (hspi_dir),
      .dat      (hspi_dat)
  );

  // the picture: the tiles, and the sprites over them
  logic clk_pix, rst_pix_n;
  logic [10:0] pix_x;
  logic [ 9:0] pix_y;
  rgb_t        tile;
  pix_t        pix;
  logic spr_req, spr_we;
  spr_addr_t spr_addr;
  spr_data_t spr_wdata, spr_rdata;

  spr_bridge u_spr_bridge (
      .bus       (bus_spr),
      .clk_pix   (clk_pix),
      .rst_pix_n (rst_pix_n),
      .req       (spr_req),
      .we        (spr_we),
      .addr      (spr_addr),
      .wdata     (spr_wdata),
      .rdata     (spr_rdata)
  );

  pos_t spr_x;
  pos_t spr_y;
  pix_t tile_pix;
  assign spr_x    = pos_t'(pix_x);
  assign spr_y    = pos_t'(pix_y);
  assign tile_pix = pix_t'(tile);

  sprite_engine #(
      .MODE     (MODE_1280X720_CEA),
      .LINE_MAX (SPR_LINE)
  ) u_sprites (
      .clk      (clk_pix),
      .srst_n   (rst_pix_n),
      .x        (spr_x),
      .y        (spr_y),
      .tile_pix (tile_pix),
      .pix      (pix),
      .vblank   (  /*LINT:OK*/),  // csr.video.frame tells the firmware
      .overflow (  /*LINT:OK*/),  // read in STATUS
      .req      (spr_req),
      .we       (spr_we),
      .addr     (spr_addr),
      .wdata    (spr_wdata),
      .rdata    (spr_rdata)
  );

  rgb_t pix_rgb;
  assign pix_rgb = rgb_t'(pix);

  video #(
      .VIDEO_OUT (VIDEO_HDMI)
  ) u_video (
      .clk_27    (clk_27),
      .bus       (bus_video),
      .from_csr  (from_csr),
      .to_csr    (to_csr.video),
      .vid_p     (vid_p),
      .vid_n     (vid_n),
      .lcd_r_lo  (lcd_r_lo),
      .lcd_g7    (lcd_g7),
      .lcd_b     (lcd_b),
      .lcd_de    (lcd_de),
      .lcd_clk   (lcd_clk),
      .lcd_bl    (lcd_bl),
      .lcd_hs    (lcd_hs),
      .lcd_vs    (lcd_vs),
      .clk_pix   (clk_pix),
      .rst_pix_n (rst_pix_n),
      .pix_x     (pix_x),
      .pix_y     (pix_y),
      .tile      (tile),
      .pix       (pix_rgb)
  );

endmodule : lab_21

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 21: TetriSaraj, the full game
// -----------------------------------------------------------------------------
