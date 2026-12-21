// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 18, soundsprites, on the Tang Nano 20K: wave tables. Recordings
//   played at any pitch by 8 voices, mixed into one sample and sent over
//   lab 14's I2S master to the MAX98357A. The recordings sit in block RAM
//   and, copied at power-up, in the SDRAM: S2 picks which the voices
//   read. A player stands in for the CPU and plays the tune.
//
//     27 MHz -> fpga_pll -> clk (108 MHz), srst_n
//     S1, S2 -> button_press -> the scene, the memory
//     wave_player -> synth_wavetable <-> wave_mem (block RAM, SDRAM)
//                    synth_wavetable -> FIFO -> i2s_master
//
//   - S1: the next scene: the tune, chords, two octaves up (aliasing), two
//     octaves down with no line between samples (stairs)
//   - S2: block RAM or SDRAM; the sound is the same, bit for bit
//   - LED0, LED1: the scene; LED2: the SDRAM; LED3: the recordings are in
//     the SDRAM; LED4: a voice sounds; LED5: the FIFO
//     ran empty once (a click). A lit LED is a 1
//==========================================================================

module lab_18
  import synth_pkg::*;
  import wavetable_pkg::*;
  import lab_18_pkg::*;
#(
    parameter int UNIT_SAMPLES = UNIT,     // a unit of the tune: 163 ms
    parameter int FIFO_AW      = 5,        // a FIFO of 32 samples, 1.3 ms
    parameter int TICK_CLKS    = 540_000,  // button samples: every 5 ms
    parameter int INIT_US      = 200       // the SDRAM's power-up wait
) (
    input  logic        clk_27,         // 27 MHz oscillator
    input  logic        btn_s1,         // S1, S2: 1 while pressed
    input  logic        btn_s2,

    output logic        i2s_bclk,       // to the MAX98357A
    output logic        i2s_lrck,
    output logic        i2s_din,
    output logic        pa_en,

    // the SDRAM in the package: Gowin's names, no IO_LOC
    // verilog_lint: waive-start signal-name-style
    output logic        O_sdram_clk,
    output logic        O_sdram_cke,
    output logic        O_sdram_cs_n,
    output logic        O_sdram_ras_n,
    output logic        O_sdram_cas_n,
    output logic        O_sdram_wen_n,
    output logic [ 1:0] O_sdram_ba,
    output logic [10:0] O_sdram_addr,
    output logic [ 3:0] O_sdram_dqm,
    inout  wire  [31:0] IO_sdram_dq,
    // verilog_lint: waive-stop signal-name-style

    output logic [5:0]  led_n           // LED0..LED5: 0 lights
);

  localparam int TICK_W = $clog2(TICK_CLKS);

  //--------------------------------------
  // Clock and reset: 27 MHz x 4. The reset holds until the PLL locks.
  // ce: every second clock, the SDRAM's 54 MHz
  //--------------------------------------
  logic clk;
  logic srst_n;
  logic ce;

  fpga_pll u_pll (
      .clk_27    (clk_27),
      .force_rst (1'b0),
      .srst_n    (srst_n),
      .clk       (clk)
  );

  always_ff @(negedge srst_n or posedge clk) begin : _ce
    if (srst_n == 1'b0) begin
      ce <= 1'b0;
    end
    else begin
      ce <= ~ce;
    end
  end : _ce

  //--------------------------------------
  // S1 and S2: a tick every 5 ms for the debouncers, one pulse a press
  //--------------------------------------
  logic [TICK_W-1:0] tick_cnt;
  logic              btn_tick;
  logic              s1_press;
  logic              s2_press;

  always_ff @(negedge srst_n or posedge clk) begin : _tick
    if (srst_n == 1'b0) begin
      tick_cnt <= '0;
      btn_tick <= 1'b0;
    end
    else begin
      btn_tick <= (tick_cnt == TICK_W'(TICK_CLKS - 1));
      if (tick_cnt == TICK_W'(TICK_CLKS - 1)) begin
        tick_cnt <= '0;
      end
      else begin
        tick_cnt <= tick_cnt + 1'b1;
      end
    end
  end : _tick

  button_press u_s1 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (btn_tick),
      .btn    (btn_s1),
      .press  (s1_press)
  );

  button_press u_s2 (
      .clk    (clk),
      .srst_n (srst_n),
      .tick   (btn_tick),
      .btn    (btn_s2),
      .press  (s2_press)
  );

  //--------------------------------------
  // The knobs: the scene (S1) and the memory (S2)
  //--------------------------------------
  scene_t scene;
  logic   src;

  always_ff @(negedge srst_n or posedge clk) begin : _knobs
    if (srst_n == 1'b0) begin
      scene <= SC_TUNE;
      src   <= 1'b0;
    end
    else begin
      if (s1_press == 1'b1) begin
        scene <= scene_t'(scene + 2'd1);
      end
      if (s2_press == 1'b1) begin
        src <= ~src;
      end
    end
  end : _knobs

  //--------------------------------------
  // The player, the voices, the memories
  //--------------------------------------
  logic                        ready;
  logic                        play;
  logic                        stop;
  logic        [          2:0] voice;
  wt_note_t                    note;
  logic                        tick;
  logic                        idle;
  logic                        done;
  logic signed [         15:0] sample;
  logic        [WT_VOICES-1:0] sounding;
  logic                        mem_vld;
  waddr_t                      mem_addr;
  logic                        mem_rdy;
  logic        [         31:0] mem_rdat;
  logic                        loaded;
  logic                        use_sdram;

  wave_player #(
      .UNIT_SAMPLES (UNIT_SAMPLES)
  ) u_player (
      .clk         (clk),
      .srst_n      (srst_n),
      .loaded      (loaded),
      .scene       (scene),
      .sample_done (done),
      .idle        (idle),
      .ready       (ready),
      .play        (play),
      .stop        (stop),
      .voice       (voice),
      .note        (note)
  );

  synth_wavetable #(
      .VOICES  (WT_VOICES),
      .FIFO_AW (4)
  ) u_synth (
      .clk      (clk),
      .srst_n   (srst_n),
      .play     (play),
      .stop     (stop),
      .change   (1'b0),           // the tune's notes keep their pitch
      .voice    (voice),
      .note     (note),
      .tick     (tick),
      .idle     (idle),
      .done     (done),
      .sample   (sample),
      .sounding (sounding),
      .stall    (  /*LINT:OK*/),  // the bench counts the waits
      .mem_vld  (mem_vld),
      .mem_addr (mem_addr),
      .mem_rdy  (mem_rdy),
      .mem_rdat (mem_rdat)
  );

  wave_mem #(
      .CLK_MHZ (108),
      .INIT_US (INIT_US)
  ) u_mem (
      .clk         (clk),
      .srst_n      (srst_n),
      .ce          (ce),
      .src         (src),
      .loaded      (loaded),
      .use_sdram   (use_sdram),
      .vld         (mem_vld),
      .addr        (mem_addr),
      .rdy         (mem_rdy),
      .rdat        (mem_rdat),
      .sdram_clk   (O_sdram_clk),
      .sdram_cke   (O_sdram_cke),
      .sdram_cs_n  (O_sdram_cs_n),
      .sdram_ras_n (O_sdram_ras_n),
      .sdram_cas_n (O_sdram_cas_n),
      .sdram_wen_n (O_sdram_wen_n),
      .sdram_ba    (O_sdram_ba),
      .sdram_addr  (O_sdram_addr),
      .sdram_dqm   (O_sdram_dqm),
      .sdram_dq    (IO_sdram_dq)
  );

  //--------------------------------------
  // Keep the FIFO full: a sample at a time, while there is room for it
  // and the player is waiting
  //--------------------------------------
  logic             inflight;  // a sample is being made
  logic [FIFO_AW:0] level;
  logic             underrun;

  always_ff @(negedge srst_n or posedge clk) begin : _feed
    if (srst_n == 1'b0) begin
      tick     <= 1'b0;
      inflight <= 1'b0;
    end
    else begin
      tick <= 1'b0;
      if ((inflight == 1'b0) && (idle == 1'b1) && (ready == 1'b1) &&
          (level < (FIFO_AW + 1)'(2 ** FIFO_AW - 1))) begin
        tick     <= 1'b1;
        inflight <= 1'b1;
      end
      if (done == 1'b1) begin
        inflight <= 1'b0;
      end
    end
  end : _feed

  i2s_master #(
      .BCLK_HALF (BCLK_HALF),
      .AW        (FIFO_AW)
  ) u_i2s (
      .clk      (clk),
      .srst_n   (srst_n),
      .wr       (done),
      .wr_data  ({sample, sample}),
      .full     (  /*LINT:OK*/),     // the feed watches the level
      .level    (level),
      .underrun (underrun),
      .bclk     (i2s_bclk),
      .lrck     (i2s_lrck),
      .sdata    (i2s_din)
  );

  //--------------------------------------
  // The amplifier on, and the LEDs, low lights
  //--------------------------------------
  logic clicked;

  always_ff @(negedge srst_n or posedge clk) begin : _leds
    if (srst_n == 1'b0) begin
      pa_en   <= 1'b0;
      clicked <= 1'b0;
      led_n   <= '1;
    end
    else begin
      pa_en   <= 1'b1;
      clicked <= clicked | underrun;
      led_n   <= ~{clicked, |sounding, loaded, use_sdram, scene};
    end
  end : _leds

endmodule : lab_18

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
