// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 3, bench: the phase generator alone. The expected phase
// comes from Nuked-OPL3's OPL3_PhaseGenerate, retyped here in SV:
//   - a sweep a sample: 36 operators, one every 2 clocks, as the chip's
//   - every operator gets random registers, new every 64 samples: all 16
//     MULTs, all 8 blocks, any F-number, vibrato on or off
//   - BD's DVB random each sample; a key-on now and then
//   - 20 000 samples: the vibrato's 8 steps, twice and more
// Each operator's phase is checked at p2, every sample.
//==========================================================================

module tb_opl3_phase
  import opl3_regs_pkg::*;
#(
    parameter int SAMPLES = 20000
);

  localparam int GAP = 10;  // idle clocks between two sweeps

  logic clk = 1'b0;
  logic srst_n = 1'b1;  // low at 1 ns: the reset needs an edge

  initial begin
    forever begin
      #14.286ns clk = ~clk;  // 35 MHz
    end
  end

  //--------------------------------------
  // The block under test
  //--------------------------------------
  logic   op_en = 1'b0;
  op_id_t op = '0;
  pitch_t pitch = '0;
  logic   dvb = 1'b0;
  logic   pg_reset_p2 = 1'b0;
  phase_t phase_p2;

  opl3_phase u_phase (
      .clk         (clk),
      .srst_n      (srst_n),
      .ce          (1'b1),
      .op_en       (op_en),
      .op          (op),
      .pitch       (pitch),
      .dvb         (dvb),
      .pg_reset_p2 (pg_reset_p2),
      .phase_p2    (phase_p2)
  );

  //--------------------------------------
  // The model: Nuked-OPL3's phase generator
  //--------------------------------------
  int unsigned MT[16] = '{1, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 20, 24, 24, 30, 30};

  function automatic int unsigned nuked_step(input pitch_t p, input int sample, input bit d);
    int unsigned f_num;
    int          range;
    int          vibpos;
    int unsigned basefreq;
    f_num = p.fnum;
    if (p.vib) begin
      range  = (p.fnum >> 7) & 7;
      vibpos = (sample >> 10) & 7;
      if ((vibpos & 3) == 0) begin
        range = 0;
      end
      else if (vibpos & 1) begin
        range = range >> 1;
      end
      range = range >> (d ? 0 : 1);  // vibshift
      if (vibpos & 4) begin
        range = -range;
      end
      f_num = f_num + range;
    end
    basefreq = (f_num << p.block) >> 1;
    return (basefreq * MT[p.mult]) >> 1;
  endfunction

  //--------------------------------------
  // The test
  //--------------------------------------
  int errors = 0;
  int checks = 0;

  initial begin : tests
    int unsigned pg       [SLOTS];  // Nuked's pg_phase
    pitch_t      regs     [SLOTS];
    bit          d;
    bit          rst;
    int unsigned want;
    int          k;

    #1ns srst_n = 1'b0;
    for (int i = 0; i < SLOTS; i++) begin
      pg[i] = 0;
    end
    repeat (4) @(negedge clk);
    srst_n = 1'b1;

    for (int s = 0; s < SAMPLES; s++) begin
      if (s % 64 == 0) begin
        for (int i = 0; i < SLOTS; i++) begin
          regs[i] = pitch_t'($urandom);
        end
      end
      d   = 1'($urandom);
      dvb = d;
      // the sweep: operator k's p0 at clock 2k, its p2 at 2k + 2
      for (int c = 0; c < 2 * SLOTS + GAP; c++) begin
        @(negedge clk);
        if ((c >= 2) && (c % 2 == 0) && (c / 2 - 1 < SLOTS)) begin  // p2 of operator k
          k    = c / 2 - 1;
          want = (pg[k] >> 9) & 32'h3ff;
          checks++;
          if (phase_p2 !== phase_t'(want)) begin
            errors++;
            if (errors <= 10) begin
              $display("ERROR: sample %0d, operator %0d: phase %h, want %h (pitch %p, dvb %b)",
                       s, k, phase_p2, want, regs[k], d);
            end
          end
          rst         = ($urandom % 200) == 0;
          pg_reset_p2 = rst;
          if (rst) begin
            pg[k] = 0;
          end
          pg[k] += nuked_step(regs[k], s, d);
        end
        else begin
          pg_reset_p2 = 1'b0;
        end
        if ((c % 2 == 0) && (c / 2 < SLOTS)) begin  // p0 of operator k
          k     = c / 2;
          op_en = 1'b1;
          op    = '{bank: 1'(k / OPERATORS), num: 5'(k % OPERATORS)};
          pitch = regs[k];
        end
        else begin
          op_en = 1'b0;
        end
      end
    end

    $display("tb_opl3_phase: %0d samples, %0d checks, %0d errors", SAMPLES, checks, errors);
    // a run that checks nothing fails too
    $display("%s: tb_opl3_phase", (errors == 0 && checks > 0) ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_opl3_phase
