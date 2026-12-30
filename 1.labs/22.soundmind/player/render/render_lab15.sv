// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The player's renderer for lab 15: lab_15's own tune_player and
//   synth_voices, wired as in lab_15.sv, with S1 and S2 as parameters.
//   No PLL, buttons or I2S: a sample as soon as the synth is free, so a
//   loop of the tune takes seconds, not minutes. The samples are the
//   chip's: tb_lab_15 checks that the pins carry what synth_voices makes.
//
//   +out=FILE: one line a sample, "left right", one loop of the tune.
//==========================================================================

module render_lab15
  import synth_pkg::*;
  import lab_15_pkg::*;
#(
    parameter int    UNIT_SAMPLES = UNIT   // the board's; fewer to compare with the bench
);

  logic clk = 1'b0;
  logic srst_n = 1'b0;

  // the knobs, from the command line: +name=value
  int    wave = 4;  // S1: 0 square, 1 saw, 2 triangle, 3 pulse, 4 sine (table), 5 CORDIC
  bit    organ = 0;  // S2: pluck or organ
  int    loops = 1;  // loops of the tune
  string out = "samples.txt";  // one line a sample

  initial begin
    void'($value$plusargs("wave=%d", wave));
    void'($value$plusargs("organ=%d", organ));
    void'($value$plusargs("loops=%d", loops));
    void'($value$plusargs("out=%s", out));
    forever begin
      #4.63ns clk = ~clk;
    end
  end

  logic                     ready;
  logic                     play;
  logic        [    VW-1:0] voice;
  voice_cfg_t               cfg;
  logic                     tick;
  logic                     idle;
  logic                     done;
  logic signed [      15:0] sample;
  logic signed [      15:0] sample_r;
  logic                     inflight;

  tune_player #(
      .UNIT_SAMPLES (UNIT_SAMPLES)
  ) u_player (
      .clk         (clk),
      .srst_n      (srst_n),
      .wave        (wave_t'(wave)),
      .organ       (organ),
      .sample_done (done),
      .ready       (ready),
      .play        (play),
      .voice       (voice),
      .cfg         (cfg)
  );

  synth_voices #(
      .CORDIC (CORDIC_ROLLED),  // lab_15's
      .ROTATE (1'b1)
  ) u_synth (
      .clk      (clk),
      .srst_n   (srst_n),
      .play     (play),
      .stop     (1'b0),
      .voice    (voice),
      .cfg      (cfg),
      .busy     (),
      .f_start  (),
      .f_x      (),
      .f_done   (1'b1),
      .f_y      ('0),
      .tick     (tick),
      .idle     (idle),
      .done     (done),
      .sample   (sample),
      .sample_r (sample_r)
  );

  // lab_15's feed, the FIFO always free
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
      units += int'(tune(5'(i)).after);
    end
    fd = $fopen(out, "w");
    repeat (4) @(posedge clk);
    srst_n = 1'b1;
  end

  always @(posedge clk) begin
    if (done == 1'b1) begin
      $fdisplay(fd, "%0d %0d", sample, sample_r);
      n++;
      if (n == loops * units * UNIT_SAMPLES) begin
        $fclose(fd);
        $display("render_lab15: %0d samples, %0d units", n, units);
        $finish;
      end
    end
  end

endmodule : render_lab15
