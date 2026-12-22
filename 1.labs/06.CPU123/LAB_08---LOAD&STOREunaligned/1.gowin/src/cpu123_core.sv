// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 8: the CPU core, now with loads and stores: LB, LH, LW,
//   LBU, LHU, SB, SH, SW, at any address, aligned or not. A second port,
//   the data port, reaches the memory: a word address, a write enable per
//   byte (a byte lane), the write data and the read data, a clock after
//   the address.
//
//   An access that stays inside one word takes one memory access; one that
//   crosses into the next word (a halfword at offset 3, a word at offsets
//   1 to 3) takes two: this word, then the next. The two halves meet in a
//   64-bit view: a store's data and byte enables shift left by the offset,
//   bytes 0..3 go to this word, 4..7 to the next; a load's two words shift
//   right by it.
//
//     FETCH_INSTR -> FETCH_REGS -> EXECUTE -> (done)
//                                     |-- store, two words -> MEM_HI -> (done)
//                                     |-- load, one word  -> LOAD_WB -> (done)
//                                     '-- load, two words -> MEM_HI -> LOAD_WB
//
//   led: LED5 LOAD, LED4 STORE, LED3 two accesses (it crossed a word),
//   LED2..LED0 bits 2..0 of what the instruction writes to rd (0 if none).
//   A SYSTEM instruction turns them all off. They are good at retire: when
//   the instruction is done.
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
    output logic      [MEM_AW-1:0] dmem_addr,  // the word address
    output logic      [       3:0] dmem_we,    // write these bytes (lanes)
    output cpu_data_t              dmem_wdat,  // the bytes to write, each in its lane
    input  cpu_data_t              dmem_rdat,  // the word, a clock after its address
    // trace
    output logic                   retire,     // this step ends an instruction
    output logic      [       5:0] led         // 1: lit; good at retire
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
  // Loads and stores: the address, the byte lanes, two words or one
  //-------------------------------------------------
  cpu_data_t        ls_addr;  // the byte address: rs1 + the immediate
  logic      [ 1:0] ls_off;  // the byte in the word
  logic      [ 3:0] ls_be;  // the bytes of the access, at offset 0
  logic             ls_two;  // it crosses into the next word: two accesses
  logic      [ 7:0] be8;  // the byte enables of this word (3:0) and the next (7:4)
  logic      [63:0] wdat8;  // the store's bytes, in the lanes of the two words

  always_comb begin : _ls
    ls_addr = rs1 + ((instr_decode.STORE == HI) ? imm_store : imm_iload);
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

  // the instruction's address: the memory answers a clock later, so in the
  // instruction's last state it gets the next PC, and its word is there in
  // FETCH_INSTR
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
  logic [31-MEM_AW-2:0] NC_dmem_addr;  // beyond the memory: it wraps

  always_comb begin : _dmem
    hi_word                   = (state == MEM_HI) | ((state == LOAD_WB) & ls_two);
    dmem_word                 = ls_addr[31:2] + 30'(hi_word);
    {NC_dmem_addr, dmem_addr} = dmem_word;

    dmem_we                   = '0;
    dmem_wdat                 = wdat8[31:0];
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
                   | instr_decode.AUIPC
                   | instr_decode.LOAD;

  always_comb begin : _jmp_branch
    inc_pc      = pc + cpu_pc_t'(1);
    jalr_target = rs1 + imm_iload;

    unique case (HI)
      instr_decode.JAL:                  next_pc = pc + imm_jump[31:2];
      instr_decode.JALR:                 next_pc = jalr_target[31:2];
      (instr_decode.BRNCH & takebranch): next_pc = pc + imm_brnch[31:2];
      default:                           next_pc = inc_pc;
    endcase

    // rd is written when the instruction ends: ALU instructions their
    // result, jumps the return address, PC + 4, LUI the U immediate, AUIPC
    // the PC plus it, loads their data. x0 is not writable
    rf_we = retire & (instr.grp.reg2reg.rd != '0) & writes_rd;

    unique case (HI)
      instr_decode.JAL, instr_decode.JALR: rf_wdat = {inc_pc, 2'd0};
      instr_decode.LUI:                    rf_wdat = imm_uload;
      // the U immediate's bits 1:0 are 0: added to the word PC, exact
      instr_decode.AUIPC:                  rf_wdat = {pc + imm_uload[31:2], 2'd0};
      instr_decode.LOAD:                   rf_wdat = ld_data;
      default:                             rf_wdat = alu_out;
    endcase
  end : _jmp_branch

  //-------------------------------------------------
  // The low bits of the byte offsets: the PC counts words
  //-------------------------------------------------
  logic [5:0] NC_imm_low;

  assign NC_imm_low = {imm_brnch[1:0], imm_jump[1:0], jalr_target[1:0]};

  //-------------------------------------------------
  // Trace for the LEDs
  //-------------------------------------------------
  always_comb begin : _led
    led = '0;
    if (instr_decode.SYSTEM == LO) begin
      led[5] = instr_decode.LOAD;
      led[4] = instr_decode.STORE;
      led[3] = (instr_decode.LOAD | instr_decode.STORE) & ls_two;
      if ((writes_rd == HI) && (instr.grp.reg2reg.rd != '0)) begin
        led[2:0] = rf_wdat[2:0];
      end
    end
  end : _led

endmodule : cpu123_core

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 8: the CPU core
// -----------------------------------------------------------------------------
