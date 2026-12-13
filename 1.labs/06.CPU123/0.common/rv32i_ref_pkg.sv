// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The CPU123 benches' reference: RV32I as a few lines of software, written
//   from the RISC-V spec, not from the labs' RTL. A bench gives it each
//   instruction the CPU executes; it says what the CPU must do: the
//   register it writes and the value, the next PC, and (labs 8 and up) the
//   store it makes. Lab 11 makes such a model the golden reference of the
//   whole CPU: an ISS.
//
//   ALU (register and immediate), LUI, AUIPC, JAL, JALR, the branches.
//   Loads and stores when the bench turns the memory on (mem_on, labs 8
//   and up; it loads the program with mem_w): a byte at a time, so a
//   misaligned access is no harder than any other. An address with bit 31
//   set is I/O (labs 9 and up): a load from it gets io_rdata, which the
//   bench sets to what the CPU read (I/O is the bench's, not the model's);
//   a store to it changes no memory. Without mem_on, loads and stores, and
//   always FENCE and SYSTEM: no write; the PC moves on.
//   A register the program reads before it writes is reported, and so is
//   a load of a byte never written: the hardware holds an unknown value
//   there.
//
//   Machine mode, when the bench turns it on (priv_on, labs 13 and up),
//   from the RISC-V privileged spec: Zicsr, the trap CSRs, ECALL, EBREAK,
//   MRET, WFI, and every encoding that is not an instruction of RV32I,
//   Zicsr or these four: an illegal-instruction trap. A jump or taken
//   branch to an address that is not a multiple of 4: an
//   instruction-address-misaligned trap (no C extension). A trap writes no
//   register and no memory: mepc = its PC, mcause, mtval, MPIE = MIE,
//   MIE = 0, then the PC is mtvec. Loads and stores never trap: the labs'
//   CPU does misaligned ones in hardware (lab 8), as the spec allows.
//   Where the spec lets the CPU choose (WARL fields), this model makes the
//   labs' choices: mtvec direct mode only (bits 1:0 read 0), mepc bits 1:0
//   read 0, MPP always 3 (machine mode only), misa = RV32I, mtval = the
//   instruction (illegal), the PC (EBREAK), the target (misaligned jump), 0
//   (ECALL, interrupts). The counters (Zicntr) are not there: a read traps.
//   Interrupts (labs 14 and up): mie_mask holds the bits mie and mip have
//   (0: neither CSR exists); the bench sets mip to the CPU's pending lines.
//   irq_due() says an interrupt must be taken before the next
//   instruction; take_irq() takes it (external 11 before timer 7).
//==========================================================================

package rv32i_ref_pkg;

  class rv32i_ref;
    logic [31:0] pc;
    logic [31:0] x[32];
    bit          written[32];

    // the memory, labs 8 and up: a byte an address, only those written
    bit          mem_on;
    logic [7:0]  mem[logic [31:0]];
    logic [31:0] io_rdata;    // what an I/O load reads: set by the bench

    // machine mode, labs 13 and up
    bit          priv_on;     // the bench turns it on
    logic [31:0] mie_mask;    // the interrupt bits of mie and mip (labs 14 and up)
    logic [31:0] mip;         // the pending lines: set by the bench
    bit          st_mie, st_mpie;  // mstatus.MIE, MPIE
    logic [31:0] mtvec, mepc, mcause, mtval, mscratch, mie;

    // what the last instruction did
    bit          we;          // it writes rd
    logic [4:0]  rd;
    logic [31:0] wdata;
    logic [31:0] next_pc;
    bit          known;       // an instruction of the list above
    bit          taken;       // a branch, taken
    bit          ld, st;      // a load, a store
    bit          io;          // to or from I/O
    logic [31:0] addr;        // the load's or store's address
    int          size;        // its bytes: 1, 2 or 4
    logic [31:0] st_data;     // the store's data, in the low bytes
    bit          trap;        // it trapped (priv_on): mcause, mtval say why
    bit          is_mret, is_wfi;
    int          bad_reads;   // reads of a register never written
    int          bad_loads;   // loads of a byte never written

    function new();
      pc = '0;
      foreach (x[i]) begin
        x[i]       = '0;
        written[i] = 1'b0;
      end
      mem_on    = 1'b0;
      io_rdata  = '0;
      bad_reads = 0;
      bad_loads = 0;
      priv_on   = 1'b0;
      mie_mask  = '0;
      mip       = '0;
      st_mie    = 1'b0;
      st_mpie   = 1'b0;
      mtvec     = '0;
      mepc      = '0;
      mcause    = '0;
      mtval     = '0;
      mscratch  = '0;
      mie       = '0;
    endfunction

    function logic [31:0] rd_reg(logic [4:0] r);
      if (r == 5'd0) begin
        return '0;
      end
      if (!written[r]) begin
        bad_reads++;
      end
      return x[r];
    endfunction

    // a word into the memory, at a byte address (the program, its data)
    function void mem_w(logic [31:0] a, logic [31:0] w);
      for (int i = 0; i < 4; i++) begin
        mem[a+i] = w[8*i+:8];
      end
    endfunction

    // a byte of the memory; X if never written
    function logic [7:0] mem_b(logic [31:0] a);
      return mem.exists(a) ? mem[a] : 8'hxx;
    endfunction

    // the CSRs of machine mode: is there one at this address, and its value
    function bit csr_exists(logic [11:0] a);
      case (a)
        12'h300, 12'h301, 12'h305, 12'h310, 12'h340, 12'h341, 12'h342, 12'h343,
        12'hF11, 12'hF12, 12'hF13, 12'hF14, 12'hF15:
        return 1'b1;
        12'h304, 12'h344: return (mie_mask != '0);  // mie, mip: labs 14 and up
        default: return 1'b0;
      endcase
    endfunction

    function logic [31:0] csr_rd(logic [11:0] a);
      case (a)
        12'h300: return {19'd0, 2'b11, 3'd0, st_mpie, 3'd0, st_mie, 3'd0};  // mstatus
        12'h301: return 32'h4000_0100;  // misa: MXL 1 (32 bits), I
        12'h304: return mie & mie_mask;
        12'h305: return mtvec;
        12'h340: return mscratch;
        12'h341: return mepc;
        12'h342: return mcause;
        12'h343: return mtval;
        12'h344: return mip & mie_mask;
        default: return '0;  // mstatush, mvendorid, marchid, mimpid, mhartid, mconfigptr
      endcase
    endfunction

    function void csr_wr(logic [11:0] a, logic [31:0] v);
      case (a)
        12'h300: begin
          st_mie  = v[3];
          st_mpie = v[7];
        end
        12'h304: mie = v & mie_mask;
        12'h305: mtvec = {v[31:2], 2'b00};
        12'h340: mscratch = v;
        12'h341: mepc = {v[31:2], 2'b00};
        12'h342: mcause = v;
        12'h343: mtval = v;
        default: ;  // misa, mip, mstatush: their bits do not change
      endcase
    endfunction

    // an encoding of RV32I, Zicsr, or ECALL, EBREAK, MRET, WFI: legal
    function bit legal(logic [31:0] in);
      logic [6:0] funct7;
      logic [2:0] funct3;
      funct3 = in[14:12];
      funct7 = in[31:25];
      if (in[1:0] != 2'b11) begin
        return 1'b0;
      end
      case (in[6:0])
        7'b0110111, 7'b0010111, 7'b1101111: return 1'b1;  // LUI, AUIPC, JAL
        7'b1100111: return (funct3 == 3'd0);  // JALR
        7'b1100011: return !(funct3 inside {3'd2, 3'd3});  // branches
        7'b0000011: return (funct3 inside {3'd0, 3'd1, 3'd2, 3'd4, 3'd5});  // loads
        7'b0100011: return (funct3 inside {3'd0, 3'd1, 3'd2});  // stores
        7'b0010011: begin  // ALU immediate: the shifts by 0 to 31 only
          if (funct3 == 3'd1) return (funct7 == 7'h00);
          if (funct3 == 3'd5) return (funct7 inside {7'h00, 7'h20});
          return 1'b1;
        end
        7'b0110011: begin  // ALU register
          if (funct7 == 7'h00) return 1'b1;
          return (funct7 == 7'h20) && (funct3 inside {3'd0, 3'd5});
        end
        7'b0001111: return (funct3 == 3'd0);  // FENCE (no FENCE.I: no Zifencei)
        7'b1110011: begin
          if (funct3 == 3'd0) begin  // ECALL, EBREAK, MRET, WFI
            return (in inside {32'h0000_0073, 32'h0010_0073, 32'h3020_0073, 32'h1050_0073});
          end
          if (funct3 == 3'd4) begin
            return 1'b0;
          end
          // a CSR instruction: the CSR must exist; a write to a read-only one
          // (address bits 11:10 = 3) is illegal. CSRRS, CSRRC with rs1 (or
          // uimm) 0 do not write
          if (!csr_exists(in[31:20])) begin
            return 1'b0;
          end
          if ((in[31:30] == 2'b11) && ((funct3[1:0] == 2'b01) || (in[19:15] != 5'd0))) begin
            return 1'b0;
          end
          return 1'b1;
        end
        default: return 1'b0;
      endcase
    endfunction

    // a trap: why, and what mtval gets
    function void take_trap(logic [31:0] cause, logic [31:0] tval);
      trap    = 1'b1;
      we      = 1'b0;
      st      = 1'b0;
      ld      = 1'b0;
      mepc    = pc;
      mcause  = cause;
      mtval   = tval;
      st_mpie = st_mie;
      st_mie  = 1'b0;
      next_pc = mtvec;
    endfunction

    // labs 14 and up: an interrupt is due before the next instruction
    function bit irq_due();
      return priv_on && st_mie && ((mie & mip & mie_mask) != '0);
    endfunction

    // take it: the highest one pending and enabled, external (11) first,
    // then timer (7). The instruction at pc has not run: mepc = pc
    function void take_irq();
      logic [31:0] p;
      p       = mie & mip & mie_mask;
      mepc    = pc;
      mcause  = p[11] ? 32'h8000_000B : 32'h8000_0007;
      mtval   = '0;
      st_mpie = st_mie;
      st_mie  = 1'b0;
      pc      = mtvec;
    endfunction

    // execute one instruction, at pc
    function void exec(logic [31:0] in);
      logic [6:0]  opcode, funct7;
      logic [2:0]  funct3;
      logic [4:0]  rs1, rs2;
      logic [31:0] a, b, imm_i, imm_s, imm_b, imm_u, imm_j, res, target, csr_old, csr_src;
      bit          jumps;
      opcode = in[6:0];
      rd     = in[11:7];
      funct3 = in[14:12];
      rs1    = in[19:15];
      rs2    = in[24:20];
      funct7 = in[31:25];
      imm_i  = {{20{in[31]}}, in[31:20]};
      imm_s  = {{20{in[31]}}, in[31:25], in[11:7]};
      imm_b  = {{19{in[31]}}, in[31], in[7], in[30:25], in[11:8], 1'b0};
      imm_u  = {in[31:12], 12'd0};
      imm_j  = {{11{in[31]}}, in[31], in[19:12], in[20], in[30:21], 1'b0};

      we      = 1'b0;
      known   = 1'b1;
      taken   = 1'b0;
      ld      = 1'b0;
      st      = 1'b0;
      io      = 1'b0;
      trap    = 1'b0;
      is_mret = 1'b0;
      is_wfi  = 1'b0;
      jumps   = 1'b0;
      res     = '0;
      next_pc = pc + 32'd4;
      a       = '0;
      b       = '0;

      if (priv_on && !legal(in)) begin
        take_trap(32'd2, in);  // illegal instruction: mtval is the instruction
        pc = next_pc;
        return;
      end

      case (opcode)
        7'b0110011, 7'b0010011: begin  // ALUREG, ALUIMM
          a = rd_reg(rs1);
          b = (opcode == 7'b0110011) ? rd_reg(rs2) : imm_i;
          case (funct3)
            3'b000:  res = ((opcode == 7'b0110011) && funct7[5]) ? a - b : a + b;
            3'b001:  res = a << b[4:0];
            3'b010:  res = {31'd0, $signed(a) < $signed(b)};
            3'b011:  res = {31'd0, a < b};
            3'b100:  res = a ^ b;
            3'b101:  res = funct7[5] ? 32'($signed(a) >>> b[4:0]) : a >> b[4:0];
            3'b110:  res = a | b;
            default: res = a & b;
          endcase
          we = 1'b1;
        end
        7'b0110111: begin  // LUI
          res = imm_u;
          we  = 1'b1;
        end
        7'b0010111: begin  // AUIPC
          res = pc + imm_u;
          we  = 1'b1;
        end
        7'b1101111: begin  // JAL
          res     = pc + 32'd4;
          next_pc = pc + imm_j;
          we      = 1'b1;
          jumps   = 1'b1;
        end
        7'b1100111: begin  // JALR: the target's bit 0 is cleared
          target  = rd_reg(rs1) + imm_i;
          res     = pc + 32'd4;
          next_pc = {target[31:1], 1'b0};
          we      = 1'b1;
          jumps   = 1'b1;
        end
        7'b1100011: begin  // the branches
          a = rd_reg(rs1);
          b = rd_reg(rs2);
          case (funct3)
            3'b000:  taken = (a == b);
            3'b001:  taken = (a != b);
            3'b100:  taken = ($signed(a) < $signed(b));
            3'b101:  taken = ($signed(a) >= $signed(b));
            3'b110:  taken = (a < b);
            3'b111:  taken = (a >= b);
            default: known = 1'b0;
          endcase
          if (taken) begin
            next_pc = pc + imm_b;
            jumps   = 1'b1;
          end
        end
        7'b0000011: begin  // the loads: LB, LH, LW, LBU, LHU
          if (mem_on && (funct3 inside {3'b000, 3'b001, 3'b010, 3'b100, 3'b101})) begin
            addr = rd_reg(rs1) + imm_i;
            size = 1 << funct3[1:0];
            io   = addr[31];
            ld   = 1'b1;
            if (io) begin
              res = io_rdata;
            end
            else begin
              for (int i = 0; i < size; i++) begin
                res[8*i+:8] = mem_b(addr + i);
                if (!mem.exists(addr + i)) begin
                  bad_loads++;
                end
              end
            end
            if (funct3 == 3'b000) res = {{24{res[7]}}, res[7:0]};
            if (funct3 == 3'b001) res = {{16{res[15]}}, res[15:0]};
            if (funct3 == 3'b100) res = {24'd0, res[7:0]};
            if (funct3 == 3'b101) res = {16'd0, res[15:0]};
            we = 1'b1;
          end
          else begin
            known = 1'b0;
          end
        end
        7'b0100011: begin  // the stores: SB, SH, SW
          if (mem_on && (funct3 inside {3'b000, 3'b001, 3'b010})) begin
            addr    = rd_reg(rs1) + imm_s;
            size    = 1 << funct3[1:0];
            st_data = rd_reg(rs2);
            io      = addr[31];
            st      = 1'b1;
            if (!io) begin
              for (int i = 0; i < size; i++) begin
                mem[addr+i] = st_data[8*i+:8];
              end
            end
          end
          else begin
            known = 1'b0;
          end
        end
        7'b1110011: begin  // SYSTEM: machine mode only (priv_on)
          if (!priv_on) begin
            known = 1'b0;
          end
          else if (funct3 == 3'd0) begin
            case (in)
              32'h0000_0073: take_trap(32'd11, '0);  // ECALL from machine mode
              32'h0010_0073: take_trap(32'd3, pc);  // EBREAK: mtval is its PC
              32'h3020_0073: begin  // MRET
                next_pc = mepc;
                st_mie  = st_mpie;
                st_mpie = 1'b1;
                is_mret = 1'b1;
              end
              default: is_wfi = 1'b1;  // WFI: no work, the PC moves on
            endcase
          end
          else begin  // CSRRW, CSRRS, CSRRC and their immediate forms
            csr_old = csr_rd(in[31:20]);
            csr_src = funct3[2] ? {27'd0, rs1} : rd_reg(rs1);
            case (funct3[1:0])
              2'b01:   csr_wr(in[31:20], csr_src);
              2'b10:   if (rs1 != 5'd0) csr_wr(in[31:20], csr_old | csr_src);
              default: if (rs1 != 5'd0) csr_wr(in[31:20], csr_old & ~csr_src);
            endcase
            res = csr_old;
            we  = 1'b1;
          end
        end
        default: known = 1'b0;
      endcase

      // a jump or a taken branch to an address not a multiple of 4: it
      // traps, and writes no register
      if (priv_on && jumps && (next_pc[1:0] != 2'b00)) begin
        take_trap(32'd0, next_pc);
      end

      if (rd == 5'd0) begin
        we = 1'b0;  // x0 stays 0
      end
      wdata = res;
      if (we) begin
        x[rd]       = res;
        written[rd] = 1'b1;
      end
      pc = next_pc;
    endfunction
  endclass

endpackage : rv32i_ref_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 labs: the benches' RV32I reference
// -----------------------------------------------------------------------------
