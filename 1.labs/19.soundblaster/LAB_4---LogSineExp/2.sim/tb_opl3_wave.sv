// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 4, bench: the tables and the waveforms alone. The expected
// output is Nuked-OPL3's own: envelope_sin[ws](phase, env), its tables and
// its math, called through DPI-C (opl3_ref.cpp's ref_wave).
//   - an operator every 2 clocks, as the chip's sweep
//   - the clock between two operators gets random inputs: the ROM's
//     other reader must not care
//   - N = 0: every input, 8 waveforms x 1024 phases x 2048 envelopes;
//     N > 0: N random inputs
// Each output is checked at p6, 3 clocks after its p3.
//==========================================================================

module tb_opl3_wave
  import opl3_regs_pkg::*;
#(
    parameter int N = 0
);

  import "DPI-C" function int ref_wave(input int ws, input int phase, input int env);

  localparam int DELAY = 3;  // p3 to p6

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
  logic   op_en_p3 = 1'b0;
  phase_t phase_p3 = '0;
  wave_e  ws_p3 = WS_SINE;
  env_t   env_p3 = '0;
  wave_t  out_p6;

  opl3_wave u_wave (
      .clk      (clk),
      .srst_n   (srst_n),
      .ce       (1'b1),
      .op_en_p3 (op_en_p3),
      .phase_p3 (phase_p3),
      .ws_p3    (ws_p3),
      .env_p3   (env_p3),
      .out_p6   (out_p6)
  );

  //--------------------------------------
  // The test
  //--------------------------------------
  typedef struct {
    int ws;
    int phase;
    int env;
    int want;
  } check_t;

  check_t pend [DELAY];  // the operators in the pipe: [i] went in i clocks ago
  bit     due  [DELAY];
  int     errors = 0;
  int     checks = 0;
  int     inputs;

  // a clock: check the output due now, then drive the next p3 (or noise)
  task automatic step(input bit en, input int ws, input int phase, input int env);
    @(negedge clk);
    if (due[DELAY-1]) begin
      checks++;
      if (int'(out_p6) != pend[DELAY-1].want) begin
        errors++;
        if (errors <= 10) begin
          $display("ERROR: ws %0d, phase %0d, env %0d: out %0d, want %0d", pend[DELAY-1].ws,
                   pend[DELAY-1].phase, pend[DELAY-1].env, out_p6, pend[DELAY-1].want);
        end
      end
    end
    for (int i = DELAY - 1; i > 0; i--) begin
      pend[i] = pend[i-1];
      due[i]  = due[i-1];
    end
    op_en_p3 = en;
    if (en) begin
      ws_p3    = wave_e'(ws);
      phase_p3 = phase_t'(phase);
      env_p3   = env_t'(env);
      pend[0]  = '{ws, phase, env, ref_wave(ws, phase, env)};
    end
    else begin  // the other clock: noise on every input
      ws_p3    = wave_e'($urandom);
      phase_p3 = phase_t'($urandom);
      env_p3   = env_t'($urandom);
    end
    due[0] = en;
  endtask

  initial begin : tests
    for (int i = 0; i < DELAY; i++) begin
      due[i] = 1'b0;
    end
    #1ns srst_n = 1'b0;
    repeat (4) @(negedge clk);
    srst_n = 1'b1;

    if (N == 0) begin
      inputs = 8 * (2 ** PHASE_W) * (2 ** ENV_W);
      for (int ws = 0; ws < 8; ws++) begin
        for (int env = 0; env < 2 ** ENV_W; env++) begin
          for (int ph = 0; ph < 2 ** PHASE_W; ph++) begin
            step(1'b1, ws, ph, env);
            step(1'b0, 0, 0, 0);
          end
        end
      end
    end
    else begin
      inputs = N;
      for (int i = 0; i < N; i++) begin
        step(1'b1, $urandom % 8, $urandom % (2 ** PHASE_W), $urandom % (2 ** ENV_W));
        step(1'b0, 0, 0, 0);
      end
    end
    repeat (DELAY + 1) step(1'b0, 0, 0, 0);

    $display("tb_opl3_wave: %0d inputs, %0d checks, %0d errors", inputs, checks, errors);
    $display("%s: tb_opl3_wave", (errors == 0 && checks == inputs) ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_opl3_wave
