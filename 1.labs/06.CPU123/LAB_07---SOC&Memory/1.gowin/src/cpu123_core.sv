// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 7: the CPU core, lab 6's CPU on its own: decoder, register
//   file, 3-step FSM, ALU, jumps, branches, LUI and AUIPC. It no longer has
//   its ROM inside: it fetches its instructions from a memory, through a
//   port, the start of a bus. The memory answers a clock after the
//   address, so the core gives the next PC already in EXECUTE.
//
//     imem_addr -> memory -> imem_rdat -> FETCH_INSTR -> FETCH_REGS
//       -> EXECUTE (ALU, branch, next PC; imem_addr = next PC)
//
//   led: LED5 LUI, LED4 AUIPC, LED3 a jump (JAL, JALR), LED2..LED0 bits
//   2..0 of what the instruction writes to rd (0 if none). A SYSTEM
//   instruction turns them all off.
//==========================================================================

module cpu123_core
  import edubos5_pkg::*;
#(
    parameter int IMEM_AW = 11  // instruction address bits, in words: 2048
) (
    input  logic                    clk,
    input  logic                    srst_n,     // reset: on at once, off on clk
    input  logic                    step,       // do one step of the FSM
    // the instruction port
    output logic      [IMEM_AW-1:0] imem_addr,  // the word address
    input  cpu_data_t               imem_rdat,  // its word, a clock later
    // trace
    output logic      [        5:0] led         // 1: lit
);

  //-------------------------------------------------
  // Instruction decoder
  //-------------------------------------------------
  instr_t        instr;
  instr_decode_t instr_decode;

  always_comb begin : _instr_decode
    instr_decode = '0;

    unique case (instr.opcode)
      ALUREG:  instr_decode.ALUREG = HI;
      ALUIMM:  instr_decode.ALUIMM = HI;
      BRNCH:   instr_decode.BRNCH = HI;
      JALR:    instr_decode.JALR = HI;
      JAL:     instr_decode.JAL = HI;
      AUIPC:   instr_decode.AUIPC = HI;
      LUI:     instr_decode.LUI = HI;
      LOAD:    instr_decode.LOAD = HI;
      STORE:   instr_decode.STORE = HI;
      SYSTEM:  instr_decode.SYSTEM = HI;
      default: instr_decode.SYSTEM = HI;
    endcase
  end : _instr_decode

  //-------------------------------------------------
  // Assembly of immediates
  //-------------------------------------------------
  cpu_data_t imm_iload, imm_uload, imm_store, imm_brnch, imm_jump;

  always_comb begin : _immediates
    imm_iload = {
      {20{instr.grp.imm.imm11_0[11]}},  // [31:12] the sign
      instr.grp.imm.imm11_0  // [11:0]
    };

    imm_uload = {
      instr.grp.uimm.imm31_12,  // [31:12]
      12'd0  // [11:0]
    };

    imm_store = {
      {20{instr.grp.store.imm11_5[11]}},  // [31:12] the sign
      instr.grp.store.imm11_5,  // [11:5]
      instr.grp.store.imm4_0  // [4:0]
    };

    imm_brnch = {
      {20{instr.grp.brnch.imm12}},  // [31:12] the sign
      instr.grp.brnch.imm11,  // [11]
      instr.grp.brnch.imm10_5,  // [10:5]
      instr.grp.brnch.imm4_1,  // [4:1]
      1'b0  // [0]
    };

    imm_jump = {
      {12{instr.grp.jump.imm20}},  // [31:20] the sign
      instr.grp.jump.imm19_12,  // [19:12]
      instr.grp.jump.imm11,  // [11]
      instr.grp.jump.imm10_1,  // [10:1]
      1'b0  // [0]
    };
  end : _immediates

  //-------------------------------------------------
  // Register file: 32 registers of 32 bits, one write port, two read
  // ports. x0 is never written, and reads as 0
  //-------------------------------------------------
  cpu_data_t rf[32];
  cpu_data_t rs1, rs2;
  cpu_data_t rf_wdat;
  logic      rf_we;  // write enable for the register file

  always_ff @(posedge clk) begin : _rf_write
    if (rf_we == HI) begin
      rf[instr.grp.reg2reg.rd] <= rf_wdat;
    end
  end : _rf_write

  //-------------------------------------------------
  // Execution FSM: three steps an instruction
  //-------------------------------------------------
  typedef enum logic [1:0] {
    FETCH_INSTR = 2'd0,
    FETCH_REGS  = 2'd1,
    EXECUTE     = 2'd2
  } state_t;

  state_t  state;
  cpu_pc_t pc;
  cpu_pc_t next_pc;

  always_ff @(negedge srst_n or posedge clk) begin : _fsm
    if (srst_n == LO) begin
      pc                <= '0;
      state             <= FETCH_INSTR;
      instr.opcode      <= ALUREG;  // add x0, x0, x0: a NOP
      instr.grp.reg2reg <= '0;
    end
    else if (step == HI) begin
      unique case (state)
        FETCH_INSTR: begin
          instr <= instr_t'(imem_rdat);
          state <= FETCH_REGS;
        end

        FETCH_REGS: begin
          state <= EXECUTE;
        end

        EXECUTE: begin
          pc    <= next_pc;
          state <= FETCH_INSTR;
        end

        default: begin
          state <= FETCH_INSTR;
        end
      endcase
    end
  end : _fsm

  // the instruction's address: the memory answers a clock later, so in
  // EXECUTE it gets the next PC, and its word is there in FETCH_INSTR
  logic [31-IMEM_AW-2:0] NC_imem_addr;  // beyond the memory

  always_comb begin : _imem_addr
    if (state == EXECUTE) begin
      {NC_imem_addr, imem_addr} = next_pc;
    end
    else begin
      {NC_imem_addr, imem_addr} = pc;
    end
  end : _imem_addr

  // the two read ports, in FETCH_REGS. rs1 and rs2 steer the branch:
  // control, so they have a reset
  always_ff @(negedge srst_n or posedge clk) begin : _rf_read
    if (srst_n == LO) begin
      rs1 <= '0;
      rs2 <= '0;
    end
    else if ((step == HI) && (state == FETCH_REGS)) begin
      rs1 <= (instr.grp.reg2reg.rs1 == '0) ? '0 : rf[instr.grp.reg2reg.rs1];
      rs2 <= (instr.grp.reg2reg.rs2 == '0) ? '0 : rf[instr.grp.reg2reg.rs2];
    end
  end : _rf_read

  //-------------------------------------------------
  // The ALU
  //-------------------------------------------------
  logic [4:0] shamt;  // SHift AMounT, from the immediate or rs2
  cpu_data_t aluin_1, aluin_2, alu_out;  // 32-bit IO of the ALU

  always_comb begin : _alu
    aluin_1 = rs1;

    if (instr_decode.ALUREG == HI) begin
      shamt   = rs2[4:0];
      aluin_2 = rs2;
    end
    else begin
      shamt   = instr.grp.imm.imm11_0[4:0];
      aluin_2 = imm_iload;
    end

    unique case (instr.grp.reg2reg.func3)
      // math: Add; Subtract. ADDI has no SUBI twin: an ADDI of -x does it
      ADD_SUB: begin
        if ((instr_decode.ALUIMM == HI) || (instr.grp.reg2reg.func7 == SEL_FIRST)) begin
          alu_out = aluin_1 + aluin_2;
        end
        else begin
          alu_out = aluin_1 - aluin_2;
        end
      end

      // comparisons: Set if Less Than, signed; Set if Less Than, Unsigned
      SLT:  alu_out = cpu_data_t'($signed(aluin_1) < $signed(aluin_2));
      SLTU: alu_out = cpu_data_t'(aluin_1 < aluin_2);

      // shifts: Left Logical; Right Logical or Arithmetic
      SLL: alu_out = aluin_1 << shamt;

      SRL_SRA: begin
        if (instr.grp.reg2reg.func7 == SEL_FIRST) begin
          alu_out = aluin_1 >> shamt;  // logical: 0s come in
        end
        else begin
          alu_out = cpu_data_t'($signed(aluin_1) >>> shamt);  // arithmetic: the sign comes in
        end
      end

      // logic operations
      XOR: alu_out = aluin_1 ^ aluin_2;
      OR:  alu_out = aluin_1 | aluin_2;
      AND: alu_out = aluin_1 & aluin_2;

      default: alu_out = aluin_1;
    endcase
  end : _alu

  //-------------------------------------------------
  // Branch: is the condition true?
  //-------------------------------------------------
  logic takebranch;

  always_comb begin : _branch
    unique case (instr.grp.brnch.func3)
      BEQ:     takebranch = (rs1 == rs2);
      BNE:     takebranch = (rs1 != rs2);
      BLT:     takebranch = ($signed(rs1) < $signed(rs2));
      BGE:     takebranch = ($signed(rs1) >= $signed(rs2));
      BLTU:    takebranch = (rs1 < rs2);
      BGEU:    takebranch = (rs1 >= rs2);
      default: takebranch = LO;
    endcase
  end : _branch

  //-------------------------------------------------
  // Jumps, branches and the next PC. The PC counts words (pc[31:2]): a
  // byte offset drops its two low bits. JALR adds first, then drops them
  //-------------------------------------------------
  cpu_pc_t   inc_pc;
  cpu_data_t jalr_target;
  logic      writes_rd;  // the instruction writes rd

  assign writes_rd = instr_decode.ALUIMM
                   | instr_decode.ALUREG
                   | instr_decode.JALR
                   | instr_decode.JAL
                   | instr_decode.LUI
                   | instr_decode.AUIPC;

  always_comb begin : _jmp_branch
    inc_pc      = pc + cpu_pc_t'(1);
    jalr_target = rs1 + imm_iload;

    unique case (HI)
      instr_decode.JAL:                  next_pc = pc + imm_jump[31:2];
      instr_decode.JALR:                 next_pc = jalr_target[31:2];
      (instr_decode.BRNCH & takebranch): next_pc = pc + imm_brnch[31:2];
      default:                           next_pc = inc_pc;
    endcase

    // ALU instructions write their result, jumps the return address, PC + 4,
    // LUI the U immediate, AUIPC the PC plus it. x0 is not writable
    rf_we = step & (state == EXECUTE) & (instr.grp.reg2reg.rd != '0) & writes_rd;

    unique case (HI)
      instr_decode.JAL, instr_decode.JALR: rf_wdat = {inc_pc, 2'd0};
      instr_decode.LUI:                    rf_wdat = imm_uload;
      // the U immediate's bits 1:0 are 0: added to the word PC, exact
      instr_decode.AUIPC:                  rf_wdat = {pc + imm_uload[31:2], 2'd0};
      default:                             rf_wdat = alu_out;
    endcase
  end : _jmp_branch

  //-------------------------------------------------
  // Decoded now, used in a later lab: LOAD and STORE (lab 8). And the low
  // bits of the byte offsets: the PC counts words
  //-------------------------------------------------
  logic      [1:0] NC_decode;
  cpu_data_t       NC_imm_store;
  logic      [5:0] NC_imm_low;

  assign NC_decode    = {instr_decode.LOAD, instr_decode.STORE};
  assign NC_imm_store = imm_store;
  assign NC_imm_low   = {imm_brnch[1:0], imm_jump[1:0], jalr_target[1:0]};

  //-------------------------------------------------
  // Trace for the LEDs
  //-------------------------------------------------
  always_comb begin : _led
    led = '0;
    if (instr_decode.SYSTEM == LO) begin
      led[5] = instr_decode.LUI;
      led[4] = instr_decode.AUIPC;
      led[3] = instr_decode.JAL | instr_decode.JALR;
      if ((writes_rd == HI) && (instr.grp.reg2reg.rd != '0)) begin
        led[2:0] = rf_wdat[2:0];
      end
    end
  end : _led

endmodule : cpu123_core

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 7: the CPU core
// -----------------------------------------------------------------------------
