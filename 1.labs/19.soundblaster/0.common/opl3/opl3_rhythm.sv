// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 6: the drums' phases. Rhythm mode (BD bit 5) turns
//   channels 6, 7, 8 of bank 0 into five drums:
//     bass drum   channel 6, an FM pair as any other
//     tom-tom     channel 8's first operator, a plain sine
//     hi-hat      channel 7's first: noise and two phases, mixed
//     snare drum  channel 7's second: noise and the hi-hat's phase
//     top cymbal  channel 8's second: the two phases, no noise
//
//   The metal sound comes from bits of two phases, the hi-hat's and the
//   cymbal's, XORed: a square wave with odd steps. The noise is a 23-bit
//   LFSR that moves every operator slot, 36 times a sample.
//
//   The hi-hat, the snare and the cymbal get a phase of a few fixed
//   values: a quarter or a half turn, picked by those bits.
//
//   As Nuked-OPL3's OPL3_PhaseGenerate, rhythm part. Derived from
//   opl3_fpga's calc_rhythm_phase.sv (Greg Taylor). Fixed against it:
//   the noise moves every slot, with Nuked's taps (upstream: once a sample,
//   another polynomial); the cymbal's bits are kept only in rhythm mode.
//
//   Timing: all at p2, the stage opl3_phase puts the phase out. Nothing
//   comes back: the phase out is combinational, for opl3_operator's p2 adder.
//==========================================================================

module opl3_rhythm
  import opl3_regs_pkg::*;
(
    input  logic   clk,       //i
    input  logic   srst_n,    //i
    input  logic   ce,        //i clock enable
    input  logic   en_p2,     //i an operator's p2
    input  op_id_t op_p2,     //i which one
    input  logic   ryt,       //i BD bit 5: rhythm mode
    input  phase_t phase_p2,  //i its phase, from opl3_phase
    output phase_t out_p2     //o its phase, or its drum's
);

  localparam int NOISE_W = 23;

  //--------------------------------------
  // The noise: Fibonacci, taps 14 and 0. One step a slot
  //--------------------------------------
  logic [NOISE_W-1:0] noise;

  always_ff @(negedge srst_n or posedge clk) begin : _noise
    if (srst_n == 1'b0) begin
      noise <= NOISE_W'(1);
    end
    else if ((ce == 1'b1) && (en_p2 == 1'b1)) begin
      noise <= {noise[14] ^ noise[0], noise[NOISE_W-1:1]};
    end
  end : _noise

  //--------------------------------------
  // The phase bits the drums share: the hi-hat's (operator 13) always,
  // the cymbal's (17) in rhythm mode. Each slot uses its own bits of this
  // sample; the other's as last kept
  //--------------------------------------
  typedef struct packed {
    logic b8;  // [3]   the snare's
    logic b7;  // [2]
    logic b3;  // [1]
    logic b2;  // [0]
  } hh_bits_t;

  typedef struct packed {
    logic b5;  // [1]
    logic b3;  // [0]
  } tc_bits_t;

  logic     bank0;
  logic     at_hh;
  logic     at_tc;
  hh_bits_t hh_kept;
  tc_bits_t tc_kept;
  hh_bits_t hh;
  tc_bits_t tc;

  assign bank0 = en_p2 & (op_p2.bank == 1'b0);
  assign at_hh = bank0 & (op_p2.num == OP_HH);
  assign at_tc = bank0 & (op_p2.num == OP_TC);

  always_ff @(negedge srst_n or posedge clk) begin : _kept
    if (srst_n == 1'b0) begin
      hh_kept <= '0;
      tc_kept <= '0;
    end
    else if (ce == 1'b1) begin
      if (at_hh == 1'b1) begin
        hh_kept <= hh;
      end
      if ((at_tc == 1'b1) && (ryt == 1'b1)) begin
        tc_kept <= tc;
      end
    end
  end : _kept

  assign hh = (at_hh == 1'b1)         ? hh_bits_t'({phase_p2[8:7], phase_p2[3:2]}) : hh_kept;
  assign tc = ((at_tc & ryt) == 1'b1) ? tc_bits_t'({phase_p2[5], phase_p2[3]})     : tc_kept;

  //--------------------------------------
  // The drums' phases: bit 9 the half, the rest a fixed point in it
  //--------------------------------------
  logic metal;  // the XOR of the two phases
  logic hiss;  // the noise's lowest bit

  assign metal = (hh.b2 ^ hh.b7) | (hh.b3 ^ tc.b5) | (tc.b3 ^ tc.b5);
  assign hiss  = noise[0];

  always_comb begin : _drums
    out_p2 = phase_p2;
    if ((bank0 == 1'b1) && (ryt == 1'b1)) begin
      unique case (op_p2.num)
        OP_HH:   out_p2 = {metal, ((metal ^ hiss) == 1'b1) ? 9'h0d0 : 9'h034};
        OP_SD:   out_p2 = {hh.b8, hh.b8 ^ hiss, 8'h00};
        OP_TC:   out_p2 = {metal, 9'h080};
        default: out_p2 = phase_p2;
      endcase
    end
  end : _drums

endmodule : opl3_rhythm
