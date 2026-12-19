// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 5, bench: the envelope alone, against Nuked-OPL3 itself.
// A second Nuked chip in opl3_ref.cpp gets random register writes. Each
// sample, the bench reads its registers back per slot, drives them into
// opl3_env, and lets Nuked make the sample. Nuked's eg_out and pg_reset
// for each of the 36 slots are then the expected outputs.
//   - an operator every 2 clocks, as the chip's sweep; the clock between
//     two operators gets random inputs: the block must not care
//   - busy first: a write every sample, so notes restart often. Then one
//     in 8 samples, so slow envelopes run their course
//   - NTS flips half way; the channels' B0 are then written again, as
//     Nuked takes NTS only at such a write
//   - no rhythm, no 4-op: the keys come in as each operator's own
// Each slot: pg_reset checked at p2, env at p3.
//==========================================================================

module tb_opl3_env
  import opl3_regs_pkg::*;
#(
    parameter int N = 40000  // samples
);

  import "DPI-C" function void ref_env_open();
  import "DPI-C" function void ref_env_write(input int reg9, input int data);
  import "DPI-C" function void ref_env_sample();
  import "DPI-C" function int ref_env_regs(input int slot);
  import "DPI-C" function int ref_env_note(input int slot);
  import "DPI-C" function int ref_env_key(input int slot);
  import "DPI-C" function int ref_env_nts();
  import "DPI-C" function int ref_env_dam();
  import "DPI-C" function int ref_env_out(input int slot);
  import "DPI-C" function int ref_env_reset(input int slot);

  localparam int DELAY = 3;  // p0 to p3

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
  logic      op_en = 1'b0;
  op_id_t    op = '0;
  env_regs_t regs = '0;
  note_t     note = '0;
  logic      kon = 1'b0;
  logic      nts = 1'b0;
  logic      dam = 1'b0;
  logic      pg_reset_p2;
  env_t      env_p3;

  opl3_env u_env (
      .clk         (clk),
      .srst_n      (srst_n),
      .ce          (1'b1),
      .op_en       (op_en),
      .op          (op),
      .regs        (regs),
      .note        (note),
      .kon         (kon),
      .nts         (nts),
      .dam         (dam),
      .pg_reset_p2 (pg_reset_p2),
      .env_p3      (env_p3)
  );

  //--------------------------------------
  // The test
  //--------------------------------------
  typedef struct {
    int sample;
    int slot;
    int env;
    int rst;
  } check_t;

  check_t pend [DELAY];  // the operators in the pipe: [i] went in i clocks ago
  bit     due  [DELAY];
  int     errors = 0;
  int     checks = 0;
  int     restarts = 0;
  int     louder = 0;  // slots under 0x100: the attack and decay ran
  int     silent = 0;

  // a clock: check what is due now, then drive the next p0 (or noise)
  task automatic step(input bit en, input check_t c);
    @(negedge clk);
    if (due[1] && (int'(pg_reset_p2) != pend[1].rst)) begin
      errors++;
      if (errors <= 10) begin
        $display("ERROR: sample %0d, slot %0d: pg_reset %0d, want %0d", pend[1].sample,
                 pend[1].slot, pg_reset_p2, pend[1].rst);
      end
    end
    if (due[DELAY-1]) begin
      checks++;
      if (int'(env_p3) != pend[DELAY-1].env) begin
        errors++;
        if (errors <= 10) begin
          $display("ERROR: sample %0d, slot %0d: env %0d, want %0d", pend[DELAY-1].sample,
                   pend[DELAY-1].slot, env_p3, pend[DELAY-1].env);
        end
      end
    end
    for (int i = DELAY - 1; i > 0; i--) begin
      pend[i] = pend[i-1];
      due[i]  = due[i-1];
    end
    op_en = en;
    if (en) begin
      op      = op_id_t'({1'(c.slot / OPERATORS), 5'(c.slot % OPERATORS)});
      regs    = env_regs_t'(ref_env_regs(c.slot));
      note    = note_t'(ref_env_note(c.slot));
      kon     = 1'(ref_env_key(c.slot));
      pend[0] = c;
    end
    else begin  // the other clock: noise on every operator input
      op   = op_id_t'($urandom);
      regs = env_regs_t'($urandom);
      note = note_t'($urandom);
      kon  = 1'($urandom);
    end
    due[0] = en;
  endtask

  // a slot's register offset: 0..5, 8..13, 16..21
  function automatic int slot_reg(input int s);
    return s + 2 * (s / 6);
  endfunction

  int b0 [BANKS][CHANNELS];  // the B0 bytes as written, to write them again

  task automatic random_write();
    int b, r;
    b = $urandom % BANKS;
    r = $urandom % 10;
    if (r < 4) begin  // an operator: 20, 40, 60 or 80
      ref_env_write(b << 8 | (8'h20 + 8'h20 * ($urandom % 4)) + slot_reg($urandom % OPERATORS),
                    $urandom % 256);
    end
    else if (r < 6) begin
      ref_env_write(b << 8 | 8'ha0 + $urandom % CHANNELS, $urandom % 256);
    end
    else if (r < 9) begin  // key, block, F-number's top bits
      int c;
      c        = $urandom % CHANNELS;
      b0[b][c] = $urandom % 64;
      ref_env_write(b << 8 | 8'hb0 + c, b0[b][c]);
    end
    else begin  // DAM, DVB; no rhythm
      ref_env_write(9'h0bd, $urandom % 256 & 8'hc0);
    end
  endtask

  initial begin : tests
    for (int i = 0; i < DELAY; i++) begin
      due[i] = 1'b0;
    end
    ref_env_open();
    ref_env_write(9'h105, 1);  // OPL3 mode
    for (int b = 0; b < BANKS; b++) begin
      for (int c = 0; c < CHANNELS; c++) begin
        b0[b][c] = 0;
      end
    end
    #1ns srst_n = 1'b0;
    repeat (4) @(negedge clk);
    srst_n = 1'b1;

    for (int s = 0; s < N; s++) begin
      if ((s < N / 4) || ($urandom % 8 == 0)) begin
        random_write();
      end
      if (s == N / 2) begin  // NTS flips; Nuked takes it at the next B0
        ref_env_write(9'h008, (ref_env_nts() == 0) ? 8'h40 : 8'h00);
        for (int b = 0; b < BANKS; b++) begin
          for (int c = 0; c < CHANNELS; c++) begin
            ref_env_write(b << 8 | 8'hb0 + c, b0[b][c]);
          end
        end
      end
      // the chip-wide inputs hold for the whole sweep
      @(negedge clk);
      nts = 1'(ref_env_nts());
      dam = 1'(ref_env_dam());
      // Nuked makes the sample; its registers stay as they were
      ref_env_sample();
      for (int k = 0; k < SLOTS; k++) begin
        check_t c;
        c = '{s, k, ref_env_out(k), ref_env_reset(k)};
        restarts += c.rst;
        louder += int'(c.env < 'h100);
        silent += int'(c.env >= 'h1ff);
        step(1'b1, c);
        step(1'b0, c);
      end
      repeat (DELAY + 1) step(1'b0, pend[0]);
    end

    $display("tb_opl3_env: %0d samples, %0d checks, %0d errors", N, checks, errors);
    $display("tb_opl3_env: %0d key-ons, %0d slot samples under 0x100, %0d at 0x1ff or more",
             restarts, louder, silent);
    $display("%s: tb_opl3_env", (errors == 0 && checks == N * SLOTS) ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_opl3_env
