// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The player's renderer for lab 18: lab_18's own wave_player,
//   synth_wavetable and wave_mem (block RAM, SDRAM on the bench's model),
//   wired as in lab_18.sv, with S1 as a parameter. No PLL, buttons or
//   I2S: a sample as soon as the synth is free. The samples are the
//   chip's: tb_lab_18 checks that the pins carry what synth_wavetable
//   makes, the same from either memory (S2).
//
//   +out=FILE: one line a sample, one loop of the tune, from the first note.
//==========================================================================

module render_lab18
  import synth_pkg::*;
  import wavetable_pkg::*;
  import lab_18_pkg::*;
#(
    parameter int    UNIT_SAMPLES = UNIT   // the board's; fewer to compare with the bench
);

  logic clk = 1'b0;
  logic srst_n = 1'b0;

  // the knobs, from the command line: +name=value
  int    scene = 0;  // S1: 0 tune, 1 chords, 2 high, 3 stairs
  bit    src = 0;  // S2: 0 block RAM, 1 SDRAM
  int    loops = 1;  // loops of the tune
  string out = "samples.txt";  // one line a sample
  logic ce;

  initial begin
    void'($value$plusargs("scene=%d", scene));
    void'($value$plusargs("src=%d", src));
    void'($value$plusargs("loops=%d", loops));
    void'($value$plusargs("out=%s", out));
    forever begin
      #4.63ns clk = ~clk;
    end
  end

  always_ff @(negedge srst_n or posedge clk) begin : _ce
    if (srst_n == 1'b0) begin
      ce <= 1'b0;
    end
    else begin
      ce <= ~ce;
    end
  end : _ce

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
  logic                        inflight;

  logic                        sdram_clk;
  logic                        sdram_cke;
  logic                        sdram_cs_n;
  logic                        sdram_ras_n;
  logic                        sdram_cas_n;
  logic                        sdram_wen_n;
  logic        [          1:0] sdram_ba;
  logic        [         10:0] sdram_addr;
  logic        [          3:0] sdram_dqm;
  wire         [         31:0] sdram_dq;

  wave_player #(
      .UNIT_SAMPLES (UNIT_SAMPLES)
  ) u_player (
      .clk         (clk),
      .srst_n      (srst_n),
      .loaded      (loaded),
      .scene       (scene_t'(scene)),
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
      .change   (1'b0),
      .voice    (voice),
      .note     (note),
      .tick     (tick),
      .idle     (idle),
      .done     (done),
      .sample   (sample),
      .sounding (sounding),
      .stall    (),
      .mem_vld  (mem_vld),
      .mem_addr (mem_addr),
      .mem_rdy  (mem_rdy),
      .mem_rdat (mem_rdat)
  );

  wave_mem #(
      .CLK_MHZ (108),
      .INIT_US (20)
  ) u_mem (
      .clk         (clk),
      .srst_n      (srst_n),
      .ce          (ce),
      .src         (src),
      .loaded      (loaded),
      .use_sdram   (),
      .vld         (mem_vld),
      .addr        (mem_addr),
      .rdy         (mem_rdy),
      .rdat        (mem_rdat),
      .sdram_clk   (sdram_clk),
      .sdram_cke   (sdram_cke),
      .sdram_cs_n  (sdram_cs_n),
      .sdram_ras_n (sdram_ras_n),
      .sdram_cas_n (sdram_cas_n),
      .sdram_wen_n (sdram_wen_n),
      .sdram_ba    (sdram_ba),
      .sdram_addr  (sdram_addr),
      .sdram_dqm   (sdram_dqm),
      .sdram_dq    (sdram_dq)
  );

  sdram_model #(
      .T_INIT_US (20)
  ) u_sdram (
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

  // lab_18's feed, the FIFO always free
  always_ff @(negedge srst_n or posedge clk) begin : _feed
    if (srst_n == 1'b0) begin
      tick     <= 1'b0;
      inflight <= 1'b0;
    end
    else begin
      tick <= 1'b0;
      if ((inflight == 1'b0) && (idle == 1'b1) && (ready == 1'b1)) begin
        tick     <= 1'b1;
        inflight <= 1'b1;
      end
      if (done == 1'b1) begin
        inflight <= 1'b0;
      end
    end
  end : _feed

  int fd;
  int n = 0;
  int units = 0;

  initial begin
    for (int i = 0; i < TUNE_LEN; i++) begin
      units += int'(tune(TUNE_W'(i)).after);
    end
    fd = $fopen(out, "w");
    repeat (4) @(posedge clk);
    srst_n = 1'b1;
  end

  always @(posedge clk) begin
    if (done == 1'b1) begin
      $fdisplay(fd, "%0d", sample);
      n++;
      if (n == loops * units * UNIT_SAMPLES) begin
        $fclose(fd);
        $display("render_lab18: %0d samples, %0d units", n, units);
        $finish;
      end
    end
  end

endmodule : render_lab18
