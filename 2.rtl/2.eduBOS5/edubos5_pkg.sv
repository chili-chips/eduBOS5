// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//  Common declarations used within eduBos5 processor design
//==========================================================================

package edubos5_pkg;

  //bare essentials
  typedef enum logic {
    LO = 1'b0,
    HI = 1'b1
  } bin_t;

  typedef logic [31:0] cpu_data_t;

  typedef logic [31:2] cpu_pc_t;  // program counter for up to 4GByte code space in 4-byte words

  typedef logic [31:0] cpu_addr_t;  // data address for up to 4GByte, 2 LSBs select the byte

  //instruction opcode with corresponding decode
  typedef enum logic [6:0] {
    ALUREG = 7'b0110011,  //-\ ALU Data
    ALUIMM = 7'b0010011,  //-/ instructions

    BRNCH = 7'b1100011,  //-\ Code flow
    JALR  = 7'b1100111,  // | instructions
    JAL   = 7'b1101111,  // |
    AUIPC = 7'b0010111,  //-/

    LUI   = 7'b0110111,  //-\ Load/Store
    LOAD  = 7'b0000011,  // | instructions
    STORE = 7'b0100011,  //-/

    FENCE = 7'b0001111,  //- memory ordering, nop for now

    CUSTOM0 = 7'b0001011,  //- custom-0: the CFU (PLUS_CFU), else a halt

    SYSTEM = 7'b1110011  //- special
  } opcode_t;

  typedef struct packed {
    logic CFU;     //[14] PLUS_CFU: a custom-0 instruction, for the CFU
    logic MRET;    //[13] PLUS_RTOS: back from a trap, to mepc
    logic TRAP;    //[12] PLUS_RTOS: ecall, or an interrupt taken in place of the instruction
    logic CNT;     //[11] a CSR read: a counter (PLUS_COUNTERS) or machine CSR (PLUS_IRQ); no halt
    logic ALUREG;  //[10]
    logic ALUIMM;  //[9]

    logic BRNCH;  //[8]
    logic JALR;   //[7]
    logic JAL;    //[6]
    logic AUIPC;  //[5]

    logic LUI;    //[4]
    logic LOAD;   //[3]
    logic STORE;  //[2]

    logic FENCE;  //[1]

    logic SYSTEM;  //[0]
  } instr_decode_t;

  //funct3 types for ALUIMM, ALUREG instructions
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

  //funct3 types for BRANCH instructions
  typedef enum logic [2:0] {
    BEQ  = 3'b000,
    BNE  = 3'b001,
    BLT  = 3'b100,
    BGE  = 3'b101,
    BLTU = 3'b110,
    BGEU = 3'b111
  } funct3_brnch_t;

  //funct3 types for LOAD instructions
  typedef enum logic [2:0] {
    LB  = 3'b000,
    LH  = 3'b001,
    LW  = 3'b010,
    LBU = 3'b100,
    LHU = 3'b101
  } funct3_load_t;

  //funct3 types for STORE instructions
  typedef enum logic [2:0] {
    SB = 3'b000,
    SH = 3'b001,
    SW = 3'b010
  } funct3_store_t;

  //Write-enable, byte select
  typedef enum logic [3:0] {
    NOWR      = 4'b0000,
    BYTE1     = 4'b0001,
    BYTE2     = 4'b0010,
    BYTE3     = 4'b0100,
    BYTE4     = 4'b1000,
    HALFWORD1 = 4'b0011,
    HALFWORD2 = 4'b1100,
    WORD      = 4'b1111
  } we_bs_t;

  //funct7 types
  typedef enum logic [6:0] {
    SEL_FIRST  = 7'b000_0000,  //default, or selects first (ADD_SUB ADD would be selected)
    SEL_SECOND = 7'b010_0000,
    SEL_MULDIV = 7'b000_0001   //RV32M, ALUREG only (PLUS_HW_MUL)
  } funct7_t;  //only ALUREG and ALUIMM instr

  //shared func3 fields differentiated in grp_imm_t
  // 6 instruction type groups (part that's selected by opcode)
  typedef struct packed {
    funct7_t     func7;  // [31:25]
    logic [4:0]  rs2;    // [24:20]
    logic [4:0]  rs1;    // [19:15]
    funct3_alu_t func3;  // [14:12]
    logic [4:0]  rd;     // [11:7]
  } grp_reg2reg_t;

  typedef struct packed {
    logic [11:0]  imm11_0;  // [31:20]
    logic [4:0]   rs1;      // [19:15]
    funct3_load_t func3;    // [14:12]
    logic [4:0]   rd;       // [11:7]
  } grp_imm_t;  // for LOAD instruction

  typedef struct packed {
    logic [31:12] imm31_12;  // [31:12]
    logic [4:0]   rd;        // [11:7]
  } grp_uimm_t;  // for LUI instruction

  typedef struct packed {
    logic [11:5]   imm11_5;  // [31:25]
    logic [4:0]    rs2;      // [24:20]
    logic [4:0]    rs1;      // [19:15]
    funct3_store_t func3;    // [14:12]
    logic [4:0]    imm4_0;   // [11:7]
  } grp_store_t;  // for STORE instruction

  typedef struct packed {
    logic          imm12;    // [31]
    logic [10:5]   imm10_5;  // [30:25]
    logic [4:0]    rs2;      // [24:20]
    logic [4:0]    rs1;      // [19:15]
    funct3_brnch_t func3;    // [14:12]
    logic [4:1]    imm4_1;   // [11:8]
    logic          imm11;    // [7]
  } grp_brnch_t;  // for BRANCH instruction

  typedef struct packed {
    logic         imm20;     // [31]
    logic [10:1]  imm10_1;   // [30:21]
    logic         imm11;     // [20]
    logic [19:12] imm19_12;  // [19:12]
    logic [4:0]   rd;        // [11:7]
  } grp_jump_t;  // for JUMP instruction

  //funct3 of a SYSTEM instruction (Zicsr): the CSR operation, and its source
  typedef enum logic [1:0] {
    CSR_PRIV = 2'b00,  // not a CSR access: ecall, ebreak, mret, wfi
    CSR_RW   = 2'b01,  // csrrw:  CSR = src
    CSR_RS   = 2'b10,  // csrrs:  CSR = CSR | src (a set)
    CSR_RC   = 2'b11   // csrrc:  CSR = CSR & ~src (a clear)
  } csr_op_t;

  typedef struct packed {
    logic    uimm;  //[14] 1: src is the 5-bit rs1 field itself (csrr*i)
    csr_op_t op;    //[13:12]
  } funct3_csr_t;

  //the CSRs PLUS_RTOS keeps; any other reads as 0 (mhartid: hart 0)
  typedef enum logic [11:0] {
    CSR_MSTATUS = 12'h300,
    CSR_MIE     = 12'h304,
    CSR_MTVEC   = 12'h305,
    CSR_MEPC    = 12'h341,
    CSR_MCAUSE  = 12'h342,
    CSR_MIP     = 12'h344
  } csr_addr_t;

  //the privileged instructions: SYSTEM, funct3 CSR_PRIV, told apart by [31:20]
  typedef enum logic [11:0] {
    ECALL  = 12'h000,
    EBREAK = 12'h001,
    WFI    = 12'h105,
    MRET   = 12'h302
  } funct12_priv_t;

  typedef struct packed {
    logic [11:0] csr;    // [31:20] a csr_addr_t, or a funct12_priv_t
    logic [4:0]  rs1;    // [19:15] or the uimm of csrr*i
    funct3_csr_t func3;  // [14:12]
    logic [4:0]  rd;     // [11:7]
  } grp_csr_t;  // for SYSTEM instructions

  //union declaration for variable parts of instruction, [31:7]
  typedef union packed {
    grp_reg2reg_t reg2reg;  //[31:7]-InstrGroup#1
    grp_imm_t     imm;      //[31:7]-InstrGroup#2
    grp_uimm_t    uimm;     //[31:7]-InstrGroup#3
    grp_store_t   store;    //[31:7]-InstrGroup#4
    grp_brnch_t   brnch;    //[31:7]-InstrGroup#5
    grp_jump_t    jump;     //[31:7]-InstrGroup#6
    grp_csr_t     csr;      //[31:7]-InstrGroup#7
  } grp_t;

  //complete instruction contains invariable opcode
  //  and opcode-dependent, variable parts
  typedef struct packed {
    grp_t    grp;     //[31:7]
    opcode_t opcode;  //[6:0]
  } instr_t;

  //------------------------------------------------------------------
  // PLUS_CFU: a Custom Function Unit, outside the core, runs custom-0
  //------------------------------------------------------------------
  // The core sends an R-type custom-0 instruction's operands and functs,
  // then waits in EXECUTE for the answer, which goes to rd. The core
  // decodes the opcode only; the unit decodes the functs
  typedef struct packed {
    logic       vld;     //[74]    held, with the rest, until rsp.rdy
    logic [6:0] funct7;  //[73:67]
    logic [2:0] funct3;  //[66:64]
    cpu_data_t  rs1;     //[63:32]
    cpu_data_t  rs2;     //[31:0]
  } cfu_req_t;

  typedef struct packed {
    logic      rdy;  //[32]   one clock: done; dat is rd's new value
    cpu_data_t dat;  //[31:0]
  } cfu_rsp_t;

  //------------------------------------------------------------------
  // PLUS_RTOS: machine-mode traps and interrupts, what FreeRTOS needs
  //------------------------------------------------------------------
  // The project default; edubos5 takes it as its PLUS_IRQ parameter,
  // which a bench or a SoC may override
  localparam bit PLUS_RTOS = 1'b0;

  //mstatus: only MIE and MPIE are kept, the rest reads as constants
  typedef struct packed {
    logic [18:0] wpri_31_13;  //[31:13] 0
    logic [1:0]  mpp;         //[12:11] machine mode, always: M_MODE
    logic [2:0]  wpri_10_8;   //[10:8]  0
    logic        mpie;        //[7]     MIE before the trap
    logic [2:0]  wpri_6_4;    //[6:4]   0
    logic        mie;         //[3]     interrupts on
    logic [2:0]  wpri_2_0;    //[2:0]   0
  } mstatus_t;

  localparam logic [1:0] M_MODE = 2'b11;

  //mie (enabled) and mip (pending) share one layout: a bit per interrupt
  typedef struct packed {
    logic [19:0] zero_31_12;  //[31:12]
    logic        mei;         //[11] the external interrupt
    logic [2:0]  zero_10_8;   //[10:8]
    logic        mti;         //[7]  the timer interrupt
    logic [6:0]  zero_6_0;    //[6:0]
  } irq_bits_t;

  //mcause: an interrupt, or an exception (ecall), and which
  typedef enum logic [3:0] {
    M_TIMER = 4'd7,  // interrupt: the timer, mtime >= mtimecmp
    M_EXT   = 4'd11  // interrupt: the external one
  } irq_code_t;

  typedef enum logic [3:0] {
    ECALL_M = 4'd11  // exception: an ecall from machine mode
  } exc_code_t;

  typedef struct packed {
    logic        intr;  //[31]    1: an interrupt (irq_code_t), 0: an exception (exc_code_t)
    logic [26:0] zero;  //[30:4]
    logic [3:0]  code;  //[3:0]
  } mcause_t;

  //a CSR value, as each CSR sees it: csr_wdat.mstatus.mie, csr_wdat.irq.mti
  typedef union packed {
    cpu_data_t word;
    mstatus_t  mstatus;
    irq_bits_t irq;      // mie, mip
    mcause_t   mcause;
  } csr_t;

  //necessary for the ALU shifts
  function automatic logic [31:0] flip32(input logic [31:0] x);
    logic [31:0] y;
    for (int i = 0; i < 32; i++) begin
      y[i] = x[31-i];
    end
    return y;
  endfunction

endpackage : edubos5_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// Version:     1.0
// Date:        Aug 30, 2022
// -----------------------------------------------------------------------------
