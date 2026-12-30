// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 12: the smallest OPL3's types and its step table.
//
//   One 8-bit adder does every wide sum, a byte a clock. Its A side reads
//   a scratch file in LUT RAM (TMP), or the mix's sums (MIX); its B side
//   reads the byte bus: the block RAM, the DSP's product, the operator's
//   fields. A step table in block RAM says, clock by clock, which.
//
//   A frame (a sample) at 108 MHz: 2176 clocks.
//     1..66       the write log goes into the registers
//     70..1930    36 slots of 51 steps, then a tail of 25
//   A slot: the mix of the operator before (steps 0..11), while this
//   operator's registers are read; then its sums (12..50).
//==========================================================================

package opl3b_pkg;

  import opl3_regs_pkg::*;

  //--------------------------------------
  // The frame
  //--------------------------------------
  localparam int LOG_N = 64;  // host writes a frame, at most
  localparam int DRAIN = LOG_N + 2;  // the log's replay: a write a clock, 2 to start
  localparam int SLOT_STEPS = 51;
  localparam int TAIL_STEPS = 25;  // the last mix, the outputs, the timers
  localparam int SWEEP_CLKS = DRAIN + 3 + SLOTS * SLOT_STEPS + TAIL_STEPS;  // 1930

  //--------------------------------------
  // The block RAM of registers and state: 2048 bytes
  //   {0, 0, bank, register}         the host's registers, 20..F5 and the rest
  //   {1, bank, operator, byte}      an operator's state: 16 bytes
  //--------------------------------------
  localparam int MEM_AW = 11;

  typedef logic [MEM_AW-1:0] mem_addr_t;

  // An operator's state bytes. acc is kept 7 bits up, so the phase,
  // acc[18:9], is bytes 6 and 7: A' = acc << 7
  typedef enum logic [3:0] {
    SB_LVL0 = 4'd0,  // level [7:0]
    SB_LVL1 = 4'd1,  // {gen, 5 unused bits, level [8]}
    SB_ACC0 = 4'd4,  // A' [7:0]: acc [0], then 7 zeros
    SB_ACC1 = 4'd5,  // A' [15:8]: acc [8:1]
    SB_ACC2 = 4'd6,  // A' [23:16]: acc [16:9], the phase's low byte
    SB_ACC3 = 4'd7,  // A' [31:24]: acc [18:17] in bits 1..0
    SB_Y    = 4'd8   // the outputs of the last two samples: 8 + 2 x parity + hi
  } state_byte_e;

  //--------------------------------------
  // The scratch file, TMP: 16 bytes of LUT RAM
  //--------------------------------------
  typedef enum logic [3:0] {
    T_LAST0 = 4'd0,   // the output a sample ago
    T_LAST1 = 4'd1,
    T_OUT0  = 4'd2,   // this sample's output
    T_OUT1  = 4'd3,
    T_STEP0 = 4'd4,   // the phase step, as A'
    T_STEP1 = 4'd5,
    T_STEP2 = 4'd6,
    T_STEP3 = 4'd7,
    T_MOD0  = 4'd8,   // the phase modulation
    T_MOD1  = 4'd9,
    T_LVL0  = 4'd10,  // the envelope's level
    T_LVL1  = 4'd11,
    T_ATT0  = 4'd12,  // the attenuation
    T_ATT1  = 4'd13
  } tmp_e;

  // The mix's sums, MIX: 16 bytes of LUT RAM, {output, byte}; 3 bytes a sum
  function automatic logic [3:0] mix_at(input out_e o, input logic [1:0] k);
    return {o, k};
  endfunction

  //--------------------------------------
  // A step's control word
  //--------------------------------------
  // The block RAM's read: a byte arrives a clock later
  typedef enum logic [4:0] {
    RD_NONE = 5'd0,
    RD_A0X  = 5'd1,   // channel X's A0: the F-number's low byte
    RD_B0X  = 5'd2,   // its B0: block, the F-number's top bits
    RD_C0X  = 5'd3,   // its C0: FB, CNT
    RD_C0Y  = 5'd4,   // channel Y's C0: the outputs, CNT
    RD_R20  = 5'd5,   // the operator's 20..35
    RD_R40  = 5'd6,   // 40..55
    RD_R60  = 5'd7,   // 60..75
    RD_R80  = 5'd8,   // 80..95
    RD_E0   = 5'd9,   // E0..F5
    RD_LVL0 = 5'd10,  // the state
    RD_LVL1 = 5'd11,
    RD_ACC0 = 5'd12,
    RD_ACC1 = 5'd13,
    RD_ACC2 = 5'd14,
    RD_ACC3 = 5'd15,
    RD_YO0  = 5'd16,  // the output a sample ago
    RD_YO1  = 5'd17,
    RD_YC0  = 5'd18,  // the output two samples ago
    RD_YC1  = 5'd19,
    RD_YP0  = 5'd20,  // the output of the operator 3 slots before: FM
    RD_YP1  = 5'd21
  } rd_e;

  // The block RAM's write: the last step's sum
  typedef enum logic [3:0] {
    WR_NONE = 4'd0,
    WR_LVL0 = 4'd1,
    WR_LVL1 = 4'd2,  // with the new gen
    WR_ACC0 = 4'd3,
    WR_ACC1 = 4'd4,
    WR_ACC2 = 4'd5,
    WR_ACC3 = 4'd6,
    WR_Y0   = 4'd7,  // this sample's output
    WR_Y1   = 4'd8
  } wr_e;

  // The adder's A side
  typedef enum logic [1:0] {
    A_ZERO = 2'd0,
    A_TMP  = 2'd1,  // TMP at ta
    A_MIX  = 2'd2,  // MIX at ta; the sum goes back there
    A_VIB  = 2'd3   // the vibrato, signed: the F-number is on B
  } a_e;

  // The adder's B side: the byte bus
  typedef enum logic [4:0] {
    B_ZERO    = 5'd0,
    B_MEM     = 5'd1,   // the block RAM's byte
    B_TMP     = 5'd2,   // TMP: in the mix, the output at hand
    B_TMPX2   = 5'd3,   // TMP x 2: a drum counts twice
    B_SEXT    = 5'd4,   // the sign of the last TMP byte
    B_P0M     = 5'd5,   // the DSP's product, byte 0, bit 7 only
    B_P1      = 5'd6,
    B_P2      = 5'd7,
    B_P3      = 5'd8,
    B_FN_LO   = 5'd9,   // the F-number
    B_FN_HI   = 5'd10,
    B_PH_LO   = 5'd11,  // the phase, or a drum's
    B_PH_HI   = 5'd12,
    B_LVL8_LO = 5'd13,  // the level x 8
    B_LVL8_HI = 5'd14,
    B_TL32_LO = 5'd15,  // TL x 32
    B_TL32_HI = 5'd16,
    B_KSL8_LO = 5'd17,  // KSL x 8
    B_KSL8_HI = 5'd18,
    B_TREM8   = 5'd19,  // the tremolo x 8
    B_ROM_LO  = 5'd20,  // the table's word: the log-sine
    B_ROM_HI  = 5'd21,
    B_ROM2_LO = 5'd22,  // the word x 2: the exponent
    B_ROM2_HI = 5'd23,
    B_DECAY   = 5'd24   // the decay's step: 1, 2 or 4
  } b_e;

  // The carry in
  typedef enum logic [1:0] {
    C_ZERO  = 2'd0,
    C_CARRY = 2'd1,  // the last step's carry out: the next byte
    C_VNEG  = 2'd2   // the vibrato's sign: 1 subtracts
  } cin_e;

  // The DSP's A side: a byte of the sum, low or high
  typedef enum logic [1:0] {
    LDA_NONE = 2'd0,
    LDA_LO   = 2'd1,
    LDA_HI   = 2'd2   // sign-extended to 18 bits
  } lda_e;

  // The DSP's B side: a power of two, or the multiple
  typedef enum logic [2:0] {
    LDB_NONE   = 3'd0,
    LDB_STEP   = 3'd1,  // MULT x 2 << (block + 5): the phase step
    LDB_FB     = 3'd2,  // 1 << (FB + 7): the feedback's shift
    LDB_ATTACK = 3'd3,  // 1 << (shift + 1): the attack's shift
    LDB_EXP    = 3'd4   // 1 << (16 - att [11:8]): the exponent's shift
  } ldb_e;

  // The table ROM's read
  typedef enum logic [1:0] {
    ROM_NONE = 2'd0,
    ROM_WAVE = 2'd1,  // the log-sine at the phase
    ROM_EXP  = 2'd2   // the exponent at att [7:0]
  } rom_e;

  // What else a step does
  typedef enum logic [3:0] {
    SP_NONE   = 4'd0,
    SP_ACC    = 4'd1,   // a key-on: the phase starts from 0
    SP_MOD    = 4'd2,   // the modulation: feedback, FM or none
    SP_PH_LO  = 4'd3,   // take the phase
    SP_PH_HI  = 4'd4,   // and the noise moves on
    SP_LV     = 4'd5,   // the envelope's step
    SP_ATT_LO = 4'd6,   // take att [7:0]: the exponent's address
    SP_ATT_HI = 4'd7,   // take att [14:8]: the shift, quiet
    SP_OUT_LO = 4'd8,   // the output's sign; keep how the mix takes it
    SP_OUT_HI = 4'd9,
    SP_MIX    = 4'd10,  // the mix: on, twice, late, the first operator
    SP_OUTS   = 4'd11,  // an output: clamp it to 16 bits
    SP_TICK   = 4'd12   // the chip's timers move on
  } sp_e;

  typedef struct packed {
    rd_e        rd;   // [34:30]
    wr_e        wr;   // [29:26]
    logic [3:0] ta;   // [25:22] TMP's address, or MIX's
    a_e         a;    // [21:20]
    b_e         b;    // [19:15]
    logic       inv;  // [14]   B inverted
    cin_e       cin;  // [13:12]
    logic       we;   // [11]   the sum to TMP, or to MIX
    lda_e       lda;  // [10:9]
    ldb_e       ldb;  // [8:6]
    rom_e       rom;  // [5:4]
    sp_e        sp;   // [3:0]
  } uc_t;

  localparam int UC_AW = 6;
  localparam int UC_MIX = 12;  // the tail starts with steps 0..11: the last operator's mix
  localparam int UC_TAIL = SLOT_STEPS;  // then its own 13 at 51..63
  localparam int UC_N = 2 ** UC_AW;
  localparam logic [UC_AW-1:0] UC_IDLE = UC_AW'(44);  // step 44: a NOP

  localparam uc_t UC_NOP = '{
      rd: RD_NONE,
      wr: WR_NONE,
      ta: 4'd0,
      a: A_ZERO,
      b: B_ZERO,
      inv: 1'b0,
      cin: C_ZERO,
      we: 1'b0,
      lda: LDA_NONE,
      ldb: LDB_NONE,
      rom: ROM_NONE,
      sp: SP_NONE
  };

  //--------------------------------------
  // The step table. A read's byte is there a step later; a write takes
  // the step before's sum; the DSP's product, two steps after its A
  //--------------------------------------
  // the mix: the sum's byte k, and the operator's output byte k
  function automatic uc_t mix(input out_e o, input int k, input rd_e rd);
    return
    '{
        rd: rd,
        wr: WR_NONE,
        ta: mix_at(o, 2'(k)),
        a: A_MIX,
        b: (k == 2) ? B_SEXT : B_TMP,
        inv: 1'b0,
        cin: (k == 0) ? C_ZERO : C_CARRY,
        we: 1'b1,
        lda: LDA_NONE,
        ldb: LDB_NONE,
        rom: ROM_NONE,
        sp: SP_MIX
    }
    ;
  endfunction

  // a sum's byte into TMP, maybe the DSP's A too
  function automatic uc_t alu(
      input rd_e  rd,
      input wr_e  wr,
      input tmp_e ta,
      input a_e   a,
      input b_e   b,
      input cin_e cin,
      input logic we,
      input lda_e lda,
      input ldb_e ldb,
      input sp_e  sp
  );
    return
    '{
        rd: rd,
        wr: wr,
        ta: ta,
        a: a,
        b: b,
        inv: 1'b0,
        cin: cin,
        we: we,
        lda: lda,
        ldb: ldb,
        rom: ROM_NONE,
        sp: sp
    }
    ;
  endfunction

  // the output stage: byte k of output o's sum
  function automatic uc_t outs(input out_e o, input logic [1:0] k);
    return
    '{
        rd: RD_NONE,
        wr: WR_NONE,
        ta: mix_at(o, k),
        a: A_MIX,
        b: B_ZERO,
        inv: 1'b0,
        cin: C_ZERO,
        we: 1'b0,
        lda: LDA_NONE,
        ldb: LDB_NONE,
        rom: ROM_NONE,
        sp: SP_OUTS
    }
    ;
  endfunction

  function automatic uc_t with_rom(input uc_t u, input rom_e rom);
    uc_t r;
    r     = u;
    r.rom = rom;
    return r;
  endfunction

  function automatic uc_t with_inv(input uc_t u);
    uc_t r;
    r     = u;
    r.inv = 1'b1;
    return r;
  endfunction

  // One slot, steps 0..50, then the tail at UC_TAIL. Step: what the adder
  // does; the read is for the step after
  localparam uc_t UCODE[UC_N] = '{
      // 0..11  the mix of the operator before; read this one's registers
      mix
      (
          OUT_A, 0, RD_A0X
      ),
      mix(OUT_A, 1, RD_B0X),
      mix(OUT_A, 2, RD_R20),
      mix(OUT_B, 0, RD_R40),
      mix(OUT_B, 1, RD_R60),
      mix(OUT_B, 2, RD_R80),
      mix(OUT_C, 0, RD_E0),
      mix(OUT_C, 1, RD_C0X),
      mix(OUT_C, 2, RD_C0Y),
      mix(OUT_D, 0, RD_LVL1),
      mix(OUT_D, 1, RD_LVL0),
      mix(OUT_D, 2, RD_NONE),
      // 12, 13  f = F-number +- vibrato, to the DSP's A; B: MULT x 2 << block
      alu
      (
          RD_NONE, WR_NONE, T_LAST0, A_VIB, B_FN_LO, C_VNEG, 1'b0, LDA_LO, LDB_NONE, SP_NONE
      ),
      alu(RD_YO0, WR_NONE, T_LAST0, A_VIB, B_FN_HI, C_CARRY, 1'b0, LDA_HI, LDB_STEP, SP_NONE),
      // 14, 15  the output a sample ago to TMP
      alu
      (
          RD_YO1, WR_NONE, T_LAST0, A_ZERO, B_MEM, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE
      ),
      alu(RD_NONE, WR_NONE, T_LAST1, A_ZERO, B_MEM, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE),
      // 16..19  the phase step, from the DSP, to TMP
      alu
      (
          RD_NONE, WR_NONE, T_STEP0, A_ZERO, B_P0M, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE
      ),
      alu(RD_NONE, WR_NONE, T_STEP1, A_ZERO, B_P1, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE),
      alu(RD_NONE, WR_NONE, T_STEP2, A_ZERO, B_P2, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE),
      alu(RD_YC0, WR_NONE, T_STEP3, A_ZERO, B_P3, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE),
      // 20, 21  the feedback: the last two outputs, summed, to the DSP's A
      alu
      (
          RD_YC1, WR_NONE, T_LAST0, A_TMP, B_MEM, C_ZERO, 1'b0, LDA_LO, LDB_NONE, SP_NONE
      ),
      alu(RD_ACC0, WR_NONE, T_LAST1, A_TMP, B_MEM, C_CARRY, 1'b0, LDA_HI, LDB_FB, SP_NONE),
      // 22..25  acc + step, written back a step later
      alu
      (
          RD_ACC1, WR_NONE, T_STEP0, A_TMP, B_MEM, C_ZERO, 1'b0, LDA_NONE, LDB_NONE, SP_ACC
      ),
      alu(RD_ACC2, WR_ACC0, T_STEP1, A_TMP, B_MEM, C_CARRY, 1'b0, LDA_NONE, LDB_NONE, SP_ACC),
      alu(RD_ACC3, WR_ACC1, T_STEP2, A_TMP, B_MEM, C_CARRY, 1'b0, LDA_NONE, LDB_NONE, SP_ACC),
      alu(RD_YP0, WR_ACC2, T_STEP3, A_TMP, B_MEM, C_CARRY, 1'b0, LDA_NONE, LDB_NONE, SP_ACC),
      // 26, 27  the modulation to TMP: the feedback's product, FM, or 0
      alu
      (
          RD_YP1, WR_ACC3, T_MOD0, A_ZERO, B_P2, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_MOD
      ),
      alu(RD_NONE, WR_NONE, T_MOD1, A_ZERO, B_P3, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_MOD),
      // 28, 29  the phase + the modulation
      alu
      (
          RD_NONE, WR_NONE, T_MOD0, A_TMP, B_PH_LO, C_ZERO, 1'b0, LDA_NONE, LDB_NONE, SP_PH_LO
      ),
      alu(RD_NONE, WR_NONE, T_MOD1, A_TMP, B_PH_HI, C_CARRY, 1'b0, LDA_NONE, LDB_NONE, SP_PH_HI),
      // 30, 31  att = level x 8, also to the DSP's A for the attack; read the log-sine
      with_rom
      (
          alu
          (
              RD_NONE, WR_NONE, T_ATT0, A_ZERO, B_LVL8_LO, C_ZERO, 1'b1, LDA_LO, LDB_NONE, SP_NONE
          ),
          ROM_WAVE
      ),
      alu(RD_LVL0, WR_NONE, T_ATT1, A_ZERO, B_LVL8_HI, C_ZERO, 1'b1, LDA_HI, LDB_ATTACK, SP_NONE),
      // 32, 33  the level to TMP
      alu
      (
          RD_LVL1, WR_NONE, T_LVL0, A_ZERO, B_MEM, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE
      ),
      alu(RD_NONE, WR_NONE, T_LVL1, A_ZERO, B_MEM, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE),
      // 34, 35  the new level: + the attack's -(level >> k) - 1, or the decay's step
      with_inv
      (
          alu(RD_NONE, WR_NONE, T_LVL0, A_TMP, B_P1, C_ZERO, 1'b0, LDA_NONE, LDB_NONE, SP_LV)
      ),
      with_inv
      (
          alu(RD_NONE, WR_LVL0, T_LVL1, A_TMP, B_P2, C_CARRY, 1'b0, LDA_NONE, LDB_NONE, SP_LV)
      ),
      // 36..41  att + TL x 32 + KSL x 8 + the tremolo x 8
      alu
      (
          RD_NONE, WR_LVL1, T_ATT0, A_TMP, B_TL32_LO, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE
      ),
      alu(RD_NONE, WR_NONE, T_ATT1, A_TMP, B_TL32_HI, C_CARRY, 1'b1, LDA_NONE, LDB_NONE, SP_NONE),
      alu(RD_NONE, WR_NONE, T_ATT0, A_TMP, B_KSL8_LO, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE),
      alu(RD_NONE, WR_NONE, T_ATT1, A_TMP, B_KSL8_HI, C_CARRY, 1'b1, LDA_NONE, LDB_NONE, SP_NONE),
      alu(RD_NONE, WR_NONE, T_ATT0, A_TMP, B_TREM8, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_NONE),
      alu(RD_NONE, WR_NONE, T_ATT1, A_TMP, B_ZERO, C_CARRY, 1'b1, LDA_NONE, LDB_NONE, SP_NONE),
      // 42, 43  att + the log-sine; read the exponent at att [7:0]
      alu
      (
          RD_NONE, WR_NONE, T_ATT0, A_TMP, B_ROM_LO, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_ATT_LO
      ),
      with_rom
      (
          alu
          (
              RD_NONE,
              WR_NONE,
              T_ATT1,
              A_TMP,
              B_ROM_HI,
              C_CARRY,
              1'b1,
              LDA_NONE,
              LDB_NONE,
              SP_ATT_HI
          ),
          ROM_EXP
      ),
      // 44  the exponent's read: the table ROM has two clocks
      UC_NOP,
      // 45, 46  the exponent x 2 to the DSP's A; B: 1 << (16 - shift)
      alu
      (
          RD_NONE, WR_NONE, T_ATT0, A_ZERO, B_ROM2_LO, C_ZERO, 1'b0, LDA_LO, LDB_NONE, SP_NONE
      ),
      alu(RD_NONE, WR_NONE, T_ATT0, A_ZERO, B_ROM2_HI, C_ZERO, 1'b0, LDA_HI, LDB_EXP, SP_NONE),
      // 47  the DSP's turn
      UC_NOP,
      // 48..50  the output, its sign; to TMP for the mix, to the state
      alu
      (
          RD_NONE, WR_NONE, T_OUT0, A_ZERO, B_P2, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_OUT_LO
      ),
      alu(RD_NONE, WR_Y0, T_OUT1, A_ZERO, B_P3, C_ZERO, 1'b1, LDA_NONE, LDB_NONE, SP_OUT_HI),
      alu(RD_NONE, WR_Y1, T_LAST0, A_ZERO, B_ZERO, C_ZERO, 1'b0, LDA_NONE, LDB_NONE, SP_NONE),
      // 51..62, the tail after its mix: each output, the top byte, then high, low; clamped
      outs
      (
          OUT_A, 2
      ),
      outs(OUT_A, 1),
      outs(OUT_A, 0),
      outs(OUT_B, 2),
      outs(OUT_B, 1),
      outs(OUT_B, 0),
      outs(OUT_C, 2),
      outs(OUT_C, 1),
      outs(OUT_C, 0),
      outs(OUT_D, 2),
      outs(OUT_D, 1),
      outs(OUT_D, 0),
      // 63  the timers
      alu
      (
          RD_NONE, WR_NONE, T_LAST0, A_ZERO, B_ZERO, C_ZERO, 1'b0, LDA_NONE, LDB_NONE, SP_TICK
      )
  };

  //--------------------------------------
  // What the mix takes of an operator (part 11's)
  //--------------------------------------
  typedef struct packed {
    logic [OUTS-1:0] on;     // [4:1] D, C, B, A: it counts there
    logic            twice;  // [0]   a drum: twice
  } mix_wt_t;

endpackage : opl3b_pkg
