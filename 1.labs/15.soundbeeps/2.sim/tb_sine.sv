// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 15, bench: the sine, five ways, against the true one. Every one of
// the 65 536 phases of 16 bits goes into each; each sine that comes out is
// checked:
//   - cordic_sine (pipelined): a new phase every clock, its sine
//     CORDIC_LAT clocks later, within 2 of round(32767 sin)
//   - cordic_sine_rolled: each phase as soon as it is free (every 17
//     clocks), CORDIC_LAT clocks later, exactly cordic_sine's sine
//   - cordic_sine_serial: 16 side by side, each every 16th phase; free
//     again 379 clocks after a start, the sine after 380: exactly
//     cordic_sine's
//   - sine_rom: a new phase every clock, SINE_LAT clocks later, exactly its
//     table's value, round(32767 sin(2 pi (i + 0.5) / 1024)) for the
//     phase's 1024th i; within 101 of the true sine (half a table step:
//     32767 x pi / 1024)
//   - sine_interp: a new phase every clock, INTERP_LAT clocks later,
//     exactly its straight line between two points (interp_value); within
//     2 of the true sine
//   - cordic_rotate: every phase as an angle, each with a length a from
//     -32767 to 32767, as soon as it is free (every 24 clocks); x and y
//     ROTATE_LAT clocks later, within 3 of round(a cos) and round(a sin)
// It prints each one's largest and RMS error, for the README's table.
// TRACE=1: sine.csv, the first period's phases, the true sine, the sines.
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
  logic signed [15:0] interp;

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
      .phase  (phase[31:22]),
      .sine   (table_sine)
  );

  sine_interp u_interp (
      .clk    (clk),
      .srst_n (1'b1),
      .phase  (phase[31:12]),
      .sine   (interp)
  );

  // the rolled CORDIC: a phase at a time, the next as soon as it is free
  logic               srst_n = 1'b0;
  logic               r_start = 1'b0;
  logic        [19:0] r_phase = '0;
  logic               r_busy;
  logic               r_done;
  logic signed [15:0] rolled;

  cordic_sine_rolled u_rolled (
      .clk    (clk),
      .srst_n (srst_n),
      .start  (r_start),
      .phase  (r_phase),
      .busy   (r_busy),
      .done   (r_done),
      .sine   (rolled)
  );

  localparam int N = 65536;
  localparam int SINE_LAT = 2;  // sine_rom: its ROM, then the sign
  localparam int INTERP_LAT = 3;  // sine_interp: its ROM, the multiply, the add
  localparam int ROLLED_EVERY = CORDIC_N + 1;  // the rolled one: a start every 17 clocks
  // the serial one: 18 passes (the load, the 16 steps, the rounding) of 21
  // clocks, a bit a clock; then the sine
  localparam int CORDIC_SERIAL_LAT = (CORDIC_N + 2) * ANGLE_W + 2;  // 380
  localparam int SERIAL_EVERY = CORDIC_SERIAL_LAT - 1;  // a start every 379 clocks
  localparam int SN = 16;  // serial CORDICs side by side
  // cordic_rotate: 5 passes for the gain, then cordic_sine_rolled's
  localparam int ROTATE_LAT = 5 + CORDIC_LAT;  // 23
  localparam int ROTATE_EVERY = ROTATE_LAT + 1;  // a start every 24 clocks
  localparam real PI = 3.14159265358979;

  int  pipe_out[N];  // the pipelined CORDIC's sine of each phase
  int  pipe_n = 0;  // ... known up to here
  int  rolled_n = 0;  // the rolled one's sines checked
  int  rolled_err = 0;
  int  serial_n = 0;  // the serial ones' sines checked
  int  serial_err = 0;
  int  errors = 0;
  int  max_c = 0;
  int  max_t = 0;
  int  max_i = 0;
  real sq_c = 0.0;
  real sq_t = 0.0;
  real sq_i = 0.0;
  int  fd = 0;

  function automatic int true_sine(input int k);  // phase k / 65536 of a turn
    return int'($rtoi($floor(32767.0 * $sin(2.0 * PI * real'(k) / real'(N)) + 0.5)));
  endfunction

  function automatic int table_value(input int k);  // the table's entry for phase k
    int i;
    i = k >> 6;  // the 1024th of a turn
    return int'($rtoi($floor(32767.0 * $sin(2.0 * PI * (real'(i) + 0.5) / 1024.0) + 0.5)));
  endfunction

  // sine_interp's points: round(32767 sin(2 pi j / 1024))
  function automatic int point(input int j);
    return int'($rtoi($floor(32767.0 * $sin(2.0 * PI * real'(j) / 1024.0) + 0.5)));
  endfunction

  // sine_interp's sine of phase k: the line from point j towards j + 1
  function automatic int interp_value(input int k);
    int p, j, f, s;
    p = k << 4;  // the phase, 20 bits
    j = (p >> 10) & 255;
    f = p & 1023;
    if (((p >> 18) & 1) == 1) begin  // going down: read backwards
      j = 255 - j;
      f = 1024 - f;
    end
    s = point(j) + (((point(j + 1) - point(j)) * f + 512) >> 10);
    return (((p >> 19) & 1) == 1) ? -s : s;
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

  // the rolled CORDIC: each phase started as soon as busy is low, its sine
  // CORDIC_LAT clocks later, the pipelined one's exactly; the starts
  // ROLLED_EVERY clocks apart
  int now = 0;  // clocks since the start
  int started[N];  // the clock of each phase's start
  always @(posedge clk) begin
    now <= now + 1;
  end

  initial begin : rolled_feed
    repeat (2) @(negedge clk);
    srst_n = 1'b1;
    for (int k = 0; k < N; k++) begin
      while (r_busy == 1'b1) begin
        @(negedge clk);
      end
      r_phase    = 20'(k) << 4;  // phase k / 65536 of a turn, as the pipeline's
      r_start    = 1'b1;
      started[k] = now;
      if ((k > 0) && (started[k] - started[k-1] != ROLLED_EVERY) && (rolled_err++ < 5)) begin
        $display("ERROR: cordic_sine_rolled, phase %0d: %0d clocks after the last, want %0d",
                 k, started[k] - started[k-1], ROLLED_EVERY);
      end
      @(negedge clk);
      r_start = 1'b0;
    end
  end : rolled_feed

  initial begin : rolled_check
    for (int k = 0; k < N; k++) begin
      do begin
        @(negedge clk);
      end while (r_done == 1'b0);
      if ((now - started[k] != CORDIC_LAT) && (rolled_err++ < 5)) begin
        $display("ERROR: cordic_sine_rolled, phase %0d: its sine after %0d clocks, want %0d", k,
                 now - started[k], CORDIC_LAT);
      end
      wait (pipe_n > k);
      if ((int'(rolled) != pipe_out[k]) && (rolled_err++ < 5)) begin
        $display("ERROR: cordic_sine_rolled, phase %0d: %0d, the pipelined one %0d", k, rolled,
                 pipe_out[k]);
      end
      rolled_n = k + 1;
    end
  end : rolled_check

  // the serial CORDIC: 16 side by side, each every 16th phase (one alone
  // would take 25 million clocks). A start; busy falls SERIAL_EVERY clocks
  // later, done CORDIC_SERIAL_LAT; the pipelined one's sine exactly
  for (genvar u = 0; u < SN; u++) begin : g_serial
    logic               s_start = 1'b0;
    logic        [19:0] s_phase = '0;
    logic               s_busy;
    logic               s_done;
    logic signed [15:0] s_sine;
    int                 s_at;  // the clock of the start

    cordic_sine_serial u_serial (
        .clk    (clk),
        .srst_n (srst_n),
        .start  (s_start),
        .phase  (s_phase),
        .busy   (s_busy),
        .done   (s_done),
        .sine   (s_sine)
    );

    initial begin : serial_run
      repeat (3) @(negedge clk);
      for (int k = u; k < N; k += SN) begin
        s_phase = 20'(k) << 4;  // held until the next start
        s_start = 1'b1;
        s_at    = now;
        @(negedge clk);
        s_start = 1'b0;
        while (s_busy == 1'b1) begin
          @(negedge clk);
        end
        if ((now - s_at != SERIAL_EVERY) && (serial_err++ < 5)) begin
          $display("ERROR: cordic_sine_serial, phase %0d: free after %0d clocks, want %0d", k,
                   now - s_at, SERIAL_EVERY);
        end
        do begin
          @(negedge clk);
        end while (s_done == 1'b0);
        if ((now - s_at != CORDIC_SERIAL_LAT) && (serial_err++ < 5)) begin
          $display("ERROR: cordic_sine_serial, phase %0d: its sine after %0d clocks, want %0d",
                   k, now - s_at, CORDIC_SERIAL_LAT);
        end
        wait (pipe_n > k);
        if ((int'(s_sine) != pipe_out[k]) && (serial_err++ < 5)) begin
          $display("ERROR: cordic_sine_serial, phase %0d: %0d, the pipelined one %0d", k, s_sine,
                   pipe_out[k]);
        end
        serial_n++;
      end
    end : serial_run
  end : g_serial

  // cordic_rotate: angle k, length a(k) (all signs and sizes; every 8th
  // the full 32767): x = a cos, y = a sin
  logic               t_start = 1'b0;
  logic signed [15:0] t_a = '0;
  logic        [19:0] t_angle = '0;
  logic               t_busy;
  logic               t_done;
  logic signed [15:0] t_x;
  logic signed [15:0] t_y;
  int                 rot_n = 0;
  int                 rot_err = 0;
  int                 max_rx = 0;
  int                 max_ry = 0;
  real                sq_r = 0.0;

  cordic_rotate u_rotate (
      .clk    (clk),
      .srst_n (srst_n),
      .start  (t_start),
      .a      (t_a),
      .angle  (t_angle),
      .busy   (t_busy),
      .done   (t_done),
      .x      (t_x),
      .y      (t_y)
  );

  function automatic int rot_len(input int k);
    return ((k % 8) == 0) ? 32767 : ((k * 7919) % 65535) - 32767;
  endfunction

  function automatic int rot_want(input int a, input int k, input bit sin_not_cos);
    real t;
    t = 2.0 * PI * real'(k) / real'(N);
    return int'($rtoi($floor(real'(a) * (sin_not_cos ? $sin(t) : $cos(t)) + 0.5)));
  endfunction

  initial begin : rotate_run
    int at, ex, ey;
    repeat (3) @(negedge clk);
    for (int k = 0; k < N; k++) begin
      t_a     = 16'(rot_len(k));
      t_angle = 20'(k) << 4;
      t_start = 1'b1;
      at      = now;
      @(negedge clk);
      t_start = 1'b0;
      do begin
        @(negedge clk);
      end while (t_done == 1'b0);
      if ((now - at != ROTATE_LAT) && (rot_err++ < 5)) begin
        $display("ERROR: cordic_rotate, angle %0d: x and y after %0d clocks, want %0d", k,
                 now - at, ROTATE_LAT);
      end
      ex = iabs(int'(t_x) - rot_want(rot_len(k), k, 1'b0));
      ey = iabs(int'(t_y) - rot_want(rot_len(k), k, 1'b1));
      if (((ex > 3) || (ey > 3)) && (rot_err++ < 5)) begin
        $display("ERROR: cordic_rotate, a %0d, angle %0d: x %0d, y %0d, want %0d, %0d",
                 rot_len(k), k, t_x, t_y, rot_want(rot_len(k), k, 1'b0),
                 rot_want(rot_len(k), k, 1'b1));
      end
      if (t_busy == 1'b1) begin  // free when done: the next start every ROTATE_EVERY
        rot_err++;
        $display("ERROR: cordic_rotate, angle %0d: still busy at done", k);
      end
      max_rx = (ex > max_rx) ? ex : max_rx;
      max_ry = (ey > max_ry) ? ey : max_ry;
      sq_r += real'(ex) * real'(ex) + real'(ey) * real'(ey);
      rot_n = k + 1;
    end
  end : rotate_run

  // the sines, each its latency after its phase
  initial begin : check
    int k, e;
    if (TRACE) begin
      fd = $fopen("sine.csv", "w");
      $fwrite(fd, "k,true,cordic,table,interp\n");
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
      // the interpolated table's sine of phase t - INTERP_LAT
      k = t - INTERP_LAT;
      if ((k >= 0) && (k < N)) begin
        if (int'(interp) != interp_value(k)) begin
          errors++;
          if (errors <= 5) begin
            $display("ERROR: sine_interp, phase %0d: %0d, want %0d", k, interp, interp_value(k));
          end
        end
        e = iabs(int'(interp) - true_sine(k));
        max_i = (e > max_i) ? e : max_i;
        sq_i += real'(e) * real'(e);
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
        pipe_out[k] = int'(cordic);
        pipe_n      = k + 1;
        if ((fd != 0) && (k % 64 == 0)) begin
          $fwrite(fd, "%0d,%0d,%0d,%0d,%0d\n", k, true_sine(k), cordic, table_value(k),
                  interp_value(k));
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
    if (max_i > 2) begin
      errors++;
      $display("ERROR: sine_interp: %0d off the true sine, want 2 or less", max_i);
    end
    wait (rolled_n == N);  // the rolled one is 17 times slower
    wait (serial_n == N);  // the serial ones 379 times, 16 of them
    wait (rot_n == N);
    errors += rolled_err + serial_err + rot_err;
    $display("tb_sine: rolled CORDIC: %0d phases, a start every %0d clocks, %0d to the sine;",
             N, ROLLED_EVERY, CORDIC_LAT);
    $display("tb_sine: rolled CORDIC: %0d errors against the pipelined one", rolled_err);
    $display("tb_sine: serial CORDIC: %0d phases, a start every %0d clocks, %0d to the sine;",
             N, SERIAL_EVERY, CORDIC_SERIAL_LAT);
    $display("tb_sine: serial CORDIC: %0d errors against the pipelined one", serial_err);
    $display("tb_sine: cordic_rotate: %0d angles and lengths, a start every %0d clocks, %0d to x, y;",
             N, ROTATE_EVERY, ROTATE_LAT);
    $display("tb_sine: cordic_rotate: largest error a cos %0d, a sin %0d, RMS %0.2f, %0d errors",
             max_rx, max_ry, $sqrt(sq_r / real'(2 * N)), rot_err);
    $display("tb_sine: %0d phases, one a clock: CORDIC (%0d clocks) largest error %0d, RMS %0.2f;",
             N, CORDIC_LAT, max_c, $sqrt(sq_c / real'(N)));
    $display("tb_sine: table (%0d clocks) largest error %0d, RMS %0.2f;", SINE_LAT, max_t,
             $sqrt(sq_t / real'(N)));
    $display("tb_sine: table + line (%0d clocks) largest error %0d, RMS %0.2f (of 32767)",
             INTERP_LAT, max_i, $sqrt(sq_i / real'(N)));
    $display("%s: tb_sine", errors == 0 ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog  // a hung block: the run ends in 14 ms
    #(1s);
    $display("ERROR: timeout");
    $display("FAIL: tb_sine");
    $finish;
  end

endmodule : tb_sine

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 15: soundbeeps
// -----------------------------------------------------------------------------
