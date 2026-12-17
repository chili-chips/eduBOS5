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
  localparam int CHANNELS   = 9;   // 2-op channels a bank
  localparam int OPERATORS  = 18;  // operators a bank
  localparam int SLOTS      = BANKS * OPERATORS;  // operator slots a sample
  localparam int TIMER_W    = 8;
  localparam int T1_SAMPLES = 4;   // timer 1 steps every 4 samples: 80.5 us
  localparam int T2_SAMPLES = 16;  // timer 2: every 16 samples, 321.8 us

  // An operator slot: 0..35, then SLOTS while idle
  typedef logic [5:0] slot_t;
  localparam slot_t SLOT_IDLE = slot_t'(SLOTS);

  //--------------------------------------
  // The host bus: A1 picks the bank, A0 the cycle
  //--------------------------------------
  typedef struct packed {
    logic bank;     // A1
    logic is_data;  // A0: the data (1) or the register's number (0)
  } host_addr_t;

  // The status register, read at address 0
  typedef struct packed {
    logic       irq;     // bit 7: either flag
    logic       ft1;     // bit 6: timer 1 overflowed
    logic       ft2;     // bit 5: timer 2
    logic [4:0] unused;
  } status_t;

  //--------------------------------------
  // Register numbers: {bank, address}
  //--------------------------------------
  typedef enum logic [8:0] {
    REG_TIMER1 = 9'h002,
    REG_TIMER2 = 9'h003,
    REG_TCTRL  = 9'h004,
    REG_NTS    = 9'h008,
    REG_BD     = 9'h0bd,
    REG_CONN   = 9'h104,
    REG_NEW    = 9'h105
  } reg_e;

  // The first register of a channel's group, in either bank
  localparam logic [7:0] REG_KON     = 8'hb0;  // B0..B8
  localparam logic [7:0] REG_CH_OUT  = 8'hc0;  // C0..C8

  //--------------------------------------
  // A register's data, field by field
  //--------------------------------------
  // 04: an IRQ reset, or the masks and the starts
  typedef struct packed {
    logic       irq_rst;  // bit 7: clear both flags, take no other bit
    logic       mt1;      // bit 6: mask timer 1's flag
    logic       mt2;      // bit 5
    logic [2:0] unused;
    logic       st2;      // bit 1: start timer 2
    logic       st1;      // bit 0
  } tctrl_reg_t;

  // 08
  typedef struct packed {
    logic       csm;  // bit 7: the speech mode, not used
    logic       nts;  // bit 6: keyboard split
    logic [5:0] unused;
  } nts_reg_t;

  // BD: depths, rhythm, drums
  typedef struct packed {
    logic dam;  // bit 7: tremolo depth, 4.8 dB (1) or 1 dB
    logic dvb;  // bit 6: vibrato depth, 14 cents (1) or 7
    logic ryt;  // bit 5: rhythm mode
    logic bd;   // bit 4: bass drum key-on
    logic sd;   // bit 3: snare drum
    logic tom;  // bit 2: tom-tom
    logic tc;   // bit 1: top cymbal
    logic hh;   // bit 0: hi-hat
  } rhythm_regs_t;

  // B0..B8: key-on, block, F-number's top bits
  typedef struct packed {
    logic [1:0] unused;
    logic       kon;      // bit 5
    logic [2:0] block;    // bits 4..2: the octave
    logic [1:0] fnum_hi;  // bits 1..0: F-number bits 9..8
  } kon_reg_t;

  // C0..C8: outputs, feedback, connection
  typedef struct packed {
    logic       chd;  // bit 7: to output D
    logic       chc;  // bit 6: to C
    logic       chb;  // bit 5: to B, the right
    logic       cha;  // bit 4: to A, the left
    logic [2:0] fb;   // bits 3..1: feedback, in control_operators until part 6
    logic       cnt;  // bit 0: FM (0) or added (1)
  } ch_out_reg_t;

  // 104
  typedef struct packed {
    logic [1:0] unused;
    logic [5:0] conn;  // 4-op pairs: 3 in bank 0, 3 in bank 1
  } conn_reg_t;

  // 105
  typedef struct packed {
    logic [6:0] unused;
    logic       newm;  // bit 0: OPL3 mode (1) or OPL2
  } new_reg_t;

  // One byte of data, in each register's view
  typedef union packed {
    logic [7:0]   raw;     // 02, 03: the timer presets
    tctrl_reg_t   tctrl;   // 04
    nts_reg_t     nts;     // 08
    kon_reg_t     kon;     // B0..B8
    rhythm_regs_t bd;      // BD
    ch_out_reg_t  ch_out;  // C0..C8
    conn_reg_t    conn;    // 104
    new_reg_t     newm;    // 105
  } reg_data_t;

  //--------------------------------------
  // What the register file holds
  //--------------------------------------
  // 02, 03, 04 of bank 0: the timers
  typedef struct packed {
    logic [TIMER_W-1:0] t1;   // 02: timer 1 counts up from here
    logic [TIMER_W-1:0] t2;   // 03: timer 2
    logic               mt1;  // 04 bit 6: mask timer 1's flag
    logic               mt2;  // 04 bit 5
    logic               st2;  // 04 bit 1: start timer 2
    logic               st1;  // 04 bit 0
  } timer_regs_t;

  // Every chip-wide register in one struct
  typedef struct packed {
    timer_regs_t  timer;
    logic         nts;   // 08 bit 6: keyboard split
    rhythm_regs_t bd;
    logic [5:0]   conn;  // 104 bits 5..0: 4-op pairs, 3 in bank 0, 3 in bank 1
    logic         newm;  // 105 bit 0: OPL3 mode (1) or OPL2
  } glb_regs_t;

  // C0..C8 as the mix reads them: the outputs and CNT
  typedef struct packed {
    logic chd;  // to output D
    logic chc;  // to C
    logic chb;  // to B, the right
    logic cha;  // to A, the left
    logic cnt;  // FM (0) or added (1)
  } ch_out_t;

  // The outputs after a reset, and in OPL2 mode: A and B only
  localparam ch_out_t CH_OUT_OPL2 = '{chd: 1'b0, chc: 1'b0, chb: 1'b1, cha: 1'b1, cnt: 1'b0};

  //--------------------------------------
  // Part 3: the phase generator
  //--------------------------------------
  localparam int FNUM_W  = 10;
  localparam int PHASE_W = 10;  // the phase an operator reads: 1024 steps a turn
  localparam int ACC_W   = 19;  // the accumulator: the phase over 9 bits of fraction

  typedef logic [PHASE_W-1:0] phase_t;
  typedef logic [  ACC_W-1:0] phase_acc_t;

  // An operator: its bank, and its number in the bank
  typedef struct packed {
    logic       bank;
    logic [4:0] num;  // 0..17
  } op_id_t;

  localparam op_id_t OP_LAST = '{bank: 1'b1, num: 5'(OPERATORS - 1)};

  // An operator's pitch registers, as the phase generator reads them
  typedef struct packed {
    logic [FNUM_W-1:0] fnum;   // A0..A8, and B0..B8 bits 1..0
    logic [       2:0] block;  // B0..B8 bits 4..2: the octave
    logic [       3:0] mult;   // 20..35 bits 3..0: the multiple
    logic              vib;    // 20..35 bit 6: vibrato on
  } pitch_t;

  //--------------------------------------
  // Part 4: the log-sine and exponent tables, the 8 waveforms
  //--------------------------------------
  localparam int ENV_W  = 11;  // the envelope's attenuation, 0.1875 dB a step
  localparam int ROM_W  = 12;  // a table word
  localparam int ATT_W  = 15;  // an attenuation: 1/256 of an octave a step
  localparam int WAVE_W = 13;  // an operator's output, signed

  typedef logic        [ ENV_W-1:0] env_t;
  typedef logic        [ ROM_W-1:0] rom_word_t;
  typedef logic        [ ATT_W-1:0] att_t;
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

endpackage : opl3_regs_pkg
