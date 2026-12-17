// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 3: the phase generator and the vibrato. Each operator has
//   a phase accumulator. Each sample, it adds the operator's step:
//
//     f     = F-number, +- the vibrato
//     base  = (f << block) >> 1
//     step  = (base x MULT_X2) >> 1         MULT_X2: 1, 2, 4 .. 30
//     acc   = acc + step, or 0 + step after a key-on
//     phase = acc's top 10 bits: 1024 steps a turn of the sine
//
//   Vibrato: a triangle of 8 steps, one step every 1024 samples (6.1 Hz).
//   Its size is F-number's top 3 bits, halved on the slopes, halved again
//   when BD's DVB is 0.
//
//   As Nuked-OPL3's OPL3_PhaseGenerate. Derived from opl3_fpga's
//   calc_phase_inc.sv, vibrato.sv and phase_generator.sv (Greg Taylor),
//   which this one block replaces.
//
//   Timing: the operator sweep starts an operator every 2 clocks. op_en
//   marks its first clock, p0. The phase comes out at p2, as upstream's.
//     p0  read the accumulator; f and base from the registers
//     p1  step = base x MULT_X2 / 2
//     p2  the phase out; the new accumulator written back
//==========================================================================

module opl3_phase
  import opl3_regs_pkg::*;
(
    input  logic   clk,          //i
    input  logic   srst_n,       //i
    input  logic   op_en,        //i an operator's first clock: p0
    input  op_id_t op,           //i which one, at p0
    input  pitch_t pitch,        //i its registers, at p0
    input  logic   dvb,          //i BD bit 6: vibrato depth
    input  logic   pg_reset_p2,  //i a key-on: the phase starts again
    output phase_t phase_p2      //o the phase for this sample
);

  localparam int F_W    = FNUM_W + 1;      // f: F-number plus vibrato, up to 1030
  localparam int SH_W   = F_W + 7;         // f << block: block is at most 7
  localparam int BASE_W = SH_W - 1;        // >> 1
  localparam int PROD_W = ACC_W + 1;       // base x MULT_X2, before the >> 1
  localparam int VIB_W  = 13;              // samples: 8 vibrato steps of 1024

  // MULT, times 2: 1/2, 1, 2, 3 .. 10, 10, 12, 12, 15, 15
  function automatic logic [4:0] mult_x2(input logic [3:0] mult);
    unique case (mult)
      4'h0:    return 5'd1;
      4'hb:    return 5'd20;
      4'hd:    return 5'd24;
      4'he,
      4'hf:    return 5'd30;
      default: return {mult, 1'b0};  // 1..a, c: 2 x MULT
    endcase
  endfunction

  //--------------------------------------
  // The vibrato's position: counts samples, as Nuked's timer
  //--------------------------------------
  logic [VIB_W-1:0] samples;
  logic [      2:0] vib_pos;  // 0, +1/2, +1, +1/2, 0, -1/2, -1, -1/2

  assign vib_pos = samples[VIB_W-1-:3];

  // the last operator of a sample: the next sample takes the new position
  always_ff @(negedge srst_n or posedge clk) begin : _vib_count
    if (srst_n == 1'b0) begin
      samples <= '0;
    end
    else if ((op_en == 1'b1) && (op == OP_LAST)) begin
      samples <= samples + 1'b1;
    end
  end : _vib_count

  //--------------------------------------
  // p0: f with the vibrato, then the octave
  //--------------------------------------
  logic [      2:0] vib;   // how far the vibrato bends F-number
  logic [  F_W-1:0] f;
  logic [BASE_W-1:0] base;

  always_comb begin : _p0
    vib = pitch.fnum[FNUM_W-1-:3];
    if (vib_pos[1:0] == 2'd0) begin
      vib = '0;
    end
    else if (vib_pos[0] == 1'b1) begin  // the slopes: half
      vib = vib >> 1;
    end
    if (dvb == 1'b0) begin  // 7 cents, not 14
      vib = vib >> 1;
    end

    f = F_W'(pitch.fnum);
    if (pitch.vib == 1'b1) begin
      // one adder: + vib, or + its negative on the way down
      f = f + ((vib_pos[2] == 1'b1) ? -F_W'(vib) : F_W'(vib));
    end
    base = BASE_W'(SH_W'(f) << pitch.block >> 1);
  end : _p0

  //--------------------------------------
  // p1: the step. p2: the phase, and the accumulator back
  //--------------------------------------
  typedef struct packed {
    logic   en;
    op_id_t op;
  } stage_t;

  stage_t     [2:1] st;     // the operator at p1, p2
  logic [BASE_W-1:0] base_p1;
  logic [       4:0] mult_p1;
  phase_acc_t        step_p2;

  always_ff @(negedge srst_n or posedge clk) begin : _stages
    if (srst_n == 1'b0) begin
      st <= '0;
    end
    else begin
      st[1] <= '{en: op_en, op: op};
      st[2] <= st[1];
    end
  end : _stages

  always_ff @(posedge clk) begin : _step
    base_p1 <= base;
    mult_p1 <= mult_x2(pitch.mult);
    step_p2 <= ACC_W'((PROD_W'(base_p1) * mult_p1) >> 1);
  end : _step

  //--------------------------------------
  // The accumulators: a RAM of 64 words, one per {bank, op}. Read at p0,
  // out at p2; written at p2
  //--------------------------------------
  phase_acc_t acc_ram [2 ** $bits(op_id_t)];
  phase_acc_t acc_p1;
  phase_acc_t acc_p2;
  phase_acc_t acc_new;

  // a key-on: from 0. Nuked-OPL3 adds the step to it too
  assign acc_new  = ((pg_reset_p2 == 1'b1) ? '0 : acc_p2) + step_p2;
  assign phase_p2 = acc_p2[ACC_W-1-:PHASE_W];

  // starts at 0, as Nuked-OPL3 after its reset
  initial begin
    for (int i = 0; i < 2 ** $bits(op_id_t); i++) begin
      acc_ram[i] = '0;
    end
  end

  // a plain always: the RAM rule, the initial block writes acc_ram too
  always @(posedge clk) begin : _acc_ram
    if (st[2].en == 1'b1) begin
      acc_ram[st[2].op] <= acc_new;
    end
    acc_p1 <= acc_ram[op];
  end : _acc_ram

  always_ff @(posedge clk) begin : _acc_out
    acc_p2 <= acc_p1;
  end : _acc_out

endmodule : opl3_phase
