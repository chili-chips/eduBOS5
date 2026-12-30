// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The player's renderer for lab 17: lab_17's own drawbar_player and
//   synth_additive, wired as in lab_17.sv, with S1 and S2 as parameters.
//   No PLL, buttons or I2S: a sample as soon as the synth is free. The
//   samples are the chip's: tb_lab_17 checks that the pins carry what
//   synth_additive makes.
//
//   +out=FILE: one line a sample, one loop of the tune.
//==========================================================================

module render_lab17
  import synth_pkg::*;
  import lab_17_pkg::*;
#(
    parameter int    UNIT_SAMPLES = UNIT   // the board's; fewer to compare with the bench
);

  logic clk = 1'b0;
  logic srst_n = 1'b0;

  // the knobs, from the command line: +name=value
  int    preset = 0;  // S1: 0 jazz ... 8 bell (lab_17_pkg's preset_t)
  bit    perc = 0;  // S2: the percussion
  int    loops = 1;  // loops of the tune
  string out = "samples.txt";  // one line a sample

  initial begin
    void'($value$plusargs("preset=%d", preset));
    void'($value$plusargs("perc=%d", perc));
    void'($value$plusargs("loops=%d", loops));
    void'($value$plusargs("out=%s", out));
    forever begin
      #4.63ns clk = ~clk;
    end
  end

  logic                ready;
  logic                set;
  part_t               part;
  partial_cfg_t        pcfg;
  logic                play;
  logic         [31:0] step;
  logic         [23:0] length;
  logic                tick;
  logic                idle;
  logic                done;
  logic signed  [15:0] sample;
  logic                inflight;

  drawbar_player #(
      .UNIT_SAMPLES (UNIT_SAMPLES)
  ) u_player (
      .clk         (clk),
      .srst_n      (srst_n),
      .preset      (preset_t'(preset)),
      .perc        (perc),
      .sample_done (done),
      .ready       (ready),
      .set         (set),
      .part        (part),
      .pcfg        (pcfg),
      .play        (play),
      .step        (step),
      .length      (length)
  );

  synth_additive u_synth (
      .clk    (clk),
      .srst_n (srst_n),
      .set    (set),
      .part   (part),
      .pcfg   (pcfg),
      .play   (play),
      .stop   (1'b0),
      .voice  ('0),
      .step   (step),
      .length (length),
      .busy   (),
      .tick   (tick),
      .idle   (idle),
      .done   (done),
      .sample (sample)
  );

  // lab_17's feed, the FIFO always free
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
        $display("render_lab17: %0d samples, %0d units", n, units);
        $finish;
      end
    end
  end

endmodule : render_lab17
