// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 6: the operator. One datapath for all 36, in turn. It
//   joins the blocks of parts 3 to 5 and adds what makes FM:
//
//     phase  = opl3_phase's, or a drum's (opl3_rhythm)
//     phase  = phase + modulation          FM: one operator bends another
//     out    = opl3_wave(phase, ws, opl3_env's attenuation)
//
//   The modulation comes from one of three places (mod_src_e):
//     none      a carrier on its own (CNT 1), or a drum
//     feedback  the operator's own last two outputs, summed, >> (9 - FB)
//     FM        the operator 3 slots before it: its channel's first, or
//               in a 4-op pair the other channel's second
//
//   The connections: CNT picks FM (0) or added (1) per channel. A 4-op
//   pair (104) chains channels c and c + 3: the two CNTs pick one of four
//   ways to wire four operators.
//
//   Rhythm mode keys the drums' operators from BD's bits, on top of the
//   channels' own keys; the hi-hat, tom-tom, snare and cymbal take no
//   modulation.
//
//   As Nuked-OPL3's OPL3_ProcessSlot, OPL3_SlotCalcFB, OPL3_ChannelSetupAlg
//   and the drums' keys of OPL3_ChannelUpdateRhythm. Derived from
//   opl3_fpga's operator.sv, phase_generator.sv and the modulation of
//   control_operators.sv (Greg Taylor).
//
//   Timing: the sweep starts an operator every 2 clocks. op_en marks its
//   p0; out comes at p6, as upstream's. An operator's p0 is the p6 of the
//   one 3 slots before it: that output is its FM, and, for a second
//   operator, its channel's feedback to keep.
//     p0  the key; where the modulation comes from; the feedback's sum
//     p1  the feedback's shift; the modulation picked
//     p2  phase + modulation (opl3_phase, opl3_rhythm)
//     p3  to opl3_wave, out at p6
//==========================================================================

module opl3_operator
  import opl3_regs_pkg::*;
(
    input  logic               clk,     //i
    input  logic               srst_n,  //i
    input  logic               ce,      //i clock enable
    input  logic               op_en,   //i an operator's first clock: p0
    input  op_id_t             op,      //i which one, at p0
    input  op_regs_t           regs,    //i its registers, at p0
    input  logic               nts,     //i 08 bit 6: keyboard split
    input  rhythm_regs_t       bd,      //i BD: depths, rhythm, the drums' keys
    input  logic         [5:0] conn,    //i 104: 4-op pairs, 3 in bank 0, 3 in bank 1
    output wave_t              out_p6   //o its output
);

  localparam int SUM_W = WAVE_W + 1;  // two outputs summed
  localparam int CH_W  = 4;           // a channel in its bank: 0..8

  // An operator's channel in its bank: its first operator is 0..2, 6..8
  // or 12..14, its second 3 slots later
  function automatic logic [CH_W-1:0] ch_of(input logic [4:0] num);
    if (num < 5'd3) begin
      return CH_W'(num);
    end
    else if (num < 5'd9) begin
      return CH_W'(num - 5'd3);
    end
    else if (num < 5'd15) begin
      return CH_W'(num - 5'd6);
    end
    return CH_W'(num - 5'd9);
  endfunction

  function automatic logic is_first(input logic [4:0] num);
    return (num < 5'd3) | ((num >= 5'd6) & (num < 5'd9)) | ((num >= 5'd12) & (num < 5'd15));
  endfunction

  // The connections. pair4: the operator is in a 4-op pair's second
  // channel. A pair's four operators 1..4, by its two CNTs:
  //   0, 0   1 > 2 > 3 > 4         one chain
  //   0, 1   1 > 2, 3 > 4          two pairs: 3 takes no FM
  //   1, 0   1, 2 > 3 > 4          2 takes none, as any CNT 1 channel
  //   1, 1   1, 2 > 3, 4           4 takes none
  function automatic mod_src_e mod_src(
      input logic [4:0] num,
      input logic       cnt,
      input logic       cnt2,
      input logic       is_pair4,
      input logic       is_drum
  );
    if ((is_drum == 1'b1) && ((num == OP_HH) || (num == OP_TOM) || (num == OP_SD) ||
                            (num == OP_TC))) begin
      return MOD_NONE;
    end
    if ((is_pair4 == 1'b1) && (num < 5'd9)) begin  // operator 3
      return ((~cnt & cnt2) == 1'b1) ? MOD_NONE : MOD_PREV;
    end
    if (is_pair4 == 1'b1) begin  // operator 4
      return ((cnt & cnt2) == 1'b1) ? MOD_NONE : MOD_PREV;
    end
    if (is_first(num) == 1'b1) begin
      return MOD_FB;
    end
    return (cnt == 1'b1) ? MOD_NONE : MOD_PREV;
  endfunction

  //--------------------------------------
  // The pipeline: which operator is at p1, p2, p3
  //--------------------------------------
  typedef struct packed {
    logic   en;  // [6]
    op_id_t op;  // [5:0]
  } stage_t;

  stage_t [2:1] st;
  logic         en_p3;

  always_ff @(negedge srst_n or posedge clk) begin : _stages
    if (srst_n == 1'b0) begin
      st    <= '0;
      en_p3 <= 1'b0;
    end
    else if (ce == 1'b1) begin
      st[1] <= '{en: op_en, op: op};
      st[2] <= st[1];
      en_p3 <= st[2].en;
    end
  end : _stages

  //--------------------------------------
  // p0: the key, with the drums'; the phase and the envelope
  //--------------------------------------
  logic         drums;  // rhythm mode, and a bank 0 operator
  logic         drum_key;  // its drum's key in BD
  logic   [1:0] pair;  // channels 3..5: the pair they close, 0..2
  logic         pair4;
  logic         kon;
  note_t        note;
  logic         pg_reset_p2;
  phase_t       phase_p2;
  env_t         env_p3;

  always_comb begin : _drum_key
    unique case (op.num)
      OP_BD1, OP_BD2: drum_key = bd.bd;
      OP_HH:          drum_key = bd.hh;
      OP_TOM:         drum_key = bd.tom;
      OP_SD:          drum_key = bd.sd;
      OP_TC:          drum_key = bd.tc;
      default:        drum_key = 1'b0;
    endcase
  end : _drum_key

  // the drums key on with the channel's own key, as on the chip
  assign drums = bd.ryt & (op.bank == 1'b0);
  assign pair = (op.num < 5'd9) ? 2'(op.num - 5'd6) : 2'(op.num - 5'd9);
  assign pair4 = (op.num >= 5'd6)
               & (op.num < 5'd12)
               & conn[(op.bank == 1'b1) ? 3'd3 + 3'(pair) : 3'(pair)];
  assign kon = regs.ch.kon | (drums & drum_key);
  assign note = '{fnum: regs.pitch.fnum, block: regs.pitch.block};

  opl3_phase u_phase (
      .clk         (clk),
      .srst_n      (srst_n),
      .ce          (ce),
      .op_en       (op_en),
      .op          (op),
      .pitch       (regs.pitch),
      .dvb         (bd.dvb),
      .pg_reset_p2 (pg_reset_p2),
      .phase_p2    (phase_p2)
  );

  opl3_env u_env (
      .clk         (clk),
      .srst_n      (srst_n),
      .ce          (ce),
      .op_en       (op_en),
      .op          (op),
      .regs        (regs.env),
      .note        (note),
      .kon         (kon),
      .nts         (nts),
      .dam         (bd.dam),
      .pg_reset_p2 (pg_reset_p2),
      .env_p3      (env_p3)
  );

  //--------------------------------------
  // The feedback: each channel's first operator, its last two outputs.
  // Two RAMs of 32 words, {bank, channel}: even samples write one, odd
  // ones the other. The sum needs no order, so both are read as they are.
  // A second operator's p0 writes: it sees its first's output then
  //--------------------------------------
  // up to 64 words: LUT RAM in both tools. Gowin alone would take a block RAM
  localparam int FB_N = 2 ** (1 + CH_W);

  (* ram_style = "distributed" *)
  wave_t fb_ram0[FB_N]  /* synthesis syn_ramstyle = "distributed_ram" */;
  (* ram_style = "distributed" *)
  wave_t fb_ram1[FB_N]  /* synthesis syn_ramstyle = "distributed_ram" */;
  logic [CH_W:0] fb_addr;
  logic odd;  // this sample writes fb_ram1
  logic [1:0] seen;  // each RAM written once: its words are real
  wave_t fb_a;
  wave_t fb_b;

  assign fb_addr = {op.bank, ch_of(op.num)};

  always_ff @(negedge srst_n or posedge clk) begin : _parity
    if (srst_n == 1'b0) begin
      odd  <= 1'b0;
      seen <= '0;
    end
    else if ((ce == 1'b1) && (op_en == 1'b1) && (op == OP_LAST)) begin  // after its write
      odd       <= ~odd;
      seen[odd] <= 1'b1;
    end
  end : _parity

  always_ff @(posedge clk) begin : _fb_write
    if (ce == 1'b1) begin
      if ((op_en == 1'b1) && (is_first(op.num) == 1'b0)) begin
        if (odd == 1'b1) begin
          fb_ram1[fb_addr] <= out_p6;
        end
        else begin
          fb_ram0[fb_addr] <= out_p6;
        end
      end
    end
  end : _fb_write

  // after a reset both read 0, as Nuked's
  assign fb_a = (seen[0] == 1'b1) ? fb_ram0[fb_addr] : '0;
  assign fb_b = (seen[1] == 1'b1) ? fb_ram1[fb_addr] : '0;

  //--------------------------------------
  // p1: the feedback's shift; the modulation picked. The phase is 10 bits:
  // so is all modulation
  //--------------------------------------
  logic signed [SUM_W-1:0] fb_sum_p1;
  logic        [      2:0] fb_p1;
  mod_src_e                src_p1;
  wave_e                   ws_p1;
  phase_t                  prev_p1;  // the output 3 slots back: FM
  phase_t                  fb_mod;
  phase_t                  mod;

  always_ff @(negedge srst_n or posedge clk) begin : _p1
    if (srst_n == 1'b0) begin
      fb_sum_p1 <= '0;
      fb_p1     <= '0;
      src_p1    <= MOD_NONE;
      ws_p1     <= WS_SINE;
      prev_p1   <= '0;
    end
    else if (ce == 1'b1) begin
      fb_sum_p1 <= SUM_W'(fb_a) + SUM_W'(fb_b);
      fb_p1     <= regs.ch.fb;
      src_p1    <= mod_src(op.num, regs.ch.cnt, regs.ch.cnt2, pair4, drums);
      ws_p1     <= regs.ws;
      prev_p1   <= phase_t'(out_p6);
    end
  end : _p1

  assign fb_mod = (fb_p1 == '0) ? '0 : phase_t'(fb_sum_p1 >>> (4'd9 - 4'(fb_p1)));

  always_comb begin : _mod
    unique case (src_p1)
      MOD_FB:   mod = fb_mod;
      MOD_PREV: mod = prev_p1;
      default:  mod = '0;
    endcase
  end : _mod

  //--------------------------------------
  // p2: the drums' phases, then + the modulation
  //--------------------------------------
  wave_e  ws_p2;
  phase_t mod_p2;
  phase_t drum_p2;  // the phase, or a drum's

  always_ff @(negedge srst_n or posedge clk) begin : _p2
    if (srst_n == 1'b0) begin
      ws_p2  <= WS_SINE;
      mod_p2 <= '0;
    end
    else if (ce == 1'b1) begin
      ws_p2  <= ws_p1;
      mod_p2 <= mod;
    end
  end : _p2

  opl3_rhythm u_rhythm (
      .clk      (clk),
      .srst_n   (srst_n),
      .ce       (ce),
      .en_p2    (st[2].en),
      .op_p2    (st[2].op),
      .ryt      (bd.ryt),
      .phase_p2 (phase_p2),
      .out_p2   (drum_p2)
  );

  //--------------------------------------
  // p3: the waveform, the tables, the gain (part 4)
  //--------------------------------------
  phase_t phase_p3;
  wave_e  ws_p3;

  always_ff @(negedge srst_n or posedge clk) begin : _p3
    if (srst_n == 1'b0) begin
      phase_p3 <= '0;
      ws_p3    <= WS_SINE;
    end
    else if (ce == 1'b1) begin
      phase_p3 <= drum_p2 + mod_p2;  // a whole turn wraps: 10 bits
      ws_p3    <= ws_p2;
    end
  end : _p3

  opl3_wave u_wave (
      .clk      (clk),
      .srst_n   (srst_n),
      .ce       (ce),
      .op_en_p3 (en_p3),
      .phase_p3 (phase_p3),
      .ws_p3    (ws_p3),
      .env_p3   (env_p3),
      .out_p6   (out_p6)
  );

endmodule : opl3_operator
