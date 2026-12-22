// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 9: lab 8's CPU core, made smaller. The same instructions
//   (all of RV32I but the SYSTEM ones; FENCE is a NOP), the same steps, with
//   less logic: one unit does a job that lab 8 did in several.
//    - one adder-subtractor, rs1 +/- op2, for ADD, SUB, ADDI, the load and
//      store address, the JALR target, and every compare: SLT, SLTU and the
//      six branches read the subtraction (its carry, its sign, its zero)
//    - one adder for the PC plus an immediate: JAL, the branches, AUIPC
//    - one shifter, to the right: SLL flips the bits, shifts right, and
//      flips them back
//
//   The data port has one more output, dmem_io: the address is in the I/O
//   region (bit 31 set), not in the memory.
//==========================================================================

module cpu123_core
  import edubos5_pkg::*;
#(
    parameter int MEM_AW = 11  // memory address bits, in words: 2048
) (
    input  logic                   clk,
    input  logic                   srst_n,     // reset: on at once, off on clk
    input  logic                   step,       // do one step of the FSM
    // the instruction port
    output logic      [MEM_AW-1:0] imem_addr,  // the word address
    input  cpu_data_t              imem_rdat,  // its word, a clock later
    // the data port
    output logic                   dmem_io,    // the access is to I/O (address bit 31)
    output logic      [MEM_AW-1:0] dmem_addr,  // the word address
    output logic      [       3:0] dmem_we,    // write these bytes (lanes)
    output cpu_data_t              dmem_wdat,  // the bytes to write, each in its lane
    input  cpu_data_t              dmem_rdat   // the word, a clock after its address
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
      FENCE:   instr_decode = '0;  // nothing to order: a NOP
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
  // The one adder-subtractor: sum = rs1 + op2, or rs1 - op2. A subtraction
  // adds the inverse, ~op2 + 1. Its 33rd bit, the carry, is 1 when there
  // is no borrow: rs1 >= op2, unsigned
  //-------------------------------------------------
  funct3_alu_t        func3;
  logic               sub;  // subtract
  cpu_data_t          op2;  // the second operand: rs2 or an immediate
  logic        [32:0] sum33;
  cpu_data_t          sum;
  logic eq, lt, ltu;  // rs1 == op2, rs1 < op2 signed, unsigned

  always_comb begin : _adder
    func3 = instr.grp.reg2reg.func3;

    if ((instr_decode.ALUREG | instr_decode.BRNCH) == HI) begin
      op2 = rs2;
    end
    else if (instr_decode.STORE == HI) begin
      op2 = imm_store;
    end
    else begin
      op2 = imm_iload;  // ALUIMM, LOAD, JALR
    end

    sub = instr_decode.BRNCH
        | ((instr_decode.ALUREG | instr_decode.ALUIMM) & ((func3 == SLT) | (func3 == SLTU)))
        | (instr_decode.ALUREG & (func3 == ADD_SUB) & (instr.grp.reg2reg.func7 == SEL_SECOND));

    sum33 = {1'b0, rs1} + {1'b0, op2 ^ {32{sub}}} + 33'(sub);
    sum = sum33[31:0];

    eq = (sum == '0);
    ltu = ~sum33[32];
    // signed: if the signs differ, the negative one is less; if not, the
    // difference cannot overflow, and its sign tells
    if (rs1[31] != op2[31]) begin
      lt = rs1[31];
    end
    else begin
      lt = sum[31];
    end
  end : _adder

  //-------------------------------------------------
  // Loads and stores: the address, the byte lanes, two words or one
  //-------------------------------------------------
  cpu_data_t        ls_addr;  // the byte address: rs1 + the immediate, from the adder
  logic      [ 1:0] ls_off;  // the byte in the word
  logic      [ 3:0] ls_be;  // the bytes of the access, at offset 0
  logic             ls_two;  // it crosses into the next word: two accesses
  logic      [ 7:0] be8;  // the byte enables of this word (3:0) and the next (7:4)
  logic      [63:0] wdat8;  // the store's bytes, in the lanes of the two words

  always_comb begin : _ls
    ls_addr = sum;
    ls_off  = ls_addr[1:0];

    // funct3[1:0]: 0 a byte, 1 a halfword, 2 a word
    unique case (instr.grp.imm.func3[1:0])
      2'd0:    ls_be = 4'b0001;
      2'd1:    ls_be = 4'b0011;
      default: ls_be = 4'b1111;
    endcase

    be8    = {4'b0000, ls_be} << ls_off;
    wdat8  = {32'd0, rs2} << {ls_off, 3'd0};
    ls_two = |be8[7:4];
  end : _ls

  //-------------------------------------------------
  // Execution FSM: three steps an instruction, more for a load or store
  //-------------------------------------------------
  typedef enum logic [2:0] {
    FETCH_INSTR = 3'd0,
    FETCH_REGS  = 3'd1,
    EXECUTE     = 3'd2,
    MEM_HI      = 3'd3,  // the second word of an access that crosses
    LOAD_WB     = 3'd4   // the load's data, to rd
  } state_t;

  state_t  state;
  cpu_pc_t pc;
  cpu_pc_t next_pc;
  logic    last;  // the instruction's last state

  always_comb begin : _last
    unique case (state)
      EXECUTE: last = ~instr_decode.LOAD & ~(instr_decode.STORE & ls_two);
      MEM_HI:  last = instr_decode.STORE;
      LOAD_WB: last = HI;
      default: last = LO;
    endcase
  end : _last

  logic retire;  // this step ends an instruction (the bench watches it)

  assign retire = step & last;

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
          if (instr_decode.LOAD == HI) begin
            state <= (ls_two == HI) ? MEM_HI : LOAD_WB;
          end
          else if ((instr_decode.STORE & ls_two) == HI) begin
            state <= MEM_HI;
          end
          else begin
            pc    <= next_pc;
            state <= FETCH_INSTR;
          end
        end

        MEM_HI: begin
          if (instr_decode.LOAD == HI) begin
            state <= LOAD_WB;
          end
          else begin
            pc    <= next_pc;
            state <= FETCH_INSTR;
          end
        end

        LOAD_WB: begin
          pc    <= next_pc;
          state <= FETCH_INSTR;
        end

        default: begin
          state <= FETCH_INSTR;
        end
      endcase
    end
  end : _fsm

  // the instruction's address: in the instruction's last state the next PC
  logic [31-MEM_AW-2:0] NC_imem_addr;  // beyond the memory

  always_comb begin : _imem_addr
    if (last == HI) begin
      {NC_imem_addr, imem_addr} = next_pc;
    end
    else begin
      {NC_imem_addr, imem_addr} = pc;
    end
  end : _imem_addr

  // the data port: this word in EXECUTE, the next in MEM_HI, and in
  // LOAD_WB the last one read, so its data stay. A store writes in the step
  // that ends EXECUTE (bytes 3:0) and MEM_HI (bytes 7:4)
  logic                 hi_word;  // the access is at the next word
  logic [       31-2:0] dmem_word;  // the word address, all of it
  logic [31-MEM_AW-3:0] NC_dmem_addr;  // beyond the memory, below the I/O bit

  always_comb begin : _dmem
    hi_word                            = (state == MEM_HI) | ((state == LOAD_WB) & ls_two);
    dmem_word                          = ls_addr[31:2] + 30'(hi_word);
    {dmem_io, NC_dmem_addr, dmem_addr} = dmem_word;

    dmem_we                            = '0;
    dmem_wdat                          = wdat8[31:0];
    if ((step & instr_decode.STORE) == HI) begin
      if (state == EXECUTE) begin
        dmem_we = be8[3:0];
      end
      else if (state == MEM_HI) begin
        dmem_we   = be8[7:4];
        dmem_wdat = wdat8[63:32];
      end
    end
  end : _dmem

  // a load that crosses: the first word, kept while the second is read
  cpu_data_t ld_lo;

  always_ff @(posedge clk) begin : _ld_lo
    if ((step == HI) && (state == MEM_HI)) begin
      ld_lo <= dmem_rdat;
    end
  end : _ld_lo

  // the load's bytes: the two words (or one) shifted right by the offset,
  // then cut to size, with the sign or with 0s
  cpu_data_t ld8;  // the load's bytes, from byte 0
  cpu_data_t ld_data;

  always_comb begin : _ld_data
    if (ls_two == HI) begin
      ld8 = 32'({dmem_rdat, ld_lo} >> {ls_off, 3'd0});
    end
    else begin
      ld8 = dmem_rdat >> {ls_off, 3'd0};
    end

    unique case (funct3_load_t'(instr.grp.imm.func3))
      LB:      ld_data = {{24{ld8[7]}}, ld8[7:0]};
      LH:      ld_data = {{16{ld8[15]}}, ld8[15:0]};
      LBU:     ld_data = {24'd0, ld8[7:0]};
      LHU:     ld_data = {16'd0, ld8[15:0]};
      default: ld_data = ld8;  // LW
    endcase
  end : _ld_data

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
  // The one shifter: to the right, by shamt, the sign or 0s coming in. SLL
  // flips rs1's bits (bit 0 to 31), shifts right, and flips the result back
  //-------------------------------------------------
  function automatic cpu_data_t flip(cpu_data_t d);
    for (int i = 0; i < 32; i++) begin
      flip[i] = d[31-i];
    end
  endfunction

  logic [4:0] shamt;  // SHift AMounT, from rs2 or the immediate
  logic       sh_left;  // SLL, SLLI
  logic       sh_fill;  // the bit that comes in: the sign for SRA, SRAI
  cpu_data_t sh_in, sh_out;

  always_comb begin : _shifter
    shamt   = (instr_decode.ALUREG == HI) ? rs2[4:0] : instr.grp.imm.imm11_0[4:0];
    sh_left = (func3 == SLL);
    sh_fill = ~sh_left & (instr.grp.reg2reg.func7 == SEL_SECOND) & rs1[31];
    sh_in   = (sh_left == HI) ? flip(rs1) : rs1;
    sh_out  = 32'($signed({sh_fill, sh_in}) >>> shamt);
    if (sh_left == HI) begin
      sh_out = flip(sh_out);
    end
  end : _shifter

  //-------------------------------------------------
  // The ALU: picks one of the results
  //-------------------------------------------------
  cpu_data_t alu_out;

  always_comb begin : _alu
    unique case (func3)
      ADD_SUB:      alu_out = sum;
      SLT:          alu_out = cpu_data_t'(lt);
      SLTU:         alu_out = cpu_data_t'(ltu);
      SLL, SRL_SRA: alu_out = sh_out;
      XOR:          alu_out = rs1 ^ op2;
      OR:           alu_out = rs1 | op2;
      AND:          alu_out = rs1 & op2;
      default:      alu_out = sum;
    endcase
  end : _alu

  //-------------------------------------------------
  // Branch: the condition, from the subtraction. funct3 bit 2: a compare
  // (else equal), bit 1: unsigned, bit 0: the opposite (BNE, BGE, BGEU)
  //-------------------------------------------------
  funct3_brnch_t bfunc3;
  logic          takebranch;

  always_comb begin : _branch
    bfunc3 = instr.grp.brnch.func3;
    if (bfunc3[2] == LO) begin
      takebranch = eq;
    end
    else if (bfunc3[1] == LO) begin
      takebranch = lt;
    end
    else begin
      takebranch = ltu;
    end
    takebranch = takebranch ^ bfunc3[0];
  end : _branch

  //-------------------------------------------------
  // Jumps, branches and the next PC. The PC counts words (pc[31:2]). One
  // adder makes PC + immediate for JAL, the branches and AUIPC; JALR's
  // target comes from the adder-subtractor, rs1 + imm
  //-------------------------------------------------
  cpu_pc_t inc_pc;
  cpu_pc_t pc_imm;  // PC + the immediate: JAL, branch, AUIPC
  logic    writes_rd;  // the instruction writes rd

  assign writes_rd = instr_decode.ALUIMM
                   | instr_decode.ALUREG
                   | instr_decode.JALR
                   | instr_decode.JAL
                   | instr_decode.LUI
                   | instr_decode.AUIPC
                   | instr_decode.LOAD;

  always_comb begin : _jmp_branch
    inc_pc = pc + cpu_pc_t'(1);

    unique case (HI)
      instr_decode.JAL:   pc_imm = pc + imm_jump[31:2];
      instr_decode.BRNCH: pc_imm = pc + imm_brnch[31:2];
      default:            pc_imm = pc + imm_uload[31:2];  // AUIPC
    endcase

    unique case (HI)
      instr_decode.JAL:                  next_pc = pc_imm;
      instr_decode.JALR:                 next_pc = sum[31:2];
      (instr_decode.BRNCH & takebranch): next_pc = pc_imm;
      default:                           next_pc = inc_pc;
    endcase

    // rd is written when the instruction ends. x0 is not writable
    rf_we = retire & (instr.grp.reg2reg.rd != '0) & writes_rd;

    unique case (HI)
      instr_decode.JAL, instr_decode.JALR: rf_wdat = {inc_pc, 2'd0};
      instr_decode.LUI:                    rf_wdat = imm_uload;
      instr_decode.AUIPC:                  rf_wdat = {pc_imm, 2'd0};
      instr_decode.LOAD:                   rf_wdat = ld_data;
      default:                             rf_wdat = alu_out;
    endcase
  end : _jmp_branch

  //-------------------------------------------------
  // The low bits of the byte offsets: the PC counts words
  //-------------------------------------------------
  logic [3:0] NC_imm_low;

  assign NC_imm_low = {imm_brnch[1:0], imm_jump[1:0]};

  // SYSTEM (ECALL, EBREAK, the CSRs): not built here, a NOP
  logic NC_system;

  assign NC_system = instr_decode.SYSTEM;

endmodule : cpu123_core

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 9: the CPU core, smaller
// -----------------------------------------------------------------------------
