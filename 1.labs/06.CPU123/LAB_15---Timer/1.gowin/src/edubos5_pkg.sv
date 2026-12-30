// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 15: the types of the lab's CPU. The RISC-V instruction
//   formats as packed structs, one union over them, the opcodes, and the
//   funct3/funct7 codes of the ALU and the branches; lab 13 adds the
//   SYSTEM instructions, the machine-mode CSRs and the trap causes, lab 14
//   mie, mip and the interrupt cause, lab 15 the timer interrupt's bits. Not
//   the eduBOS5 package of 2.rtl: this one grows lab by lab.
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

    FENCE  = 7'b0001111,  // memory order: one CPU, one memory, always in order
    SYSTEM = 7'b1110011   // the CSRs, ECALL, EBREAK, MRET, WFI
  } opcode_t;

  // the decoded instruction: one bit for each kind, set only for a legal
  // encoding. All 0: an illegal instruction
  typedef struct packed {
    logic ALUREG;  // [14]
    logic ALUIMM;  // [13]

    logic BRNCH;  // [12]
    logic JALR;   // [11]
    logic JAL;    // [10]
    logic AUIPC;  // [9]

    logic LUI;    // [8]
    logic LOAD;   // [7]
    logic STORE;  // [6]
    logic FENCE;  // [5]

    logic CSR;     // [4] CSRRW, CSRRS, CSRRC and their immediate forms
    logic ECALL;   // [3]
    logic EBREAK;  // [2]
    logic MRET;    // [1]
    logic WFI;     // [0]
  } instr_decode_t;

  // the SYSTEM instructions that are not CSR instructions: the whole word
  localparam logic [31:0] INSTR_ECALL  = 32'h0000_0073;
  localparam logic [31:0] INSTR_EBREAK = 32'h0010_0073;
  localparam logic [31:0] INSTR_MRET   = 32'h3020_0073;
  localparam logic [31:0] INSTR_WFI    = 32'h1050_0073;

  // funct3 of the CSR instructions: bit 2 the immediate form (uimm, the
  // rs1 field, is the value), bits 1:0 the operation; 0 is not one
  typedef enum logic [1:0] {
    CSR_NONE = 2'b00,
    CSR_RW   = 2'b01,  // write
    CSR_RS   = 2'b10,  // set the bits that are 1
    CSR_RC   = 2'b11   // clear the bits that are 1
  } csr_op_t;

  // the machine-mode CSRs of the lab's CPU. Address bits 11:10 = 3: read only
  typedef enum logic [11:0] {
    CSR_MSTATUS    = 12'h300,
    CSR_MISA       = 12'h301,
    CSR_MIE        = 12'h304,
    CSR_MTVEC      = 12'h305,
    CSR_MSTATUSH   = 12'h310,
    CSR_MSCRATCH   = 12'h340,
    CSR_MEPC       = 12'h341,
    CSR_MCAUSE     = 12'h342,
    CSR_MTVAL      = 12'h343,
    CSR_MIP        = 12'h344,
    CSR_MVENDORID  = 12'hF11,
    CSR_MARCHID    = 12'hF12,
    CSR_MIMPID     = 12'hF13,
    CSR_MHARTID    = 12'hF14,
    CSR_MCONFIGPTR = 12'hF15
  } csr_addr_t;

  // misa: MXL = 1 (32 bits); the extensions: I
  localparam logic [31:0] MISA_RV32I   = 32'h4000_0100;

  // mstatus: the bits the lab's CPU has; MPP reads 3, machine mode
  localparam int          MSTATUS_MIE  = 3;
  localparam int          MSTATUS_MPIE = 7;

  // mcause of the exceptions (bit 31 = 0), the ones this CPU takes
  typedef enum logic [3:0] {
    CAUSE_MISALIGNED_FETCH = 4'd0,
    CAUSE_ILLEGAL_INSTR    = 4'd2,
    CAUSE_BREAKPOINT       = 4'd3,
    CAUSE_ECALL_M          = 4'd11
  } cause_t;

  // mie and mip: the external interrupt's bit (MEIE, MEIP); mcause of an
  // interrupt has bit 31 set
  localparam int          MIE_MEI    = 11;
  localparam logic [31:0] MCAUSE_MEI = 32'h8000_000B;

  // and the timer interrupt's (MTIE, MTIP)
  localparam int          MIE_MTI    = 7;
  localparam logic [31:0] MCAUSE_MTI = 32'h8000_0007;

  // funct3 of the ALUREG and ALUIMM instructions
  typedef enum logic [2:0] {
    ADD_SUB = 3'b000,
    SLL     = 3'b001,
    SLT     = 3'b010,
    SLTU    = 3'b011,
    XOR     = 3'b100,
    SRL_SRA = 3'b101,
    OR      = 3'b110,
    AND     = 3'b111
  } funct3_alu_t;

  // funct7: picks ADD or SUB, SRL or SRA
  typedef enum logic [6:0] {
    SEL_FIRST  = 7'b0000000,  // ADD, SRL
    SEL_SECOND = 7'b0100000   // SUB, SRA
  } funct7_t;

  // funct3 of the BRANCH instructions
  typedef enum logic [2:0] {
    BEQ  = 3'b000,
    BNE  = 3'b001,
    BLT  = 3'b100,
    BGE  = 3'b101,
    BLTU = 3'b110,
    BGEU = 3'b111
  } funct3_brnch_t;

  // funct3 of the LOAD instructions: bits 1:0 the size (a byte, a
  // halfword, a word), bit 2 unsigned. The stores (SB, SH, SW) use the
  // same sizes
  typedef enum logic [2:0] {
    LB  = 3'b000,
    LH  = 3'b001,
    LW  = 3'b010,
    LBU = 3'b100,
    LHU = 3'b101
  } funct3_load_t;

  // 6 instruction groups: the part of the instruction above the opcode
  typedef struct packed {
    funct7_t     func7;  // [31:25]
    logic [4:0]  rs2;    // [24:20]
    logic [4:0]  rs1;    // [19:15]
    funct3_alu_t func3;  // [14:12]
    logic [4:0]  rd;     // [11:7]
  } grp_reg2reg_t;  // R-type: ALUREG

  typedef struct packed {
    logic [11:0] imm11_0;  // [31:20]
    logic [4:0]  rs1;      // [19:15]
    funct3_alu_t func3;    // [14:12]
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
    logic          imm12;    // [31]
    logic [10:5]   imm10_5;  // [30:25]
    logic [4:0]    rs2;      // [24:20]
    logic [4:0]    rs1;      // [19:15]
    funct3_brnch_t func3;    // [14:12]
    logic [4:1]    imm4_1;   // [11:8]
    logic          imm11;    // [7]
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
// Description: CPU123 lab 15: the timer
// -----------------------------------------------------------------------------
