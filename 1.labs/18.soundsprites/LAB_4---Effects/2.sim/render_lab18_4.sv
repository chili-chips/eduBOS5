// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The player's renderer for lab 18, part 4: lab_18_4's own wave_player,
//   synth_wavetable, wave_rom and effects, wired as in lab_18_4.sv, with
//   S1 and S2 as parameters. No PLL, buttons or I2S: a sample as soon as
//   the chain is free.
//
//   +out=FILE: one line a sample, one loop of the tune.
//==========================================================================

module render_lab18_4
  import synth_pkg::*;
  import wavetable_pkg::*;
  import lab_18_pkg::*;
  import effects_pkg::*;
  import lab_18_4_pkg::*;
#(
    parameter int    UNIT_SAMPLES = UNIT   // the board's; fewer to compare with the bench
);

  logic clk = 1'b0;
  logic srst_n = 1'b0;

  // the knobs, from the command line: +name=value
  int    effect = 0;  // S1: 0 dry, 1 echo, 2 chorus, 3 reverb
  bit    chords = 0;  // S2: the tune or its chords
  int    loops = 1;  // loops of the tune
  string out = "samples.txt";  // one line a sample

  initial begin
    void'($value$plusargs("effect=%d", effect));
    void'($value$plusargs("chords=%d", chords));
    void'($value$plusargs("loops=%d", loops));
    void'($value$plusargs("out=%s", out));
    forever begin
      #4.63ns clk = ~clk;
    end
  end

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
  logic                        lines_ok;
  logic                        inflight;

  wave_player #(
      .UNIT_SAMPLES (UNIT_SAMPLES)
  ) u_player (
      .clk         (clk),
      .srst_n      (srst_n),
      .loaded      (lines_ok),
      .scene       (chords ? SC_CHORD : SC_TUNE),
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

  wave_rom u_rom (
      .clk    (clk),
      .srst_n (srst_n),
      .vld    (mem_vld),
      .addr   (mem_addr[10:0]),
      .rdy    (mem_rdy),
      .rdat   (mem_rdat)
  );

  sample_t       y_echo;
  sample_t       y_chorus;
  sample_t       y_reverb;
  sample_t       y;
  logic          effect_done;
  logic    [2:0] ok;

  assign lines_ok = &ok;

  effect_echo u_echo (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (ok[0]),
      .vld    (done),
      .x      (sample),
      .y      (y_echo)
  );

  effect_chorus u_chorus (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (ok[1]),
      .vld    (done),
      .x      (sample),
      .y      (y_chorus)
  );

  effect_reverb u_reverb (
      .clk    (clk),
      .srst_n (srst_n),
      .ready  (ok[2]),
      .vld    (done),
      .x      (sample),
      .done   (effect_done),
      .y      (y_reverb)
  );

  always_comb begin : _pick
    unique case (effect_t'(effect))
      EFFECT_ECHO:   y = y_echo;
      EFFECT_CHORUS: y = y_chorus;
      EFFECT_REVERB: y = y_reverb;
      default:       y = sample;
    endcase
  end : _pick

  // lab_18_4's feed, the FIFO always free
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
      if (effect_done == 1'b1) begin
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
    if (effect_done == 1'b1) begin
      $fdisplay(fd, "%0d", y);
      n++;
      if (n == loops * units * UNIT_SAMPLES) begin
        $fclose(fd);
        $display("render_lab18_4: %0d samples, %0d units", n, units);
        $finish;
      end
    end
  end

endmodule : render_lab18_4
