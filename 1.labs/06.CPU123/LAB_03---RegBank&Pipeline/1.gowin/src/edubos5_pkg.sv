// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 3: the types of the lab's CPU. The RISC-V instruction
//   formats as packed structs, one union over them, the opcodes. Not the eduBOS5
//   package of 2.rtl: this one grows lab by lab.
//==========================================================================

package edubos5_pkg;

  // bare essentials
  typedef enum logic {
    LO = 1'b0,
    HI = 1'b1
  } bin_t;

  typedef logic [31:0] cpu_data_t;

  typedef logic [31:2] cpu_pc_t;  // program counter: 4 GByte of code in 4-byte words

  // instruction opcode, with its decode
  typedef enum logic [6:0] {
    ALUREG = 7'b0110011,  // ALU data instructions
    ALUIMM = 7'b0010011,

    BRNCH = 7'b1100011,  // code flow instructions
    JALR  = 7'b1100111,
    JAL   = 7'b1101111,
    AUIPC = 7'b0010111,

    LUI   = 7'b0110111,  // upper immediate, load and store instructions
    LOAD  = 7'b0000011,
    STORE = 7'b0100011,

    SYSTEM = 7'b1110011  // special
  } opcode_t;

  typedef struct packed {
    logic ALUREG;  // [9]
    logic ALUIMM;  // [8]

    logic BRNCH;  // [7]
    logic JALR;   // [6]
    logic JAL;    // [5]
    logic AUIPC;  // [4]

    logic LUI;    // [3]
    logic LOAD;   // [2]
    logic STORE;  // [1]

    logic SYSTEM;  // [0]
  } instr_decode_t;

  // 6 instruction groups: the part of the instruction above the opcode
  typedef struct packed {
    logic [6:0] func7;  // [31:25]
    logic [4:0] rs2;    // [24:20]
    logic [4:0] rs1;    // [19:15]
    logic [2:0] func3;  // [14:12]
    logic [4:0] rd;     // [11:7]
  } grp_reg2reg_t;  // R-type: ALUREG

  typedef struct packed {
    logic [11:0] imm11_0;  // [31:20]
    logic [4:0]  rs1;      // [19:15]
    logic [2:0]  func3;    // [14:12]
    logic [4:0]  rd;       // [11:7]
  } grp_imm_t;  // I-type: ALUIMM, LOAD, JALR

  typedef struct packed {
    logic [31:12] imm31_12;  // [31:12]
    logic [4:0]   rd;        // [11:7]
  } grp_uimm_t;  // U-type: LUI, AUIPC

  typedef struct packed {
    logic [11:5] imm11_5;  // [31:25]
    logic [4:0]  rs2;      // [24:20]
    logic [4:0]  rs1;      // [19:15]
    logic [2:0]  func3;    // [14:12]
    logic [4:0]  imm4_0;   // [11:7]
  } grp_store_t;  // S-type: STORE

  typedef struct packed {
    logic        imm12;    // [31]
    logic [10:5] imm10_5;  // [30:25]
    logic [4:0]  rs2;      // [24:20]
    logic [4:0]  rs1;      // [19:15]
    logic [2:0]  func3;    // [14:12]
    logic [4:1]  imm4_1;   // [11:8]
    logic        imm11;    // [7]
  } grp_brnch_t;  // B-type: BRANCH

  typedef struct packed {
    logic         imm20;     // [31]
    logic [10:1]  imm10_1;   // [30:21]
    logic         imm11;     // [20]
    logic [19:12] imm19_12;  // [19:12]
    logic [4:0]   rd;        // [11:7]
  } grp_jump_t;  // J-type: JAL

  // one name for each view of bits [31:7]
  typedef union packed {
    grp_reg2reg_t reg2reg;  // [31:7] group 1
    grp_imm_t     imm;      // [31:7] group 2
    grp_uimm_t    uimm;     // [31:7] group 3
    grp_store_t   store;    // [31:7] group 4
    grp_brnch_t   brnch;    // [31:7] group 5
    grp_jump_t    jump;     // [31:7] group 6
  } grp_t;

  // the whole instruction: the opcode, and the part it selects
  typedef struct packed {
    grp_t    grp;     // [31:7]
    opcode_t opcode;  // [6:0]
  } instr_t;

endpackage : edubos5_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 3: register file and pipeline
// -----------------------------------------------------------------------------
