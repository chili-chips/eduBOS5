// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The player's renderer for lab 16: lab_16's own sid_player,
//   synth_voices and synth_filter, wired as in lab_16.sv, with S1 and S2
//   as parameters. No PLL, buttons or I2S: a sample as soon as the synth
//   is free. The samples are the chip's: tb_lab_16 checks that the pins
//   carry what synth_voices makes.
//
//   +out=FILE: one line a sample, one loop of the tune.
//==========================================================================

module render_lab16
  import synth_pkg::*;
  import lab_16_pkg::*;
#(
    parameter int    UNIT_SAMPLES = UNIT   // the board's; fewer to compare with the bench
);

  logic clk = 1'b0;
  logic srst_n = 1'b0;

  // the knobs, from the command line: +name=value
  int    mode = 0;  // S1: 0 low, 1 band, 2 high, 3 notch, 4 one-pole low
  bit    peak = 0;  // S2: the soft or the peaked corner
  int    loops = 1;  // loops of the tune
  string out = "samples.txt";  // one line a sample

  initial begin
    void'($value$plusargs("mode=%d", mode));
    void'($value$plusargs("peak=%d", peak));
    void'($value$plusargs("loops=%d", loops));
    void'($value$plusargs("out=%s", out));
    forever begin
      #4.63ns clk = ~clk;
    end
  end

  logic                 ready;
  logic                 play;
  logic        [VW-1:0] voice;
  voice_cfg_t           cfg;
  logic        [  15:0] cutoff;
  filter_cfg_t          fcfg;
  logic                 tick;
  logic                 idle;
  logic                 done;
  logic signed [  15:0] sample;
  logic                 f_start;
  logic signed [  15:0] f_x;
  logic                 f_done;
  logic signed [  15:0] f_y;
  logic                 inflight;

  sid_player #(
      .UNIT_SAMPLES (UNIT_SAMPLES)
  ) u_player (
      .clk         (clk),
      .srst_n      (srst_n),
      .sample_done (done),
      .ready       (ready),
      .play        (play),
      .voice       (voice),
      .cfg         (cfg),
      .cutoff      (cutoff)
  );

  always_comb begin : _fcfg
    fcfg.cutoff  = cutoff;
    fcfg.damping = peak ? DAMP_PEAK : DAMP_SOFT;
    fcfg.mode    = mode_of(3'(mode));
  end : _fcfg

  synth_voices #(
      .CORDIC      (CORDIC_NONE),
      .SUBTRACTIVE (1'b1),
      .ENV_PIPE    (1'b0)
  ) u_synth (
      .clk      (clk),
      .srst_n   (srst_n),
      .play     (play),
      .stop     (1'b0),
      .voice    (voice),
      .cfg      (cfg),
      .busy     (),
      .f_start  (f_start),
      .f_x      (f_x),
      .f_done   (f_done),
      .f_y      (f_y),
      .tick     (tick),
      .idle     (idle),
      .done     (done),
      .sample   (sample),
      .sample_r ()
  );

  synth_filter u_filter (
      .clk    (clk),
      .srst_n (srst_n),
      .start  (f_start),
      .x      (f_x),
      .cfg    (fcfg),
      .done   (f_done),
      .y      (f_y)
  );

  // lab_16's feed, the FIFO always free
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
        $display("render_lab16: %0d samples, %0d units", n, units);
        $finish;
      end
    end
  end

endmodule : render_lab16
