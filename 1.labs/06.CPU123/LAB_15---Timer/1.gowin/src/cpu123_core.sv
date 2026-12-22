// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 15: lab 9's CPU core, with machine mode: CSRs and traps.
//    - Zicsr: CSRRW, CSRRS, CSRRC and their immediate forms read a CSR into
//      rd and change it, in one instruction
//    - the trap CSRs: mstatus (MIE, MPIE; MPP is always 3: machine mode
//      only), mtvec (direct mode: every trap goes to one address), mepc,
//      mcause, mtval, mscratch; and the read-only misa, mvendorid,
//      marchid, mimpid, mhartid, mconfigptr, mstatush
//    - a trap, where lab 9 did a silent NOP: an illegal instruction (any
//      encoding that is not RV32I, Zicsr, ECALL, EBREAK, MRET or WFI),
//      ECALL, EBREAK, and a jump or taken branch to an address that is not
//      a multiple of 4. The instruction writes no register and no memory;
//      mepc = its address, mcause = why, mtval = the instruction
//      (illegal), its address (EBREAK), the target (a jump), 0 (ECALL);
//      MPIE = MIE, MIE = 0. One more clock, TRAP, fetches the handler's
//      first instruction from mtvec: the trap's decision comes late in
//      EXECUTE (a branch target needs the adder), too late for the
//      memory's address in the same clock at 54 MHz
//    - MRET: back to mepc, MIE = MPIE, MPIE = 1
//   Lab 14 adds one interrupt, the external one, irq_ext (a level: 1 while
//   it wants the CPU):
//    - mie.MEIE (bit 11) enables it; mip.MEIP (bit 11, read only) shows
//      irq_ext; mstatus.MIE enables interrupts as a whole
//    - taken between two instructions: in FETCH_INSTR, when MIE, MEIE and
//      irq_ext are 1. That instruction does not start: mepc = its address,
//      mcause = 0x8000_000B, mtval = 0, MPIE = MIE, MIE = 0, and in the
//      same clock the memory gets mtvec as the next fetch address. One
//      clock, then the handler's first instruction is fetched
//    - WFI: waits in EXECUTE until an enabled interrupt is pending
//      (mip & mie, whatever mstatus.MIE), then ends; with MIE 1 the
//      interrupt is taken right after it
//   Lab 15 adds the timer interrupt, irq_timer (mtime >= mtimecmp, from
//   the chip): mie.MTIE and mip.MTIP, bit 7; mcause 0x8000_0007. Both
//   pending and enabled: the external one first (the RISC-V order)
//   Loads and stores still never trap: lab 8 made misaligned ones work in
//   hardware, which RISC-V allows. The counters (Zicntr) are not here: a
//   read of cycle or instret traps as illegal.
//==========================================================================

module cpu123_core
  import edubos5_pkg::*;
#(
    parameter int MEM_AW = 11  // memory address bits, in words: 2048
) (
    input  logic                   clk,
    input  logic                   srst_n,     // reset: on at once, off on clk
    input  logic                   step,       // do one step of the FSM
    input  logic                   irq_ext,    // the external interrupt: 1 while it wants the CPU
    input  logic                   irq_timer,  // the timer interrupt: mtime >= mtimecmp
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
  // Instruction decoder: one bit for each kind of instruction, set only
  // when the whole encoding is legal. None set: an illegal instruction
  //-------------------------------------------------
  instr_t        instr;
  instr_decode_t instr_decode;
  funct3_alu_t   func3;
  funct7_t       func7;
  logic          csr_known;  // the CSR of a CSR instruction exists
  logic          csr_writes;  // the CSR instruction writes its CSR
  logic          illegal;

  assign func3 = instr.grp.reg2reg.func3;
  assign func7 = instr.grp.reg2reg.func7;

  always_comb begin : _instr_decode
    instr_decode = '0;

    unique case (instr.opcode)
      // SUB and SRA have funct7 0100000, the others 0
      ALUREG: begin
        instr_decode.ALUREG = (func7  == SEL_FIRST)
                            | ((func7 == SEL_SECOND) & ((func3 == ADD_SUB) | (func3 == SRL_SRA)));
      end
      // the shifts by 0 to 31 only: imm[11:5] is 0 (0100000 for SRAI)
      ALUIMM: begin
        if (func3 == SLL) begin
          instr_decode.ALUIMM = (func7 == SEL_FIRST);
        end
        else if (func3 == SRL_SRA) begin
          instr_decode.ALUIMM = (func7 == SEL_FIRST) | (func7 == SEL_SECOND);
        end
        else begin
          instr_decode.ALUIMM = HI;
        end
      end
      BRNCH:   instr_decode.BRNCH = (instr.grp.brnch.func3[2:1] != 2'b01);  // not 2, 3
      JALR:    instr_decode.JALR = (func3 == ADD_SUB);  // funct3 0
      JAL:     instr_decode.JAL = HI;
      AUIPC:   instr_decode.AUIPC = HI;
      LUI:     instr_decode.LUI = HI;
      // LB, LH, LW, LBU, LHU: funct3 0, 1, 2, 4, 5
      LOAD:    instr_decode.LOAD = (func3[1:0] != 2'b11) & ~(func3[2] & func3[1]);
      STORE:   instr_decode.STORE = ~func3[2] & (func3[1:0] != 2'b11);  // SB, SH, SW
      FENCE:   instr_decode.FENCE = (func3 == ADD_SUB);  // funct3 0; FENCE.I is Zifencei
      SYSTEM: begin
        instr_decode.ECALL = (instr == INSTR_ECALL);
        instr_decode.EBREAK = (instr == INSTR_EBREAK);
        instr_decode.MRET = (instr == INSTR_MRET);
        instr_decode.WFI = (instr == INSTR_WFI);
        // a CSR instruction: funct3 1, 2, 3, 5, 6, 7; the CSR must exist,
        // and a read-only one (address bits 11:10 = 3) must not be written
        instr_decode.CSR    = (func3[1:0] != 2'b00)
                            & csr_known
                            & ~((instr.grp.imm.imm11_0[11:10] == 2'b11) & csr_writes);
      end
      default: instr_decode = '0;
    endcase

    illegal = ~|instr_decode;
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
  logic             sub;  // subtract
  cpu_data_t        op2;  // the second operand: rs2 or an immediate
  logic      [32:0] sum33;
  cpu_data_t        sum;
  logic eq, lt, ltu;  // rs1 == op2, rs1 < op2 signed, unsigned

  always_comb begin : _adder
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
        | (instr_decode.ALUREG & (func3 == ADD_SUB) & (func7 == SEL_SECOND));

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
    LOAD_WB     = 3'd4,  // the load's data, to rd
    TRAP        = 3'd5   // after a trap: the fetch from mtvec
  } state_t;

  state_t  state;
  cpu_pc_t pc;
  cpu_pc_t next_pc;
  cpu_pc_t inc_pc;  // PC + 4
  cpu_pc_t pc_imm;  // PC + the immediate: JAL, branch, AUIPC
  logic    last;  // the instruction's last state
  logic    exc;  // the instruction traps (in EXECUTE)
  logic    misfetch;  // a jump or taken branch to an address not a multiple of 4
  logic    irq;  // take the interrupt now, in FETCH_INSTR
  logic    wfi_wait;  // a WFI, and no enabled interrupt pending: it waits
  cpu_pc_t mtvec;  // the trap handler's address (direct mode): a CSR, below

  always_comb begin : _last
    unique case (state)
      EXECUTE: last = ~instr_decode.LOAD & ~(instr_decode.STORE & ls_two) & ~wfi_wait;
      MEM_HI:  last = instr_decode.STORE;
      LOAD_WB: last = HI;
      TRAP:    last = HI;
      default: last = LO;
    endcase
  end : _last

  logic retire;  // this step ends an instruction that ran (the bench watches it)
  logic trap;  // this step ends an instruction that trapped (the bench too)
  logic intr;  // this step takes the interrupt, before the instruction at pc

  assign retire = step & last & ~exc & (state != TRAP);
  assign trap   = step & exc;
  assign intr   = step & irq;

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
          if (irq == HI) begin  // the interrupt: fetch from mtvec instead
            pc <= mtvec;
          end
          else begin
            instr <= instr_t'(imem_rdat);
            state <= FETCH_REGS;
          end
        end

        FETCH_REGS: begin
          state <= EXECUTE;
        end

        EXECUTE: begin
          if (exc == HI) begin  // to the trap handler, next clock
            state <= TRAP;
          end
          else if (instr_decode.LOAD == HI) begin
            state <= (ls_two == HI) ? MEM_HI : LOAD_WB;
          end
          else if ((instr_decode.STORE & ls_two) == HI) begin
            state <= MEM_HI;
          end
          else if (wfi_wait == HI) begin
            state <= EXECUTE;  // WFI: nothing pending yet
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

        TRAP: begin  // next_pc is mtvec
          pc    <= next_pc;
          state <= FETCH_INSTR;
        end

        default: begin
          state <= FETCH_INSTR;
        end
      endcase
    end
  end : _fsm

  // the instruction's address: in the instruction's last state the next PC;
  // when the interrupt is taken, mtvec
  logic [31-MEM_AW-2:0] NC_imem_addr;  // beyond the memory

  always_comb begin : _imem_addr
    if (last == HI) begin
      {NC_imem_addr, imem_addr} = next_pc;
    end
    else if (irq == HI) begin
      {NC_imem_addr, imem_addr} = mtvec;
    end
    else begin
      {NC_imem_addr, imem_addr} = pc;
    end
  end : _imem_addr

  // the data port: this word in EXECUTE, the next in MEM_HI, and in
  // LOAD_WB the last one read, so its data stay. A store writes in the step
  // that ends EXECUTE (bytes 3:0) and MEM_HI (bytes 7:4). A store never
  // traps, and an illegal encoding is no store: its STORE bit is 0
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
    sh_fill = ~sh_left & (func7 == SEL_SECOND) & rs1[31];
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
  // The CSRs. A CSR instruction reads its CSR into rd, and writes the new
  // value when it ends: CSRRW the source, CSRRS old | source, CSRRC
  // old & ~source. The source is rs1, or for the immediate forms (funct3
  // bit 2) the rs1 field itself, 0 to 31. CSRRS and CSRRC with source
  // field 0 only read
  //-------------------------------------------------
  logic st_mie, st_mpie;  // mstatus.MIE, MPIE
  logic mie_meie;  // mie.MEIE: the external interrupt enabled
  logic mie_mtie;  // mie.MTIE: the timer interrupt enabled
  logic irq_e, irq_t;  // pending and enabled: external, timer
  cpu_pc_t mepc;  // where the trap came from
  cpu_data_t mcause, mtval, mscratch;
  logic      [11:0] csr_addr;
  csr_op_t          csr_op;
  cpu_data_t        csr_rdat;  // the CSR's value now
  cpu_data_t        csr_src;  // rs1, or the immediate
  cpu_data_t        csr_wdat;  // its new value
  logic             csr_we;  // a CSR instruction writes its CSR now

  always_comb begin : _csr_read
    csr_addr   = instr.grp.imm.imm11_0;
    csr_op     = csr_op_t'(func3[1:0]);
    csr_writes = (csr_op == CSR_RW) | (instr.grp.reg2reg.rs1 != '0);
    csr_known  = HI;

    unique case (csr_addr_t'(csr_addr))
      CSR_MSTATUS: begin
        csr_rdat               = '0;
        csr_rdat[12:11]        = 2'b11;  // MPP: machine mode, always
        csr_rdat[MSTATUS_MPIE] = st_mpie;
        csr_rdat[MSTATUS_MIE]  = st_mie;
      end
      CSR_MISA:     csr_rdat = MISA_RV32I;
      CSR_MIE: begin
        csr_rdat = (cpu_data_t'(mie_meie) << MIE_MEI) | (cpu_data_t'(mie_mtie) << MIE_MTI);
      end
      CSR_MIP: begin  // writes do not change it
        csr_rdat = (cpu_data_t'(irq_ext) << MIE_MEI) | (cpu_data_t'(irq_timer) << MIE_MTI);
      end
      CSR_MTVEC:    csr_rdat = {mtvec, 2'b00};  // MODE 0: direct
      CSR_MSCRATCH: csr_rdat = mscratch;
      CSR_MEPC:     csr_rdat = {mepc, 2'b00};
      CSR_MCAUSE:   csr_rdat = mcause;
      CSR_MTVAL:    csr_rdat = mtval;
      CSR_MSTATUSH, CSR_MVENDORID, CSR_MARCHID, CSR_MIMPID, CSR_MHARTID, CSR_MCONFIGPTR: begin
        csr_rdat = '0;  // read only, 0 (mstatush: its bits stay 0)
      end
      default: begin
        csr_rdat  = '0;
        csr_known = LO;  // no such CSR: an illegal instruction
      end
    endcase

    csr_src = (func3[2] == HI) ? cpu_data_t'(instr.grp.reg2reg.rs1) : rs1;
    unique case (csr_op)
      CSR_RS:  csr_wdat = csr_rdat | csr_src;
      CSR_RC:  csr_wdat = csr_rdat & ~csr_src;
      default: csr_wdat = csr_src;  // CSR_RW
    endcase

    csr_we = retire & instr_decode.CSR & csr_writes;
  end : _csr_read

  // the trap: why, and what mtval gets
  cpu_data_t mis_target;  // the target of a jump or branch, all 32 bits
  cause_t    cause;
  cpu_data_t tval;

  always_comb begin : _trap
    unique case (HI)
      instr_decode.JALR: mis_target = {sum[31:1], 1'b0};
      instr_decode.JAL:  mis_target = {pc_imm, imm_jump[1:0]};
      default:           mis_target = {pc_imm, imm_brnch[1:0]};  // a taken branch
    endcase

    misfetch = (instr_decode.JAL & imm_jump[1])
             | (instr_decode.JALR & sum[1])
             | (instr_decode.BRNCH & takebranch & imm_brnch[1]);
    exc = (state == EXECUTE) & (illegal | instr_decode.ECALL | instr_decode.EBREAK | misfetch);

    // the interrupt: taken between instructions; WFI waits for one
    irq_e = mie_meie & irq_ext;
    irq_t = mie_mtie & irq_timer;
    irq = (state == FETCH_INSTR) & st_mie & (irq_e | irq_t);
    wfi_wait = instr_decode.WFI & ~(irq_e | irq_t);

    unique case (HI)
      illegal: begin
        cause = CAUSE_ILLEGAL_INSTR;
        tval  = instr;  // the instruction itself
      end
      instr_decode.ECALL: begin
        cause = CAUSE_ECALL_M;
        tval  = '0;
      end
      instr_decode.EBREAK: begin
        cause = CAUSE_BREAKPOINT;
        tval  = {pc, 2'b00};
      end
      default: begin
        cause = CAUSE_MISALIGNED_FETCH;
        tval  = mis_target;
      end
    endcase
  end : _trap

  // mstatus, mie and mtvec: control, with a reset (MIE 0: no interrupts)
  always_ff @(negedge srst_n or posedge clk) begin : _csr_ctl
    if (srst_n == LO) begin
      st_mie   <= LO;
      st_mpie  <= LO;
      mie_meie <= LO;
      mie_mtie <= LO;
      mtvec    <= '0;
    end
    else if ((trap | intr) == HI) begin
      st_mpie <= st_mie;
      st_mie  <= LO;
    end
    else if ((retire & instr_decode.MRET) == HI) begin
      st_mie  <= st_mpie;
      st_mpie <= HI;
    end
    else if (csr_we == HI) begin
      if (csr_addr == CSR_MSTATUS) begin
        st_mie  <= csr_wdat[MSTATUS_MIE];
        st_mpie <= csr_wdat[MSTATUS_MPIE];
      end
      if (csr_addr == CSR_MTVEC) begin
        mtvec <= csr_wdat[31:2];
      end
      if (csr_addr == CSR_MIE) begin
        mie_meie <= csr_wdat[MIE_MEI];
        mie_mtie <= csr_wdat[MIE_MTI];
      end
    end
  end : _csr_ctl

  // mepc: where mret goes, so control, with a reset
  always_ff @(negedge srst_n or posedge clk) begin : _mepc
    if (srst_n == LO) begin
      mepc <= '0;
    end
    else if ((trap | intr) == HI) begin  // the instruction at pc: it trapped, or has not started
      mepc <= pc;
    end
    else if ((csr_we == HI) && (csr_addr == CSR_MEPC)) begin
      mepc <= csr_wdat[31:2];
    end
  end : _mepc

  // the rest of the trap's record: data, no reset (software writes before
  // it reads, and a trap writes them all)
  always_ff @(posedge clk) begin : _csr_data
    if (trap == HI) begin
      mcause <= cpu_data_t'(cause);
      mtval  <= tval;
    end
    else if (intr == HI) begin  // the instruction at pc has not started
      mcause <= irq_e ? MCAUSE_MEI : MCAUSE_MTI;  // the external one first
      mtval  <= '0;
    end
    else if (csr_we == HI) begin
      if (csr_addr == CSR_MSCRATCH) begin
        mscratch <= csr_wdat;
      end
      if (csr_addr == CSR_MCAUSE) begin
        mcause <= csr_wdat;
      end
      if (csr_addr == CSR_MTVAL) begin
        mtval <= csr_wdat;
      end
    end
  end : _csr_data

  //-------------------------------------------------
  // Jumps, branches and the next PC. The PC counts words (pc[31:2]). One
  // adder makes PC + immediate for JAL, the branches and AUIPC; JALR's
  // target comes from the adder-subtractor, rs1 + imm. A trap goes to
  // mtvec, MRET back to mepc
  //-------------------------------------------------
  logic writes_rd;  // the instruction writes rd

  assign writes_rd = instr_decode.ALUIMM
                   | instr_decode.ALUREG
                   | instr_decode.JALR
                   | instr_decode.JAL
                   | instr_decode.LUI
                   | instr_decode.AUIPC
                   | instr_decode.LOAD
                   | instr_decode.CSR;

  always_comb begin : _jmp_branch
    inc_pc = pc + cpu_pc_t'(1);

    unique case (HI)
      instr_decode.JAL:   pc_imm = pc + imm_jump[31:2];
      instr_decode.BRNCH: pc_imm = pc + imm_brnch[31:2];
      default:            pc_imm = pc + imm_uload[31:2];  // AUIPC
    endcase

    priority case (HI)  // after a trap: mtvec
      (state == TRAP):                   next_pc = mtvec;
      instr_decode.MRET:                 next_pc = mepc;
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
      instr_decode.CSR:                    rf_wdat = csr_rdat;
      default:                             rf_wdat = alu_out;
    endcase
  end : _jmp_branch

  //-------------------------------------------------
  // FENCE has no work to do here: decoded only to be legal
  //-------------------------------------------------
  logic NC_fence;

  assign NC_fence = instr_decode.FENCE;

endmodule : cpu123_core

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 15: the CPU core, with CSRs and traps
// -----------------------------------------------------------------------------
