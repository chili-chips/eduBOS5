// SPDX-FileCopyrightText: 2014-2026 Greg Taylor <gtaylor@sonic.net>
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: LGPL-3.0-or-later

//==========================================================================
// Description:
//   Lab 19: the OPL3's registers, as types. Derived from opl3_fpga (Greg
//   Taylor), where these bits were decoded in four places: timers.sv,
//   channels.sv, control_operators.sv, leds.sv.
//
//   The register map, bank 0 and bank 1 (A1 = 1 picks bank 1):
//     02, 03     timer 1 and timer 2 presets
//     04         timer control; IRQ reset
//     08         NTS, the keyboard split
//     A0..B8     a channel's F-number, block, key-on
//     BD         tremolo and vibrato depth, rhythm mode, the five drums
//     C0..C8     a channel's outputs, FB, CNT
//     104, 105   4-op pairs; NEW, the OPL3 mode
//     20..F5     per operator: see the README
//==========================================================================

package opl3_regs_pkg;

  //--------------------------------------
  // Sizes
  //--------------------------------------
  localparam int BANKS      = 2;
  localparam int CHANNELS   = 9;                  // 2-op channels a bank
  localparam int OPERATORS  = 18;                 // operators a bank
  localparam int SLOTS      = BANKS * OPERATORS;  // operator slots a sample
  localparam int TIMER_W    = 8;
  localparam int T1_SAMPLES = 4;                  // timer 1 steps every 4 samples: 80.5 us
  localparam int T2_SAMPLES = 16;                 // timer 2: every 16 samples, 321.8 us

  // An operator slot: 0..35, then SLOTS while idle
  typedef logic [5:0] slot_t;
  localparam slot_t SLOT_IDLE = slot_t'(SLOTS);

  //--------------------------------------
  // The host bus: A1 picks the bank, A0 the cycle
  //--------------------------------------
  typedef struct packed {
    logic bank;     // [1]   A1
    logic is_data;  // [0]   A0: the data (1) or the register's number (0)
  } host_addr_t;

  // The status register, read at address 0
  typedef struct packed {
    logic       irq;     // [7]   bit 7: either flag
    logic       ft1;     // [6]   bit 6: timer 1 overflowed
    logic       ft2;     // [5]   bit 5: timer 2
    logic [4:0] unused;  // [4:0]
  } status_t;

  //--------------------------------------
  // Register numbers: {bank, address}
  //--------------------------------------
  typedef enum logic [8:0] {
    REG_TIMER1 = 9'h002,  // timer 1's preset
    REG_TIMER2 = 9'h003,  // timer 2's
    REG_TCTRL  = 9'h004,  // the timers' masks and starts; the IRQ reset
    REG_NTS    = 9'h008,  // the keyboard split
    REG_BD     = 9'h0bd,  // depths, rhythm, the drums
    REG_CONN   = 9'h104,  // 4-op pairs
    REG_NEW    = 9'h105   // the OPL3 mode
  } reg_e;

  // The first register of a channel's group, in either bank
  localparam logic [7:0] REG_KON    = 8'hb0;  // B0..B8
  localparam logic [7:0] REG_CH_OUT = 8'hc0;  // C0..C8

  //--------------------------------------
  // A register's data, field by field
  //--------------------------------------
  // 04: an IRQ reset, or the masks and the starts
  typedef struct packed {
    logic       irq_rst;  // [7]   bit 7: clear both flags, take no other bit
    logic       mt1;      // [6]   bit 6: mask timer 1's flag
    logic       mt2;      // [5]   bit 5
    logic [2:0] unused;   // [4:2]
    logic       st2;      // [1]   bit 1: start timer 2
    logic       st1;      // [0]   bit 0
  } tctrl_reg_t;

  // 08
  typedef struct packed {
    logic       csm;     // [7]   bit 7: the speech mode, not used
    logic       nts;     // [6]   bit 6: keyboard split
    logic [5:0] unused;  // [5:0]
  } nts_reg_t;

  // BD: depths, rhythm, drums
  typedef struct packed {
    logic dam;  // [7]   bit 7: tremolo depth, 4.8 dB (1) or 1 dB
    logic dvb;  // [6]   bit 6: vibrato depth, 14 cents (1) or 7
    logic ryt;  // [5]   bit 5: rhythm mode
    logic bd;   // [4]   bit 4: bass drum key-on
    logic sd;   // [3]   bit 3: snare drum
    logic tom;  // [2]   bit 2: tom-tom
    logic tc;   // [1]   bit 1: top cymbal
    logic hh;   // [0]   bit 0: hi-hat
  } rhythm_regs_t;

  // B0..B8: key-on, block, F-number's top bits
  typedef struct packed {
    logic [1:0] unused;   // [7:6]
    logic       kon;      // [5]   bit 5
    logic [2:0] block;    // [4:2] bits 4..2: the octave
    logic [1:0] fnum_hi;  // [1:0] bits 1..0: F-number bits 9..8
  } kon_reg_t;

  // C0..C8: outputs, feedback, connection
  typedef struct packed {
    logic       chd;  // [7]   bit 7: to output D
    logic       chc;  // [6]   bit 6: to C
    logic       chb;  // [5]   bit 5: to B, the right
    logic       cha;  // [4]   bit 4: to A, the left
    logic [2:0] fb;   // [3:1] bits 3..1: feedback, 0 is off
    logic       cnt;  // [0]   bit 0: FM (0) or added (1)
  } ch_out_reg_t;

  // 104
  typedef struct packed {
    logic [1:0] unused;  // [7:6]
    logic [5:0] conn;    // [5:0] 4-op pairs: 3 in bank 0, 3 in bank 1
  } conn_reg_t;

  // 105
  typedef struct packed {
    logic [6:0] unused;  // [7:1]
    logic       newm;    // [0]   bit 0: OPL3 mode (1) or OPL2
  } new_reg_t;

  // One byte of data, in each register's view
  typedef union packed {
    logic [7:0]   raw;     // [7:0] 02, 03: the timer presets
    tctrl_reg_t   tctrl;   // [7:0] 04
    nts_reg_t     nts;     // [7:0] 08
    kon_reg_t     kon;     // [7:0] B0..B8
    rhythm_regs_t bd;      // [7:0] BD
    ch_out_reg_t  ch_out;  // [7:0] C0..C8
    conn_reg_t    conn;    // [7:0] 104
    new_reg_t     newm;    // [7:0] 105
  } reg_data_t;

  //--------------------------------------
  // What the register file holds
  //--------------------------------------
  // 02, 03, 04 of bank 0: the timers
  typedef struct packed {
    logic [TIMER_W-1:0] t1;   // [19:12] 02: timer 1 counts up from here
    logic [TIMER_W-1:0] t2;   // [11:4] 03: timer 2
    logic               mt1;  // [3]    04 bit 6: mask timer 1's flag
    logic               mt2;  // [2]    04 bit 5
    logic               st2;  // [1]    04 bit 1: start timer 2
    logic               st1;  // [0]    04 bit 0
  } timer_regs_t;

  localparam int TIMER_PRE_W = $clog2(T2_SAMPLES);  // samples into a timer's step

  // One timer's state
  typedef struct packed {
    logic                   run;   // [13]   its start bit, a clock ago
    logic [TIMER_PRE_W-1:0] pre;   // [12:9] samples into the step
    logic [TIMER_W-1:0]     cnt;   // [8:1]
    logic                   flag;  // [0]
  } timer_t;

  // One timer's settings
  typedef struct packed {
    logic                   start;   // [13]
    logic                   mask;    // [12]
    logic [TIMER_W-1:0]     preset;  // [11:4]
    logic [TIMER_PRE_W-1:0] last;    // [3:0]  a step's last sample
  } timer_cfg_t;

  // Every chip-wide register in one struct
  typedef struct packed {
    timer_regs_t  timer;  // [35:16]
    logic         nts;    // [15]   08 bit 6: keyboard split
    rhythm_regs_t bd;     // [14:7]
    logic [5:0]   conn;   // [6:1]  104 bits 5..0: 4-op pairs, 3 in bank 0, 3 in bank 1
    logic         newm;   // [0]    105 bit 0: OPL3 mode (1) or OPL2
  } glb_regs_t;

  // C0..C8 as the mix reads them: the outputs and CNT
  typedef struct packed {
    logic chd;  // [4]   to output D
    logic chc;  // [3]   to C
    logic chb;  // [2]   to B, the right
    logic cha;  // [1]   to A, the left
    logic cnt;  // [0]   FM (0) or added (1)
  } ch_out_t;

  // The outputs after a reset, and in OPL2 mode: A and B only
  localparam ch_out_t CH_OUT_OPL2 = '{chd: 1'b0, chc: 1'b0, chb: 1'b1, cha: 1'b1, cnt: 1'b0};

  // C0's byte after a reset: A and B, as CH_OUT_OPL2
  localparam ch_out_reg_t C0_RESET = '{
      chd: 1'b0,
      chc: 1'b0,
      chb: 1'b1,
      cha: 1'b1,
      fb: 3'd0,
      cnt: 1'b0
  };

  //--------------------------------------
  // Part 3: the phase generator
  //--------------------------------------
  localparam int FNUM_W = 10;
  localparam int PHASE_W = 10;  // the phase an operator reads: 1024 steps a turn
  localparam int ACC_W = 19;  // the accumulator: the phase over 9 bits of fraction

  typedef logic [PHASE_W-1:0] phase_t;

  typedef logic [ACC_W-1:0] phase_acc_t;

  // An operator's number in its bank, 0..17
  typedef logic [4:0] op_num_t;

  // An operator's register offset, 0..21: 20..35 is 20 + offset
  typedef logic [4:0] op_off_t;

  // A channel's number in its bank, 0..8
  typedef logic [3:0] ch_num_t;

  // An operator: its bank, and its number in the bank
  typedef struct packed {
    logic    bank;  // [5]
    op_num_t num;   // [4:0] 0..17
  } op_id_t;

  localparam op_id_t OP_LAST = '{bank: 1'b1, num: 5'(OPERATORS - 1)};

  // An operator's pitch registers, as the phase generator reads them
  typedef struct packed {
    logic [FNUM_W-1:0] fnum;   // [17:8] A0..A8, and B0..B8 bits 1..0
    logic [2:0]        block;  // [7:5]  B0..B8 bits 4..2: the octave
    logic [3:0]        mult;   // [4:1]  20..35 bits 3..0: the multiple
    logic              vib;    // [0]    20..35 bit 6: vibrato on
  } pitch_t;

  //--------------------------------------
  // Part 4: the log-sine and exponent tables, the 8 waveforms
  //--------------------------------------
  localparam int ENV_W  = 11;  // the envelope's attenuation, 0.1875 dB a step
  localparam int ROM_W  = 12;  // a table word
  localparam int ATT_W  = 15;  // an attenuation: 1/256 of an octave a step
  localparam int WAVE_W = 13;  // an operator's output, signed

  typedef logic [ENV_W-1:0] env_t;

  typedef logic [ROM_W-1:0] rom_word_t;

  typedef logic [ATT_W-1:0] att_t;

  typedef logic signed [WAVE_W-1:0] wave_t;

  // E0..F5 bits 2..0: the waveform. 4 to 7 need the OPL3 mode
  typedef enum logic [2:0] {
    WS_SINE   = 3'd0,  // sine
    WS_HALF   = 3'd1,  // the positive half, then silence
    WS_ABS    = 3'd2,  // both halves positive
    WS_PULSE  = 3'd3,  // the first quarter of each half
    WS_ALT    = 3'd4,  // a sine at twice the pitch, then silence
    WS_CAMEL  = 3'd5,  // WS_ALT, both halves positive
    WS_SQUARE = 3'd6,  // a square
    WS_LOGSAW = 3'd7   // a ramp in the log domain
  } wave_e;

  //--------------------------------------
  // Part 5: the envelope, KSL, KSR, tremolo
  //--------------------------------------
  localparam int LEVEL_W = 9;  // the envelope's own level: 0 loud .. 511 silent

  typedef logic [LEVEL_W-1:0] level_t;

  // An operator's envelope registers, 20..95
  typedef struct packed {
    logic       am;   // [26]   20..35 bit 7: tremolo on
    logic       egt;  // [25]   bit 5: hold at the sustain level while the key is on
    logic       ksr;  // [24]   bit 4: key scale rate, faster for high notes
    logic [1:0] ksl;  // [23:22] 40..55 bits 7..6: key scale level, quieter for high notes
    logic [5:0] tl;   // [21:16] bits 5..0: total level, 0.75 dB a step
    logic [3:0] ar;   // [15:12] 60..75 bits 7..4: attack rate
    logic [3:0] dr;   // [11:8] bits 3..0: decay rate
    logic [3:0] sl;   // [7:4]  80..95 bits 7..4: sustain level, 3 dB a step
    logic [3:0] rr;   // [3:0]  bits 3..0: release rate
  } env_regs_t;

  // The channel's note, as the envelope reads it
  typedef struct packed {
    logic [FNUM_W-1:0] fnum;   // [12:3]
    logic [2:0]        block;  // [2:0]
  } note_t;

  // The four phases of an envelope, numbered as Nuked-OPL3's eg_gen
  typedef enum logic [1:0] {
    EG_ATTACK  = 2'd0,  // down to 0, on a curve
    EG_DECAY   = 2'd1,  // up to the sustain level
    EG_SUSTAIN = 2'd2,  // held, or up at the release rate (EGT 0)
    EG_RELEASE = 2'd3   // up to silent
  } eg_gen_e;

  // What the envelope keeps per operator
  typedef struct packed {
    eg_gen_e gen;    // [10:9]
    level_t  level;  // [8:0]
  } eg_slot_t;

  //--------------------------------------
  // Part 6: the operator, FM, feedback, 4-op, rhythm
  //--------------------------------------
  // A channel's registers, as one of its operators reads them
  typedef struct packed {
    logic       kon;   // [5]   B0..B8 bit 5: the key
    logic [2:0] fb;    // [4:2] C0..C8 bits 3..1: feedback, 0 is off
    logic       cnt;   // [1]   C0..C8 bit 0: FM 0, added 1. 4-op: the first channel's
    logic       cnt2;  // [0]   a 4-op pair: its second channel's CNT
  } ch_regs_t;

  // All an operator reads, at p0
  typedef struct packed {
    pitch_t    pitch;  // [53:36] the phase generator's
    env_regs_t env;    // [35:9] the envelope's
    wave_e     ws;     // [8:6]  E0..F5 bits 2..0
    ch_regs_t  ch;     // [5:0]
  } op_regs_t;

  // Where an operator's phase modulation comes from
  typedef enum logic [1:0] {
    MOD_NONE = 2'd0,  // none: a carrier on its own, or a drum
    MOD_FB   = 2'd1,  // its own last two outputs: feedback
    MOD_PREV = 2'd2   // the operator 3 slots before it: FM
  } mod_src_e;

  // The drums' operators, bank 0 in rhythm mode: channels 6, 7, 8
  localparam op_num_t OP_BD1 = 5'd12;  // bass drum: channel 6, both operators
  localparam op_num_t OP_HH  = 5'd13;  // hi-hat: channel 7's first
  localparam op_num_t OP_TOM = 5'd14;  // tom-tom: channel 8's first
  localparam op_num_t OP_BD2 = 5'd15;
  localparam op_num_t OP_SD  = 5'd16;  // snare drum: channel 7's second
  localparam op_num_t OP_TC  = 5'd17;  // top cymbal: channel 8's second

  //--------------------------------------
  // Part 7: the registers by slot, the sweep, the mix
  //--------------------------------------
  // 20..35, 40..55, 60..75, 80..95: an operator's four bytes
  typedef struct packed {
    logic       am;    // [7]   bit 7: tremolo on
    logic       vib;   // [6]   bit 6: vibrato on
    logic       egt;   // [5]   bit 5: hold at the sustain level
    logic       ksr;   // [4]   bit 4: key scale rate
    logic [3:0] mult;  // [3:0] bits 3..0: the multiple
  } r20_t;

  typedef struct packed {
    logic [1:0] ksl;  // [7:6] bits 7..6: key scale level
    logic [5:0] tl;   // [5:0] bits 5..0: total level
  } r40_t;

  typedef struct packed {
    logic [3:0] ar;  // [7:4] bits 7..4: attack rate
    logic [3:0] dr;  // [3:0] bits 3..0: decay rate
  } r60_t;

  typedef struct packed {
    logic [3:0] sl;  // [7:4] bits 7..4: sustain level
    logic [3:0] rr;  // [3:0] bits 3..0: release rate
  } r80_t;

  // An operator's register offset, 0..21, from its number, 0..17: three
  // groups of six, with two unused offsets after each group
  function automatic op_off_t op_offset(input op_num_t num);
    if (num < 5'd6) begin
      return num;
    end
    else if (num < 5'd12) begin
      return num + 5'd2;
    end
    return num + 5'd4;
  endfunction

  // An operator's channel in its bank, 0..8: a channel's first operator
  // is 0..2, 6..8 or 12..14, its second 3 slots later
  function automatic ch_num_t op_channel(input op_num_t num);
    if (num < 5'd3) begin
      return 4'(num);
    end
    else if (num < 5'd9) begin
      return 4'(num - 5'd3);
    end
    else if (num < 5'd15) begin
      return 4'(num - 5'd6);
    end
    return 4'(num - 5'd9);
  endfunction

  function automatic logic op_is_first(input op_num_t num);
    return (num < 5'd3) | ((num >= 5'd6) & (num < 5'd9)) | ((num >= 5'd12) & (num < 5'd15));
  endfunction

  // A slot, 0..35, as its operator: bank 0 first
  function automatic op_id_t slot_op(input slot_t s);
    if (s < slot_t'(OPERATORS)) begin
      return '{bank: 1'b0, num: op_num_t'(s)};
    end
    return '{bank: 1'b1, num: op_num_t'(s - slot_t'(OPERATORS))};
  endfunction

  function automatic slot_t op_slot(input op_id_t op);
    return (op.bank == 1'b1) ? slot_t'(op.num) + slot_t'(OPERATORS) : slot_t'(op.num);
  endfunction

  // The four outputs. A and B are a Sound Blaster's left and right;
  // C and D a second pair, for four speakers
  localparam int SAMPLE_W = 16;
  localparam int OUTS     = 4;

  typedef logic signed [SAMPLE_W-1:0] sample_t;

  typedef enum logic [1:0] {
    OUT_A = 2'd0,  // left
    OUT_B = 2'd1,  // right
    OUT_C = 2'd2,
    OUT_D = 2'd3
  } out_e;

  typedef sample_t [OUTS-1:0] opl3_out_t;  // [OUT_A] .. [OUT_D]

endpackage : opl3_regs_pkg
