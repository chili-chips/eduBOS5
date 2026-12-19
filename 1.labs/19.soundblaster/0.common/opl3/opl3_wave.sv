// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 4: the waveform, and the gain without a multiplier. An
//   operator's output is sine(phase) x gain. The OPL3 has no multiplier.
//   It adds in the log domain, then takes one exponent:
//
//     att = -log2(sine(phase)) + envelope     a sum: louder is smaller
//     out = 2^(-att)                          the exponent table, and a shift
//
//   One ROM of 1024 x 12 bits holds it all (opl3-tables.INIT.vh):
//     0..255     log-sine, a quarter wave. The other quarters mirror it
//     256..511   exponent: 2^x for the fraction of att. Its top bits shift
//     512..1023  log-saw: x times 8, as Nuked's phase << 3
//   Every waveform is then one read and one add. No mux, no extra flops.
//
//   Units: 1/256 of an octave (6.02 dB) a step. The envelope's step is 8 of
//   them, 0.1875 dB.
//
//   The 8 waveforms only change where the phase reads:
//     0 sine, 1 half-sine, 2 abs-sine, 3 pulse-sine, 4 sine at twice the
//     pitch, 5 the same, abs, 6 square, 7 log-saw
//
//   As Nuked-OPL3's OPL3_EnvelopeCalcSin0..7 and OPL3_EnvelopeCalcExp.
//   Derived from opl3_fpga's phase_generator.sv, opl3_log_sine_lut.sv and
//   opl3_exp_lut.sv (Greg Taylor), which had a ROM for each table.
//
//   Timing: the sweep starts an operator every 2 clocks. op_en_p3 marks
//   an operator's p3, as upstream's. The ROM's one port takes turns:
//     p3  the waveform read
//     p4  att = that + the envelope; the exponent read
//     p5  the shift and the sign
//     p6  out
//   An operator's p4 is never the next one's p3: they are 2 clocks apart.
//==========================================================================

module opl3_wave
  import opl3_regs_pkg::*;
(
    input  logic   clk,       //i
    input  logic   srst_n,    //i
    input  logic   ce,        //i clock enable
    input  logic   op_en_p3,  //i an operator's p3
    input  phase_t phase_p3,  //i its phase, with the modulation
    input  wave_e  ws_p3,     //i its waveform
    input  env_t   env_p3,    //i its envelope: an attenuation
    output wave_t  out_p6     //o its output
);

  localparam int ROM_N   = 1024;
  localparam int SHIFT_W = 4;     // the exponent's shift: 0..11
  localparam int QUIET   = 12;    // a shift of 12 or more: 0

  // The ROM's three tables
  typedef logic [$clog2(ROM_N)-1:0] rom_addr_t;

  localparam rom_addr_t AT_SINE = 10'd0;    // 256 words
  localparam rom_addr_t AT_EXP  = 10'd256;  // 256 words
  localparam rom_addr_t AT_SAW  = 10'd512;  // 512 words

  //--------------------------------------
  // p3: where the phase reads
  //--------------------------------------
  typedef struct packed {
    logic mute;  // [1]   this part of the turn is silent
    logic neg;   // [0]   this part is negative
  } shape_t;

  shape_t          shape;
  rom_addr_t       wave_addr;
  logic      [7:0] quarter;  // the phase within its quarter wave
  logic      [7:0] twice;  // the same, at twice the pitch (WS_ALT, WS_CAMEL)
  logic      [8:0] saw;  // the phase within its half wave (WS_LOGSAW)

  // the 2nd and 4th quarter run backwards
  assign quarter = (phase_p3[8] == 1'b1) ? ~phase_p3[7:0]         : phase_p3[7:0];
  assign twice   = (phase_p3[7] == 1'b1) ? {~phase_p3[6:0], 1'b0} : {phase_p3[6:0], 1'b0};
  assign saw     = (phase_p3[9] == 1'b1) ? ~phase_p3[8:0]         : phase_p3[8:0];

  always_comb begin : _p3
    shape     = '0;
    wave_addr = AT_SINE + rom_addr_t'(quarter);
    unique case (ws_p3)
      WS_SINE: begin
        shape.neg = phase_p3[9];
      end
      WS_HALF: begin
        shape.mute = phase_p3[9];
      end
      WS_ABS: begin
      end
      WS_PULSE: begin  // each half: its first quarter only, never backwards
        shape.mute = phase_p3[8];
        wave_addr  = AT_SINE + rom_addr_t'(phase_p3[7:0]);
      end
      WS_ALT: begin  // a full sine in the first half
        shape.mute = phase_p3[9];
        shape.neg  = (phase_p3[9:8] == 2'b01);
        wave_addr  = AT_SINE + rom_addr_t'(twice);
      end
      WS_CAMEL: begin
        shape.mute = phase_p3[9];
        wave_addr  = AT_SINE + rom_addr_t'(twice);
      end
      WS_SQUARE: begin  // full level: log-saw's first word, 0
        shape.neg = phase_p3[9];
        wave_addr = AT_SAW;
      end
      WS_LOGSAW: begin  // the attenuation grows with the phase
        shape.neg = phase_p3[9];
        wave_addr = AT_SAW + rom_addr_t'(saw);
      end
      default: begin
      end
    endcase
  end : _p3

  //--------------------------------------
  // p4: the attenuation, and the exponent's address
  //--------------------------------------
  logic      op_en_p4;
  shape_t    shape_p4;
  env_t      env_p4;
  rom_word_t rom_q;  // the waveform at p4, the exponent at p5
  att_t      att;

  always_ff @(negedge srst_n or posedge clk) begin : _p4_en
    if (srst_n == 1'b0) begin
      op_en_p4 <= 1'b0;
    end
    else if (ce == 1'b1) begin
      op_en_p4 <= op_en_p3;
    end
  end : _p4_en

  always_ff @(posedge clk) begin : _p4
    if (ce == 1'b1) begin
      shape_p4 <= shape;
      env_p4   <= env_p3;
    end
  end : _p4

  // Nuked adds 0x1000 for a mute, and clamps at 0x1fff. Both end in a
  // shift of 12 or more: 0
  assign att = ATT_W'(rom_q) + ATT_W'({env_p4, 3'b000});

  //--------------------------------------
  // The ROM: one port, read every clock
  //--------------------------------------
  rom_word_t rom      [ROM_N];
  rom_addr_t rom_addr;

  initial begin
    `include "opl3-tables.INIT.vh"
  end

  assign rom_addr = (op_en_p4 == 1'b1) ? AT_EXP + rom_addr_t'(att[7:0]) : wave_addr;

  always_ff @(posedge clk) begin : _rom
    if (ce == 1'b1) begin
      rom_q <= rom[rom_addr];
    end
  end : _rom

  //--------------------------------------
  // p5: the shift and the sign. p6: out
  //--------------------------------------
  logic               quiet_p5;
  logic               neg_p5;
  logic [SHIFT_W-1:0] shift_p5;
  logic [  ROM_W-1:0] mag;  // the exponent x 2, shifted: 0..4084

  always_ff @(posedge clk) begin : _p5
    if (ce == 1'b1) begin
      quiet_p5 <= shape_p4.mute | (att[ATT_W-1:8] >= (ATT_W - 8)'(QUIET));
      neg_p5   <= shape_p4.neg;
      shift_p5 <= att[8+:SHIFT_W];
    end
  end : _p5

  assign mag = (quiet_p5 == 1'b1) ? '0 : ROM_W'({rom_q, 1'b0} >> shift_p5);

  // the negative half: all bits inverted, so -1 at the quietest, as Nuked
  always_ff @(posedge clk) begin : _p6
    if (ce == 1'b1) begin
      out_p6 <= wave_t'({1'b0, mag}) ^ {WAVE_W{neg_p5}};
    end
  end : _p6

endmodule : opl3_wave
