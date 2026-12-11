// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The CPU123 benches' reference: RV32I as a few lines of software, written
//   from the RISC-V spec, not from the labs' RTL. A bench gives it each
//   instruction the CPU executes; it says what the CPU must do: the
//   register it writes and the value, and the next PC. Lab 11 makes such a
//   model the golden reference of the whole CPU: an ISS.
//
//   ALU (register and immediate), LUI, AUIPC, JAL, JALR, the branches.
//   Loads, stores, FENCE and SYSTEM: not here (no write; the PC moves on).
//   A register the program reads before it writes is reported: the
//   hardware holds an unknown value there.
//==========================================================================

package rv32i_ref_pkg;

  class rv32i_ref;
    logic [31:0] pc;
    logic [31:0] x[32];
    bit          written[32];

    // what the last instruction did
    bit          we;          // it writes rd
    logic [4:0]  rd;
    logic [31:0] wdata;
    logic [31:0] next_pc;
    bit          known;       // an instruction of the list above
    bit          taken;       // a branch, taken
    int          bad_reads;   // reads of a register never written

    function new();
      pc = '0;
      foreach (x[i]) begin
        x[i]       = '0;
        written[i] = 1'b0;
      end
      bad_reads = 0;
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

    // execute one instruction, at pc
    function void exec(logic [31:0] in);
      logic [6:0]  opcode, funct7;
      logic [2:0]  funct3;
      logic [4:0]  rs1, rs2;
      logic [31:0] a, b, imm_i, imm_s, imm_b, imm_u, imm_j, res, target;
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
      res     = '0;
      next_pc = pc + 32'd4;
      a       = '0;
      b       = '0;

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
        end
        7'b1100111: begin  // JALR: the target's bit 0 is cleared
          target  = rd_reg(rs1) + imm_i;
          res     = pc + 32'd4;
          next_pc = {target[31:1], 1'b0};
          we      = 1'b1;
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
          end
        end
        default: known = 1'b0;
      endcase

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
