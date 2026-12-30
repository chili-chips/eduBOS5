// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 11: the small OPL3's types. Its two block RAMs, their
//   pages and words; a slot's four steps; the stages of the sweep.
//
//   Both RAMs: 256 words of 32 bits, four byte lanes. The address is
//   {page, bank, index}: an operator's index is its offset or its number,
//   a channel's its number.
//==========================================================================

package opl3s_pkg;

  import opl3_regs_pkg::*;

  //--------------------------------------
  // The block RAMs
  //--------------------------------------
  localparam int RAM_AW = 8;
  localparam int LANES  = 4;

  typedef logic [RAM_AW-1:0] ram_addr_t;

  typedef logic [8*LANES-1:0] ram_word_t;

  typedef logic [LANES-1:0] ram_be_t;

  //--------------------------------------
  // The sweep: a slot is 4 steps; an operator takes 3 slots
  //--------------------------------------
  localparam int STEPS = 4;

  typedef logic [STEPS-1:0] step_t;  // one-hot: step 0 is bit 0

  // An operator in a stage: R reads, C computes, M mixes
  typedef struct packed {
    logic   en;  // [6]
    op_id_t op;  // [5:0]
  } stage_t;

  //--------------------------------------
  // The register RAM: written by the host, read by the sweep
  //--------------------------------------
  typedef enum logic [1:0] {
    PG_OP = 2'd0,  // an operator's 20, 40, 60, 80: by {bank, offset}
    PG_WS = 2'd1,  // its E0, in lane 0
    PG_CH = 2'd2   // a channel's A0, B0, C0: by {bank, channel}
  } reg_page_e;

  localparam int REG_WORDS = 3 * 64;  // the pages the clear writes

  typedef struct packed {
    r80_t r80;  // [31:24]
    r60_t r60;  // [23:16]
    r40_t r40;  // [15:8]
    r20_t r20;  // [7:0]
  } op_word_t;

  // C0 as kept: its routing as opl3_regs takes it, A and B in OPL2 mode
  typedef struct packed {
    logic [7:0]  unused;   // [31:24]
    ch_out_reg_t c0;       // [23:16]
    logic [2:0]  pad;      // [15:13]
    logic [2:0]  block;    // [12:10] B0 bits 4..2
    logic [1:0]  fnum_hi;  // [9:8]  B0 bits 1..0
    logic [7:0]  a0;       // [7:0]
  } ch_word_t;

  // After the reset a channel plays on A and B, as opl3_regs' ch_out
  localparam ch_out_reg_t C0_RESET = '{
      chd: 1'b0,
      chc: 1'b0,
      chb: 1'b1,
      cha: 1'b1,
      fb: 3'd0,
      cnt: 1'b0
  };

  //--------------------------------------
  // The state RAM: read and written by the sweep only
  //--------------------------------------
  typedef enum logic [1:0] {
    PG_EG  = 2'd0,  // the phase and the envelope: by {bank, num}
    PG_OUT = 2'd1   // the last two outputs: the feedback, the mix's late side
  } state_page_e;

  typedef struct packed {
    logic [1:0] pad;  // [31:30]
    eg_slot_t   eg;   // [29:19]
    phase_acc_t acc;  // [18:0]
  } eg_word_t;

  // Always a whole word: no byte enables
  typedef struct packed {
    logic [2:0] pad1;  // [31:29]
    wave_t      y1;    // [28:16] the last output
    logic [2:0] pad0;  // [15:13]
    wave_t      y2;    // [12:0] the one before
  } out_word_t;

  //--------------------------------------
  // What the mix takes of an operator
  //--------------------------------------
  typedef struct packed {
    logic [OUTS-1:0] on;     // [4:1] D, C, B, A: it counts there
    logic            twice;  // [0]   a drum: twice
  } mix_wt_t;

endpackage : opl3s_pkg
