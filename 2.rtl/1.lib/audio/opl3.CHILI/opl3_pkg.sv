// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19, part 11: the small OPL3's own types. The register map is
//   opl3_regs_pkg's; this package adds the rest:
//     - the sample clock and the host bus's write
//     - the sweep: a slot's steps, the operator in each stage
//     - the two block RAMs: their pages and words
//     - the operator's sizes, tables and helpers
//     - what the mix takes of an operator
//
//   Both RAMs: 256 words of 32 bits, four byte lanes. The address is
//   {page, bank, index}: an operator's index is its offset or its number,
//   a channel's its number.
//
//   Derived from opl3_fpga's opl3_pkg.sv (Greg Taylor): the write type and
//   the clock. The rest is part 6's and part 7's.
//==========================================================================

package opl3_pkg;

  import opl3_regs_pkg::*;

  //--------------------------------------
  // The clock and the host bus
  //--------------------------------------
  // 35 MHz / 704 = 49 715.909 Hz: the chip's 14.31818 MHz / 288, exactly.
  // 704 = 64 x 11 is also the I2S frame
  localparam int CLK_DIV_COUNT = 704;

  // A register write, from the host bus
  typedef struct packed {
    logic       valid;     // [17]   one clock a write
    logic       bank_num;  // [16]   A1: bank 1
    logic [7:0] address;   // [15:8] the register's number
    logic [7:0] data;      // [7:0]
  } opl3_reg_wr_t;

  //--------------------------------------
  // The sweep: a slot is 4 steps; an operator takes 3 slots
  //--------------------------------------
  localparam int STEPS = 4;

  typedef logic [STEPS-1:0] step_t;  // one-hot: ph[STEP_0] is bit 0

  // A slot's steps, by what the R and C operators do in each
  typedef enum logic [1:0] {
    STEP_0 = 2'd0,  // R: reads its word, its state. C: the level, the phase
    STEP_1 = 2'd1,  // R: reads channel X. C: writes its state
    STEP_2 = 2'd2,  // R: reads channel Y. C: reads the exponent
    STEP_3 = 2'd3   // R: reads E0. C: its output
  } step_e;

  // An operator in a stage: R reads, C computes, M mixes
  typedef struct packed {
    logic   en;  // [6]   an operator is in it
    op_id_t op;  // [5:0]
  } stage_t;

  //--------------------------------------
  // The block RAMs
  //--------------------------------------
  localparam int RAM_AW = 8;

  localparam int LANES  = 4;

  typedef logic [RAM_AW-1:0] ram_addr_t;

  typedef logic [8*LANES-1:0] ram_word_t;

  typedef logic [LANES-1:0] ram_be_t;

  //--------------------------------------
  // The register RAM: written by the host, read by the sweep
  //--------------------------------------
  typedef enum logic [1:0] {
    PG_OP = 2'd0,  // an operator's 20, 40, 60, 80: by {bank, offset}
    PG_WS = 2'd1,  // its E0, in lane 0
    PG_CH = 2'd2   // a channel's A0, B0, C0: by {bank, channel}
  } reg_page_e;

  localparam int REG_WORDS = 3 * 64;  // the pages the clear writes

  // An operator's word: 20, 40, 60, 80
  typedef struct packed {
    r80_t r80;  // [31:24]
    r60_t r60;  // [23:16]
    r40_t r40;  // [15:8]
    r20_t r20;  // [7:0]
  } op_word_t;

  // A channel's word. C0 as kept: its routing as opl3_regs takes it, A and
  // B in OPL2 mode
  typedef struct packed {
    logic [7:0]  unused;   // [31:24]
    ch_out_reg_t c0;       // [23:16]
    logic [2:0]  pad;      // [15:13]
    logic [2:0]  block;    // [12:10] B0 bits 4..2
    logic [1:0]  fnum_hi;  // [9:8]  B0 bits 1..0
    logic [7:0]  a0;       // [7:0]
  } ch_word_t;

  //--------------------------------------
  // The state RAM: read and written by the sweep only
  //--------------------------------------
  typedef enum logic [1:0] {
    PG_EG  = 2'd0,  // the phase and the envelope: by {bank, num}
    PG_OUT = 2'd1   // the last two outputs: the feedback, the mix's late side
  } state_page_e;

  // The phase and the envelope
  typedef struct packed {
    logic [1:0] pad;  // [31:30]
    eg_slot_t   eg;   // [29:19]
    phase_acc_t acc;  // [18:0]
  } eg_word_t;

  // The last two outputs. Always a whole word: no byte enables
  typedef struct packed {
    logic [2:0] pad1;  // [31:29]
    wave_t      y1;    // [28:16] the last output
    logic [2:0] pad0;  // [15:13]
    wave_t      y2;    // [12:0] the one before
  } out_word_t;

  //--------------------------------------
  // The operator's sizes
  //--------------------------------------
  localparam int F_W = FNUM_W + 1;  // f: F-number plus vibrato, up to 1030

  localparam int M_W = 12;  // MULT x 2 << block: up to 3840

  localparam int PROD_W = F_W + M_W;

  localparam int VIB_W = 13;  // samples: 8 vibrato steps of 1024

  localparam int EG_TIMER_W = 13;

  localparam int TREM_STEPS = 210;  // the tremolo's triangle

  localparam int FB_SUM_W = WAVE_W + 1;  // the feedback's two outputs

  localparam int NOISE_W = 23;

  localparam int ROM_N = 1024;

  localparam int SHIFT_W = 4;  // the exponent's shift

  localparam int QUIET = 12;  // a shift of 12 or more: 0

  localparam int FB_POW_W = 7;  // 2^(FB - 1): up to 64

  localparam int FB_PROD_W = FB_SUM_W + FB_POW_W + 1;  // signed

  localparam eg_slot_t EG_SILENT = '{gen: EG_RELEASE, level: '1};

  typedef logic [F_W-1:0] f_t;

  typedef logic signed [3:0] vib_t;  // the vibrato's step: -7..7

  typedef logic [M_W-1:0] mul_t;

  //--------------------------------------
  // The ROM: the log-sine, the exponent, the log-saw (part 4's)
  //--------------------------------------
  typedef logic [$clog2(ROM_N)-1:0] rom_addr_t;

  localparam rom_addr_t AT_SINE = 10'd0;

  localparam rom_addr_t AT_EXP  = 10'd256;

  localparam rom_addr_t AT_SAW  = 10'd512;

  // A waveform's part of the turn
  typedef struct packed {
    logic mute;  // [1]   this part of the turn is silent
    logic neg;   // [0]   this part is negative
  } shape_t;

  //--------------------------------------
  // The drums' phase bits (part 6's opl3_rhythm)
  //--------------------------------------
  // The hi-hat's
  typedef struct packed {
    logic b8;  // [3]   the snare's
    logic b7;  // [2]
    logic b3;  // [1]
    logic b2;  // [0]
  } hh_bits_t;

  // The top cymbal's
  typedef struct packed {
    logic b5;  // [1]
    logic b3;  // [0]
  } tc_bits_t;

  //--------------------------------------
  // What the mix takes of an operator
  //--------------------------------------
  typedef struct packed {
    logic [OUTS-1:0] late;   // [8:5] D, C, B, A: its output a sample ago
    logic [OUTS-1:0] on;     // [4:1] D, C, B, A: it counts there
    logic            twice;  // [0]   a drum: twice
  } mix_wt_t;

  //--------------------------------------
  // An operator, decoded once a slot: what its number and 104 say
  //--------------------------------------
  // Its drum in rhythm mode: bank 0, channels 6..8
  typedef enum logic [2:0] {
    DR_NONE = 3'd0,  // a melodic operator
    DR_BD1  = 3'd1,  // the bass drum's modulator
    DR_BD2  = 3'd2,  // its carrier
    DR_HH   = 3'd3,  // hi-hat
    DR_TOM  = 3'd4,  // tom-tom
    DR_SD   = 3'd5,  // snare drum
    DR_TC   = 3'd6   // top cymbal
  } drum_e;

  // Its part in a channel, a pair, the drums, the mix
  typedef struct packed {
    logic            first;    // [9]   a channel's first operator
    logic            in_pair;  // [8]   in a 4-op pair
    logic            pair4;    // [7]   the pair's second channel: operators 3, 4
    drum_e           drum;     // [6:4] its drum, DR_NONE in bank 1
    logic [OUTS-1:0] late;     // [3:0] D, C, B, A: past the chip's sample point
  } op_role_t;

  typedef struct packed {
    ch_num_t  x;     // [17:14] the channel its note comes from
    ch_num_t  y;     // [13:10] the channel whose C0 routes it
    op_role_t role;  // [9:0]
  } op_dec_t;

  //--------------------------------------
  // Tables (part 6's)
  //--------------------------------------
  // MULT, times 2: 1/2, 1, 2, 3 .. 10, 10, 12, 12, 15, 15
  function automatic logic [4:0] mult_x2(input logic [3:0] mult);
    unique case (mult)
      4'h0:       return 5'd1;
      4'hb:       return 5'd20;
      4'hd:       return 5'd24;
      4'he, 4'hf: return 5'd30;
      default:    return {mult, 1'b0};
    endcase
  endfunction

  // KSL's table: F-number's top 4 bits, read off the chip's die
  function automatic logic [6:0] ksl_rom(input logic [3:0] f);
    unique case (f)
      4'd0:    return 7'd0;
      4'd1:    return 7'd32;
      4'd2:    return 7'd40;
      4'd3:    return 7'd45;
      4'd4:    return 7'd48;
      4'd5:    return 7'd51;
      4'd6:    return 7'd53;
      4'd7:    return 7'd55;
      4'd8:    return 7'd56;
      4'd9:    return 7'd58;
      4'd10:   return 7'd59;
      4'd11:   return 7'd60;
      4'd12:   return 7'd61;
      4'd13:   return 7'd62;
      4'd14:   return 7'd63;
      4'd15:   return 7'd64;
      default: return 7'd0;
    endcase
  endfunction

  // Fast rates: an extra step on some samples. Nuked's eg_incstep
  function automatic logic inc_step(input logic [1:0] fine, input logic [1:0] t);
    unique case (fine)
      2'd0:    return 1'b0;
      2'd1:    return (t == 2'd0);
      2'd2:    return ~t[0];
      2'd3:    return (t != 2'd3);
      default: return 1'b0;
    endcase
  endfunction

  // The timer's lowest set bit, plus 1; 0 when none is set
  function automatic logic [3:0] lowest_one(input logic [EG_TIMER_W-1:0] t);
    logic [3:0] n;
    n = '0;
    for (int i = EG_TIMER_W - 1; i >= 0; i--) begin
      if (t[i] == 1'b1) begin
        n = 4'(i + 1);
      end
    end
    return n;
  endfunction

  //--------------------------------------
  // Channels and pairs
  //--------------------------------------
  // 104's bit for channels c and c + 3 of a bank: 3 a bank
  function automatic logic [2:0] pair_bit(input logic bank, input ch_num_t ch);
    return (bank == 1'b1) ? 3'd3 + 3'(ch % 4'd3) : 3'(ch % 4'd3);
  endfunction

  // An operator's decode, from its channel and 104's pairs (part 6's
  // opl3_operator, part 7's opl3_mix)
  function automatic op_dec_t op_decode(
      input op_id_t        op,
      input ch_num_t       ch,
      input logic    [5:0] pairs
  );
    op_dec_t d;
    slot_t   slot;

    slot           = op_slot(op);
    d.role.first   = op_is_first(op.num);
    d.role.in_pair = (ch < 4'd6) & pairs[pair_bit(op.bank, ch)];
    d.role.pair4   = d.role.in_pair & (ch >= 4'd3);
    d.x            = (d.role.in_pair == 1'b1) ? ch % 4'd3 : ch;
    d.y            = (d.role.in_pair == 1'b1) ? ch % 4'd3 + 4'd3 : ch;
    d.role.drum    = DR_NONE;
    if (op.bank == 1'b0) begin
      unique case (op.num)
        OP_BD1:  d.role.drum = DR_BD1;
        OP_BD2:  d.role.drum = DR_BD2;
        OP_HH:   d.role.drum = DR_HH;
        OP_TOM:  d.role.drum = DR_TOM;
        OP_SD:   d.role.drum = DR_SD;
        OP_TC:   d.role.drum = DR_TC;
        default: d.role.drum = DR_NONE;
      endcase
    end
    // the chip takes B and D after slot 14, A and C after slot 32
    d.role.late = {slot > 6'd14, slot > 6'd32, slot > 6'd14, slot > 6'd32};
    return d;
  endfunction

  // Where an operator's modulation comes from (part 6's opl3_operator)
  function automatic mod_src_e mod_src(input logic first,  // a channel's first operator
                                       input logic pair4,  // a 4-op pair's second channel
                                       input drum_e drum, input logic cnt,  // X's CNT
                                       input logic cnt2,  // Y's CNT
                                       input logic ryt  // rhythm mode
  );
    if ((ryt == 1'b1) && (drum >= DR_HH)) begin  // HH, TOM, SD, TC: no modulation
      return MOD_NONE;
    end
    if ((pair4 & first) == 1'b1) begin  // operator 3
      return ((~cnt & cnt2) == 1'b1) ? MOD_NONE : MOD_PREV;
    end
    if (pair4 == 1'b1) begin  // operator 4
      return ((cnt & cnt2) == 1'b1) ? MOD_NONE : MOD_PREV;
    end
    if (first == 1'b1) begin
      return MOD_FB;
    end
    return (cnt == 1'b1) ? MOD_NONE : MOD_PREV;
  endfunction

  // The mix's weights (part 7's opl3_mix): how often, and where
  function automatic mix_wt_t weights(input op_role_t r, input logic c1,  // X's CNT
                                      input ch_out_t c0,  // Y's routing, CNT
                                      input logic ryt  // rhythm mode
  );
    logic once;
    logic twice;

    once  = 1'b0;
    twice = 1'b0;
    if ((ryt == 1'b1) && (r.drum != DR_NONE)) begin
      twice = (r.drum != DR_BD1);  // the drums
    end
    else if (r.in_pair == 1'b1) begin
      // four operators 1..4: 1, 2 in channel c; 3, 4 in c + 3
      unique case ({
        r.pair4, ~r.first
      })
        2'b00:   once = c1;  // 1
        2'b01:   once = ~c1 & c0.cnt;  // 2
        2'b10:   once = c1 & c0.cnt;  // 3
        default: once = 1'b1;  // 4
      endcase
    end
    else begin
      once = ~r.first | c0.cnt;  // 2-op
    end
    return
    '{late: r.late, on: {c0.chd, c0.chc, c0.chb, c0.cha} & {OUTS{once | twice}}, twice: twice}
    ;
  endfunction

endpackage : opl3_pkg
