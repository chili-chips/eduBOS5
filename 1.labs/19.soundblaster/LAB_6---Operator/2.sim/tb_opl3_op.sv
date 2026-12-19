// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 6, bench: the operator alone, against Nuked-OPL3 itself.
// A second Nuked chip in opl3_ref.cpp gets random register writes. Each
// sample, the bench reads its registers back per slot, drives them into
// opl3_operator, and lets Nuked make the sample. Nuked's out for each of
// the 36 slots is then the expected output: the phase, the envelope, the
// waveform, FM, feedback, the 4-op connections and the drums, all at once.
//   - an operator every 2 clocks, as the chip's sweep; the clock between
//     two operators gets random inputs: the block must not care
//   - busy first: a write every sample, then one in 8 samples
//   - every operator register, A0, B0, C0, BD (rhythm and the drums), 104
//     (4-op pairs); OPL3 mode, NTS 0
// Each slot: out checked at p6.
//==========================================================================

module tb_opl3_op
  import opl3_regs_pkg::*;
#(
    parameter int N = 20000  // samples
);

  import "DPI-C" function void ref_env_open();
  import "DPI-C" function void ref_env_write(input int reg9, input int data);
  import "DPI-C" function void ref_env_sample();
  import "DPI-C" function int ref_env_regs(input int slot);
  import "DPI-C" function int ref_op_pitch(input int slot);
  import "DPI-C" function int ref_op_ws(input int slot);
  import "DPI-C" function int ref_op_ch(input int slot);
  import "DPI-C" function int ref_op_bd();
  import "DPI-C" function int ref_op_conn();
  import "DPI-C" function int ref_op_out(input int slot);

  localparam int DELAY = 6;  // p0 to p6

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
  logic         op_en = 1'b0;
  op_id_t       op = '0;
  op_regs_t     regs = '0;
  rhythm_regs_t bd = '0;
  logic [  5:0] conn = '0;
  wave_t        out_p6;

  opl3_operator u_op (
      .clk    (clk),
      .srst_n (srst_n),
      .ce     (1'b1),
      .op_en  (op_en),
      .op     (op),
      .regs   (regs),
      .nts    (1'b0),
      .bd     (bd),
      .conn   (conn),
      .out_p6 (out_p6)
  );

  //--------------------------------------
  // The test
  //--------------------------------------
  typedef struct {
    int sample;
    int slot;
    int out;
  } check_t;

  check_t pend [DELAY];  // the operators in the pipe: [i] went in i clocks ago
  bit     due  [DELAY];
  int     errors = 0;
  int     checks = 0;
  int     loud = 0;  // outputs not 0 or -1
  int     drums = 0;  // the hi-hat, snare and cymbal, loud, in rhythm mode
  int     pairs = 0;  // operators in a 4-op pair, loud

  // a clock: check what is due now, then drive the next p0 (or noise)
  task automatic step(input bit en, input check_t c);
    @(negedge clk);
    if (due[DELAY-1]) begin
      checks++;
      if (int'(out_p6) != pend[DELAY-1].out) begin
        errors++;
        if (errors <= 10) begin
          $display("ERROR: sample %0d, slot %0d: out %0d, want %0d", pend[DELAY-1].sample,
                   pend[DELAY-1].slot, out_p6, pend[DELAY-1].out);
        end
      end
    end
    for (int i = DELAY - 1; i > 0; i--) begin
      pend[i] = pend[i-1];
      due[i]  = due[i-1];
    end
    op_en = en;
    if (en) begin
      op         = op_id_t'({1'(c.slot / OPERATORS), 5'(c.slot % OPERATORS)});
      regs.pitch = pitch_t'(ref_op_pitch(c.slot));
      regs.env   = env_regs_t'(ref_env_regs(c.slot));
      regs.ws    = wave_e'(ref_op_ws(c.slot));
      regs.ch    = ch_regs_t'(ref_op_ch(c.slot));
      pend[0]    = c;
    end
    else begin  // the other clock: noise on every operator input
      op   = op_id_t'($urandom);
      regs = op_regs_t'({$urandom, $urandom});
    end
    due[0] = en;
  endtask

  // a slot's register offset: 0..5, 8..13, 16..21
  function automatic int slot_reg(input int s);
    return s + 2 * (s / 6);
  endfunction

  task automatic random_write();
    int b, r, o;
    b = $urandom % BANKS;
    r = $urandom % 16;
    o = slot_reg($urandom % OPERATORS);
    unique case (r)
      0:       ref_env_write(b << 8 | 8'h20 + o, $urandom % 256);
      1:       ref_env_write(b << 8 | 8'h40 + o, $urandom % 256 & 8'hdf);  // TL 0..31
      2:       ref_env_write(b << 8 | 8'h60 + o, $urandom % 256 | 8'h80);  // AR 8..15
      3:       ref_env_write(b << 8 | 8'h80 + o, $urandom % 256);
      4, 5:    ref_env_write(b << 8 | 8'he0 + o, $urandom % 8);
      6, 7:    ref_env_write(b << 8 | 8'ha0 + $urandom % CHANNELS, $urandom % 256);
      8, 9:    ref_env_write(b << 8 | 8'hb0 + $urandom % CHANNELS, $urandom % 64);
      10, 11:  ref_env_write(b << 8 | 8'hc0 + $urandom % CHANNELS, $urandom % 256);
      12, 13:  ref_env_write(9'h0bd, $urandom % 256);  // depths, rhythm, the drums
      14:      ref_env_write(9'h104, $urandom % 64);  // 4-op pairs
      default: ref_env_write(b << 8 | 8'h40 + o, $urandom % 256 & 8'hdf);
    endcase
  endtask

  initial begin : tests
    for (int i = 0; i < DELAY; i++) begin
      due[i] = 1'b0;
    end
    ref_env_open();
    ref_env_write(9'h105, 1);  // OPL3 mode
    #1ns srst_n = 1'b0;
    repeat (4) @(negedge clk);
    srst_n = 1'b1;

    for (int s = 0; s < N; s++) begin
      if ((s < N / 4) || ($urandom % 8 == 0)) begin
        random_write();
      end
      // the chip-wide inputs hold for the whole sweep
      @(negedge clk);
      bd   = rhythm_regs_t'(ref_op_bd());
      conn = 6'(ref_op_conn());
      // Nuked makes the sample; its registers stay as they were
      ref_env_sample();
      for (int k = 0; k < SLOTS; k++) begin
        check_t c;
        int     num;
        c   = '{s, k, ref_op_out(k)};
        num = k % OPERATORS;
        if ((c.out != 0) && (c.out != -1)) begin
          loud++;
          drums += int'(bd.ryt && (k == OP_HH || k == OP_SD || k == OP_TC));
          pairs += int'((num < 12) && conn[3*(k/OPERATORS)+num%3]);
        end
        step(1'b1, c);
        step(1'b0, c);
      end
      repeat (DELAY + 1) step(1'b0, pend[0]);
    end

    $display("tb_opl3_op: %0d samples, %0d checks, %0d errors", N, checks, errors);
    $display("tb_opl3_op: %0d loud outputs; %0d of the noise drums, %0d in 4-op pairs", loud,
             drums, pairs);
    $display("%s: tb_opl3_op", (errors == 0 && checks == N * SLOTS) ? "PASS" : "FAIL");
    $finish;
  end

endmodule : tb_opl3_op
