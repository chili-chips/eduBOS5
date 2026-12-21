// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 5, bench: the four tricks and lab 15's own table, on a tone
// that meets every phase of a grid once (NS samples, KBIN turns). Writes
// tricks.txt, a line a sample: phase, table, sin - x, dither, coarse and
// fine, Taylor. tricks_check.py checks each value and measures the tone.
//==========================================================================

module tb_tricks #(
    parameter int LOG2_NS = 20,
    parameter int KBIN    = 65343  // odd; NS / 16.05 turns
);

  logic clk = 1'b0;
  logic srst_n = 1'b1;
  logic vld = 1'b0;
  logic [31:0] phase = '0;
  logic signed [15:0] s_rom, s_less, s_dith, s_sund, s_tayl;

  always #4.63ns clk = ~clk;

  sine_rom u_rom (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (phase[31:22]),
      .sine   (s_rom)
  );

  sine_less_x u_less (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (phase[31:22]),
      .sine   (s_less)
  );

  sine_dither u_dith (
      .clk    (clk),
      .srst_n (srst_n),
      .vld    (vld),
      .phase  (phase),
      .sine   (s_dith)
  );

  sine_sunder u_sund (
      .clk    (clk),
      .srst_n (srst_n),
      .phase  (phase[31:18]),
      .sine   (s_sund)
  );

  sine_taylor u_tayl (
      .clk    (clk),
      .srst_n (srst_n),
      .vld    (vld),
      .phase  (phase[31:12]),
      .sine   (s_tayl)
  );

  initial begin
    int fd, bad;
    bad = 0;
    fd  = $fopen("tricks.txt", "w");
    #20ns srst_n = 1'b0;
    #20ns srst_n = 1'b1;
    repeat (40) @(negedge clk);
    for (int i = 0; i < 2 ** LOG2_NS; i++) begin
      vld = 1'b1;
      @(negedge clk);
      vld = 1'b0;
      repeat (31) @(negedge clk);  // new noise for the dither
      if ($isunknown({s_rom, s_less, s_dith, s_sund, s_tayl})) bad++;
      $fwrite(fd, "%0d %0d %0d %0d %0d %0d\n", phase, s_rom, s_less, s_dith, s_sund, s_tayl);
      phase = phase + 32'(KBIN) * (32'd1 << (32 - LOG2_NS));
    end
    $fclose(fd);
    $display("%s: tb_tricks, %0d samples of each sine, %0d unknown", bad == 0 ? "PASS" : "FAIL", 2 ** LOG2_NS, bad);
    $finish;
  end

endmodule : tb_tricks

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
