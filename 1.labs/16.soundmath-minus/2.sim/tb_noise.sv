// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 16, bench: the noise's LFSR (synth_pkg's lfsr_next), step by step
// from its seed:
//   - the sequence: the bits shifted in must follow s[n] = s[n-23] xor
//     s[n-18] (the polynomial x**23 + x**18 + 1), each register equal to
//     the last 23 of those bits; a model of its own, for the first
//     SEQ_STEPS steps
//   - the period: the seed comes back after exactly 2**23 - 1 steps, and
//     the register never holds all zeros (FULL = 0: only the first
//     SEQ_STEPS steps; JanusHDL's short run)
// TRACE=1: noise.csv, the first 4096 noise samples (the SID's 8 bits).
//==========================================================================

module tb_noise
  import synth_pkg::*;
#(
    parameter bit TRACE = 1'b0,
    parameter bit FULL  = 1'b1  // the whole period
);

  localparam int SEQ_STEPS = 100_000;
  localparam int PERIOD    = 2 ** NOISE_W - 1;

  int errors = 0;

  // the noise sample, as the lab takes it: bits 20, 18, 14, 11, 9, 5, 2, 0
  // as the top byte
  function automatic int noise_of(input logic [NOISE_W-1:0] r);
    logic [7:0] b;
    b = {r[20], r[18], r[14], r[11], r[9], r[5], r[2], r[0]};
    return int'($signed({b, 8'h00}));
  endfunction

  initial begin : test
    logic [NOISE_W-1:0] r;
    logic               s[$];  // the bits shifted in, oldest first: the seed's, then each new one
    logic [NOISE_W-1:0] want;
    int                 n, fd, back, ones;
    fd = 0;
    if (TRACE) begin
      fd = $fopen("noise.csv", "w");
      $fwrite(fd, "n,noise\n");
    end

    // the seed's bits, bit 22 the oldest
    r = NOISE_SEED;
    for (int k = NOISE_W - 1; k >= 0; k--) begin
      s.push_back(r[k]);
    end

    // 1. the sequence, against the recurrence
    ones = 0;
    for (n = 1; n <= SEQ_STEPS; n++) begin
      if ((fd != 0) && (n <= 4096)) begin
        $fwrite(fd, "%0d,%0d\n", n - 1, noise_of(r));
      end
      r = lfsr_next(r);
      s.push_back(s[s.size() - 23] ^ s[s.size() - 18]);
      for (int k = 0; k < NOISE_W; k++) begin
        want[k] = s[s.size() - 1 - k];  // bit 0 the newest
      end
      ones += int'(r[0]);
      if (r != want) begin
        errors++;
        if (errors <= 5) begin
          $display("ERROR: step %0d: %h, want %h", n, r, want);
        end
      end
      void'(s.pop_front());
    end
    if (fd != 0) begin
      $fclose(fd);
    end
    $display("tb_noise: %0d steps as x**23 + x**18 + 1 says; %0d ones among the bits shifted in",
             SEQ_STEPS, ones);

    // 2. the period
    if (FULL) begin
      back = 0;
      r    = NOISE_SEED;
      for (n = 1; n <= PERIOD; n++) begin
        r = lfsr_next(r);
        if (r == '0) begin
          errors++;
          $display("ERROR: step %0d: all zeros", n);
          break;
        end
        if (r == NOISE_SEED) begin
          back = n;
          break;
        end
      end
      if (back != PERIOD) begin
        errors++;
        $display("ERROR: the seed back after %0d steps, want %0d", back, PERIOD);
      end
      $display("tb_noise: the seed back after %0d steps: 2**23 - 1, every state but 0", back);
    end
    // a run that checks nothing fails too
    $display("%s: tb_noise", (errors == 0 && SEQ_STEPS > 0 && ones > 0) ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_noise

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 16: soundmath-minus
// -----------------------------------------------------------------------------
