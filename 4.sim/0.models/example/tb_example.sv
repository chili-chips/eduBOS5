// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The models' example bench: a design of its own (pattern_gen, tone_i2s)
// seen and heard through two models of 4.sim/0.models, at its pins:
//   video_png  the video pins to one PNG file a frame: bars_0001.png, ...
//   i2s_wav    the I2S pins to a .wav file: tone.wav (+WAV=<file> another)
// One clock of 1 MHz for both: a frame of 80 x 54 pixels is 4.32 ms, the
// sound 15625 samples a second, the tone 781.25 Hz. The run lasts RUN_MS
// and passes when the frames and the samples came; run-example.sh then
// checks the files. MARKERS: the frames with the timing marked (video_png),
// H_FP ... V_BP: the pattern's porches and syncs (pattern_gen), so the
// markers can be seen to follow them.
//==========================================================================

module tb_example #(
    parameter int FRAMES = 2,  // PNG files
    parameter int RUN_MS  = 50,
    parameter bit MARKERS = 1'b0,
    parameter int H_FP    = 4,
    parameter int H_SYNC  = 8,
    parameter int H_BP    = 4,
    parameter int V_FP    = 2,
    parameter int V_SYNC  = 2,
    parameter int V_BP    = 2
);

  logic clk, arst_n;
  logic de, hs_n, vs_n;
  logic [23:0] rgb;
  logic bclk, lrclk, dout;
  int frames, samples;

  initial begin
    clk    = 1'b0;
    arst_n = 1'b0;
  end

  always #500ns clk = ~clk;

  //--------------------------------------------------------
  // the design
  //--------------------------------------------------------
  pattern_gen #(
      .H_FP   (H_FP),
      .H_SYNC (H_SYNC),
      .H_BP   (H_BP),
      .V_FP   (V_FP),
      .V_SYNC (V_SYNC),
      .V_BP   (V_BP)
  ) u_video (
      .clk    (clk),
      .arst_n (arst_n),
      .de     (de),
      .hs_n   (hs_n),
      .vs_n   (vs_n),
      .rgb    (rgb)
  );

  tone_i2s u_sound (
      .clk    (clk),
      .arst_n (arst_n),
      .bclk   (bclk),
      .lrclk  (lrclk),
      .dout   (dout)
  );

  //--------------------------------------------------------
  // the models at its pins
  //--------------------------------------------------------
  video_png #(
      .NAME    ("bars"),
      .FRAMES  (FRAMES),
      .MARKERS (MARKERS)
  ) u_png (
      .en     (arst_n),
      .clk    (clk),
      .de     (de),
      .hs     (hs_n),
      .vs     (vs_n),
      .rgb    (rgb),
      .frames (frames)
  );

  i2s_wav #(
      .FILE ("tone.wav")
  ) u_wav (
      .bclk    (bclk),
      .lrclk   (lrclk),
      .din     (dout),
      .en      (arst_n),
      .samples (samples)
  );

  initial begin
    #5us;
    arst_n = 1'b1;
    #(RUN_MS * 1ms);
    if (frames >= FRAMES && samples > 0) begin
      $display("PASS: %0d frames seen (%0d written), %0d samples", frames, FRAMES, samples);
    end
    else begin
      $display("FAIL: %0d frames seen, %0d samples", frames, samples);
    end
    $finish;
  end

endmodule : tb_example

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
