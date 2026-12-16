// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 15, bench: the sine, two ways, against the true one. Every one of
// the 65 536 phases of 16 bits goes into cordic_sine and sine_rom, a new
// phase every clock; each sine that comes out is checked:
//   - cordic_sine: CORDIC_LAT clocks later, within 2 of round(32767 sin)
//   - sine_rom: SINE_LAT clocks later, exactly its table's value,
//     round(32767 sin(2 pi (i + 0.5) / 1024)) for the phase's 1024th i;
//     within 101 of the true sine (half a table step: 32767 x pi / 1024)
// It prints each one's largest and RMS error, for the README's table.
// TRACE=1: sine.csv, the first period's phases, the true sine, both sines.
//==========================================================================

module tb_sine
  import synth_pkg::*;
#(
    parameter bit TRACE = 1'b0
);

  logic               clk = 1'b0;
  logic        [31:0] phase = '0;
  logic signed [15:0] cordic;
  logic signed [15:0] table_sine;

  initial begin
    forever begin
      #4.63ns clk = ~clk;
    end
  end

  cordic_sine u_cordic (
      .clk   (clk),
      .phase (phase[31:12]),
      .sine  (cordic)
  );

  sine_rom u_rom (
      .clk    (clk),
      .srst_n (1'b1),
      .phase (phase[31:22]),
      .sine  (table_sine)
  );

  localparam int N = 65536;
  localparam int SINE_LAT = 2;  // sine_rom: its ROM, then the sign
  localparam real PI = 3.14159265358979;

  int  errors = 0;
  int  max_c = 0;
  int  max_t = 0;
  real sq_c = 0.0;
  real sq_t = 0.0;
  int  fd = 0;

  function automatic int true_sine(input int k);  // phase k / 65536 of a turn
    return int'($rtoi($floor(32767.0 * $sin(2.0 * PI * real'(k) / real'(N)) + 0.5)));
  endfunction

  function automatic int table_value(input int k);  // the table's entry for phase k
    int i;
    i = k >> 6;  // the 1024th of a turn
    return int'($rtoi($floor(32767.0 * $sin(2.0 * PI * (real'(i) + 0.5) / 1024.0) + 0.5)));
  endfunction

  function automatic int iabs(input int x);
    return (x < 0) ? -x : x;
  endfunction

  // a new phase every clock: phase k at clock k
  initial begin : feed
    for (int k = 0; k < N + CORDIC_LAT + 2; k++) begin
      @(negedge clk);
      phase = 32'(k % N) << 16;
    end
  end

  // the sines, each its latency after its phase
  initial begin : check
    int k, e;
    if (TRACE) begin
      fd = $fopen("sine.csv", "w");
      $fwrite(fd, "k,true,cordic,table\n");
    end
    @(negedge clk);  // phase 0 is in
    for (int t = 1; t <= N + CORDIC_LAT; t++) begin
      @(negedge clk);
      // the table's sine of phase t - SINE_LAT
      k = t - SINE_LAT;
      if ((k >= 0) && (k < N)) begin
        if (int'(table_sine) != table_value(k)) begin
          errors++;
          if (errors <= 5) begin
            $display("ERROR: sine_rom, phase %0d: %0d, want %0d", k, table_sine, table_value(k));
          end
        end
        e = iabs(int'(table_sine) - true_sine(k));
        max_t = (e > max_t) ? e : max_t;
        sq_t += real'(e) * real'(e);
      end
      // CORDIC's sine of phase t - CORDIC_LAT
      k = t - CORDIC_LAT;
      if ((k >= 0) && (k < N)) begin
        e = iabs(int'(cordic) - true_sine(k));
        if (e > 2) begin
          errors++;
          if (errors <= 5) begin
            $display("ERROR: cordic_sine, phase %0d: %0d, want %0d", k, cordic, true_sine(k));
          end
        end
        max_c = (e > max_c) ? e : max_c;
        sq_c += real'(e) * real'(e);
        if ((fd != 0) && (k % 64 == 0)) begin
          $fwrite(fd, "%0d,%0d,%0d,%0d\n", k, true_sine(k), cordic, table_value(k));
        end
      end
    end
    if (fd != 0) begin
      $fclose(fd);
    end
    if (max_t > 101) begin
      errors++;
      $display("ERROR: sine_rom: %0d off the true sine, want 101 or less", max_t);
    end
    $display("tb_sine: %0d phases, one a clock: CORDIC (%0d clocks) largest error %0d, RMS %0.2f;",
             N, CORDIC_LAT, max_c, $sqrt(sq_c / real'(N)));
    $display("tb_sine: table (%0d clocks) largest error %0d, RMS %0.2f (of 32767)", SINE_LAT,
             max_t, $sqrt(sq_t / real'(N)));
    $display("%s: tb_sine", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_sine

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 15: soundbeeps
// -----------------------------------------------------------------------------
