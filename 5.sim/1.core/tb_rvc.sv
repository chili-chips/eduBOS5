// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// PLUS_RVC test of eduBOS5 (run-rvc.sh): the fetch of 16-bit and 32-bit
// instructions at any halfword. A fixed program, built here:
//  - two 16-bit instructions in one word
//  - a 32-bit instruction across a word boundary, in sequence, also
//    several in a row
//  - a jump to a 2-mod-4 address onto a 16-bit instruction, and onto a
//    32-bit one (no clock more: the IMEM gives the 32 bits from any
//    halfword in one read)
//  - a jump to the last halfword of IMEM, whose next halfword wraps to 0
//  - a return (c.jr) to a 2-mod-4 address
//  - an ecall at a 2-mod-4 address, its mepc, and an mret at a 2-mod-4
//    address back to one
//  - misa: I and C
//  - c.beqz on a register that is 0 and c.bnez on one that is not, whose
//    rs2 field (the offset bits) names a register that is not 0: they must
//    compare with x0, taken both, to 2-mod-4 targets
//  - c.jal and c.jalr: their link address is pc + 2, not pc + 4
//  - c.ebreak at the end: the core halts
// It checks the results the program stores, and the clocks between
// retirements (RVFI) at the instructions that matter. IMEM_WAIT: the IMEM
// answers late at random, as a cache miss; each clock the core waits for it
// adds one clock to the gap, no more.
//==========================================================================
module tb_rvc;
  import edubos5_pkg::*;
  parameter bit IMEM_WAIT = 1'b1;  // 1: the fetched word comes late at random

  localparam int CODE = 256;  // program halfwords: 512 bytes
  localparam int DATA = 64;  // data words

  logic clk = 1'b0;
  logic arst_n = 1'b0;
  always begin
    #5ns clk = ~clk;
  end

  //--- the program, in halfwords ---
  logic [15:0] code[CODE];
  int at = 0;  // the halfword the next instruction goes to

  task automatic org(int addr);  // a byte address; c.nop up to it
    while (at < addr / 2) begin
      code[at] = 16'h0001;
      at++;
    end
  endtask
  task automatic put16(logic [15:0] c);
    code[at] = c;
    at++;
  endtask
  task automatic put32(logic [31:0] w);  // the low half first
    code[at]   = w[15:0];
    code[at+1] = w[31:16];
    at += 2;
  endtask
  function automatic int pc_now();  // the byte address of the next one
    return 2 * at;
  endfunction

  // RV32C encoders: x8-x15 for the 3-bit register fields
  function automatic logic [15:0] c_li(logic [4:0] rd, logic [5:0] imm);
    return {3'b010, imm[5], rd, imm[4:0], 2'b01};
  endfunction
  function automatic logic [15:0] c_addi(logic [4:0] rd, logic [5:0] imm);
    return {3'b000, imm[5], rd, imm[4:0], 2'b01};
  endfunction
  function automatic logic [15:0] c_mv(logic [4:0] rd, rs2);
    return {4'b1000, rd, rs2, 2'b10};
  endfunction
  function automatic logic [15:0] c_jr(logic [4:0] rs1);
    return {4'b1000, rs1, 5'd0, 2'b10};
  endfunction
  function automatic logic [15:0] c_jalr(logic [4:0] rs1);  // x1 = pc + 2
    return {4'b1001, rs1, 5'd0, 2'b10};
  endfunction
  function automatic logic [15:0] c_sw(logic [4:0] rs2, rs1, logic [6:0] off);
    return {3'b110, off[5:3], rs1[2:0], off[2], off[6], rs2[2:0], 2'b00};
  endfunction
  function automatic logic [15:0] c_bz(logic ne, logic [4:0] rs1, int from, int to);
    logic [8:0] o;  // c.beqz, c.bnez (ne): offset bits [4:2] are the rs2 field
    o = 9'(to - from);
    return {2'b11, ne, o[8], o[4:3], rs1[2:0], o[7:6], o[2:1], o[5], 2'b01};
  endfunction
  function automatic logic [15:0] c_j(int from, int to);
    logic [11:0] o;
    o = 12'(to - from);
    return {3'b101, o[11], o[4], o[9:8], o[10], o[6], o[7], o[3:1], o[5], 2'b01};
  endfunction
  function automatic logic [15:0] c_jal(int from, int to);  // RV32: x1 = pc + 2
    logic [15:0] j;  // c.j's, with funct3 001
    j = c_j(from, to);
    return {3'b001, j[12:0]};
  endfunction
  localparam logic [15:0] C_EBREAK = 16'h9002;

  // RV32I encoders
  function automatic logic [31:0] addi(logic [4:0] rd, rs1, logic [11:0] imm);
    return {imm, rs1, 3'd0, rd, 7'b001_0011};
  endfunction
  function automatic logic [31:0] jal(logic [4:0] rd, int from, int to);
    logic [20:0] o;
    o = 21'(to - from);
    return {o[20], o[10:1], o[11], o[19:12], rd, 7'b110_1111};
  endfunction
  function automatic logic [31:0] csr(csr_op_t op, logic [4:0] rd, logic [11:0] a,
                                      logic [4:0] rs1);
    return {a, rs1, 1'b0, op, rd, 7'b111_0011};
  endfunction
  function automatic logic [31:0] priv(funct12_priv_t f);
    return {f, 5'd0, 3'd0, 5'd0, 7'b111_0011};
  endfunction

  // where the instructions that matter are, byte addresses
  localparam int SPAN_SEQ = 'h006;  // 32-bit, across words, in sequence
  localparam int T16 = 'h042;  // a jump's target, 2 mod 4, 16-bit
  localparam int RET = 'h04A;  // c.jr's target, 2 mod 4
  localparam int T32 = 'h082;  // a jump's target, 2 mod 4, 32-bit across words
  localparam int TRAP = 'h0C2;  // the ecall part
  localparam int AT_ECALL = 'h0CA;  // the ecall, 2 mod 4
  localparam int HANDLER = 'h100;  // mtvec
  localparam int AT_MRET = 'h10E;  // the mret, 2 mod 4
  localparam int BACK = 'h0E2;  // back from the last halfword
  localparam int BEQZ_T = 'h0EE;  // c.beqz's target, 2 mod 4
  localparam int BNEZ_T = 'h0F6;  // c.bnez's
  localparam int AT_CJAL = 'h0F8;  // the c.jal
  localparam int CJAL_T = 'h122;  // its target, 2 mod 4
  localparam int AT_CJALR = 'h12A;  // the c.jalr, 2 mod 4
  localparam int CJALR_T = 'h140;  // its target
  localparam int LAST = 2 * CODE - 2;  // the last halfword of IMEM

  initial begin : _program
    code = '{default: 16'h0001};
    // two 16-bit ones in word 0; then 32-bit ones across words
    put16(c_li(12, 0));  // x12: the results' base
    put16(c_li(8, 5));
    put16(c_addi(8, 3));  // x8 = 8
    put32(addi(9, 8, 100));  // SPAN_SEQ: x9 = 108
    put16(c_sw(9, 12, 0));  // [0] = 108
    put16(c_j(pc_now(), T16));
    // a 16-bit target at 2 mod 4, then a JAL across words to a 32-bit one
    org(T16);
    put16(c_li(11, 9));
    put16(c_sw(11, 12, 4));  // [1] = 9
    put32(jal(1, pc_now(), T32));  // x1 = RET
    put16(c_sw(13, 12, 8));  // RET: [2] = 0x123
    put16(c_mv(14, 1));
    put16(c_sw(14, 12, 12));  // [3] = RET
    put16(c_j(pc_now(), TRAP));
    org(T32);
    put32(addi(13, 0, 12'h123));
    put16(c_jr(1));
    // an ecall at 2 mod 4; mret comes back 4 bytes on, at 2 mod 4 too
    org(TRAP);
    put32(addi(15, 0, 12'(HANDLER)));
    put32(csr(CSR_RW, 0, CSR_MTVEC, 15));
    put32(priv(ECALL));  // ECALL
    put16(c_sw(10, 12, 16));  // [4] = the ecall's mepc
    put32(csr(CSR_RS, 11, CSR_MISA, 0));
    put16(c_sw(11, 12, 20));  // [5] = misa
    put16(c_li(9, 6'h3F));  // x9 = -1
    put16(c_sw(9, 12, 24));  // [6] = -1
    put16(c_j(pc_now(), LAST));
    org(BACK);
    put16(c_sw(8, 12, 28));  // [7] = 8: back from LAST
    // x0, not the register the offset bits name: x8 (8) both times
    put16(c_li(11, 0));
    put16(c_bz(0, 12, pc_now(), BEQZ_T));  // x12 is 0: taken
    put16(c_li(11, 1));
    org(BEQZ_T);
    put16(c_bz(1, 8, pc_now(), BNEZ_T));  // x8 is 8: taken
    put16(c_addi(11, 2));
    org(BNEZ_T);
    put16(c_sw(11, 12, 32));  // [8] = 0: both taken
    // 16-bit jumps link to pc + 2: over the handler
    org(AT_CJAL);
    put16(c_jal(pc_now(), CJAL_T));
    // the handler: 32-bit ones at 2 mod 4, in a row
    org(HANDLER);
    put16(16'h0001);
    put32(csr(CSR_RS, 10, CSR_MEPC, 0));
    put32(addi(15, 10, 12'd4));
    put32(csr(CSR_RW, 0, CSR_MEPC, 15));
    put32(priv(MRET));  // MRET
    org(CJAL_T);
    put16(c_mv(14, 1));
    put16(c_sw(14, 12, 36));  // [9] = AT_CJAL + 2
    put32(addi(15, 0, 12'(CJALR_T)));
    org(AT_CJALR);
    put16(c_jalr(15));
    org(CJALR_T);
    put16(c_mv(14, 1));
    put16(c_sw(14, 12, 40));  // [10] = AT_CJALR + 2
    put16(C_EBREAK);
    // the last halfword: a 16-bit one, whose fetch reads halfword 0 too
    org(LAST);
    put16(c_j(LAST, BACK));
  end : _program

  //--- the memories and the bus: a load answers a clock later ---
  // IMEM as imem.sv with PLUS_RVC: the 32 bits from halfword h on, h + 1
  // wrapping at the end
  logic [29:0] imem_addr;
  logic        imem_half;
  logic [31:0] imem_rdat;
  logic        imem_rdy, imem_vld;
  logic [31:0] dmem_addr, dmem_wdat, dmem_rdat;
  we_bs_t      dmem_we;
  logic        dmem_vld, dmem_rdy, halted;
  logic [31:0] data[DATA];
  logic        ram_ready = 1'b0, load_wait = 1'b0;

  // IMEM_WAIT: one read in 4 is late; its word is garbage meanwhile
  always @(posedge clk) begin
    int h;
    logic ok;
    h         = 2 * int'(imem_addr) + int'(imem_half);
    ok        = !IMEM_WAIT || ($urandom % 4 != 0);
    imem_rdy  <= ok;
    imem_rdat <= ok ? {code[(h+1)%CODE], code[h%CODE]} : $urandom;
    dmem_rdat <= data[dmem_addr[7:2]];
    ram_ready <= dmem_vld;
    load_wait <= dmem_vld & (dmem_we == NOWR) & ~ram_ready;
    if (arst_n & dmem_vld & (dmem_we == WORD)) begin
      data[dmem_addr[7:2]] <= dmem_wdat;
    end
  end
  assign dmem_rdy = (ram_ready & load_wait) | (dmem_vld & (dmem_we != NOWR));

  logic        rvfi_valid;
  logic [31:0] rvfi_insn, rvfi_pc_rdata;

  edubos5 #(
      .PLUS_3STG     (1),
      .PLUS_COUNTERS (1'b1),
      .PLUS_IRQ      (1'b1),
      .PLUS_RVC      (1'b1)
  ) uut (
      .clk,
      .arst_n,
      .irq_timer     (1'b0),
      .irq_ext       (1'b0),
      .imem_addr,
      .imem_half,
      .imem_rdat,
      .imem_rdy,
      .imem_vld,
      .dmem_addr,
      .dmem_we,
      .dmem_strobe   (),
      .dmem_wdat,
      .dmem_rdat,
      .dmem_rdy,
      .dmem_vld,
      .halt          (1'b0),
      .halted,
      .rvfi_valid,
      .rvfi_order    (),
      .rvfi_insn,
      .rvfi_trap     (),
      .rvfi_halt     (),
      .rvfi_intr     (),
      .rvfi_mode     (),
      .rvfi_ixl      (),
      .rvfi_rs1_addr (),
      .rvfi_rs2_addr (),
      .rvfi_rs1_rdata(),
      .rvfi_rs2_rdata(),
      .rvfi_rd_addr  (),
      .rvfi_rd_wdata (),
      .rvfi_pc_rdata,
      .rvfi_pc_wdata (),
      .rvfi_mem_addr (),
      .rvfi_mem_rmask(),
      .rvfi_mem_wmask(),
      .rvfi_mem_rdata(),
      .rvfi_mem_wdata()
  );

  //--- the checks ---
  int errors = 0;

  function automatic void check(string what, logic [31:0] act, exp);
    if (act !== exp) begin
      $display("FAIL: %s: %h, expected %h", what, act, exp);
      errors++;
    end
  endfunction

  // clocks from the retirement before; 0: not checked
  function automatic int gap_of(int pc);
    case (pc)
      SPAN_SEQ:    return 3;  // in sequence: no clock more
      T16:         return 4;  // after a jump: FETCH_TARGET
      RET:         return 4;
      T32:         return 4;  // as T16: one read
      AT_ECALL + 4: return 4;  // back from mret
      HANDLER + 2: return 3;  // 32-bit ones at 2 mod 4, in a row
      HANDLER + 6: return 3;
      AT_MRET:     return 3;
      LAST:        return 4;
      BACK:        return 4;
      BEQZ_T:      return 4;  // a taken branch: as a jump
      BNEZ_T:      return 4;
      CJAL_T:      return 4;  // after c.jal, c.jalr: as after c.j
      CJALR_T:     return 4;
      default:     return 0;
    endcase
  endfunction

  // waits: the clocks the core waited for a fetched word since the last
  // retirement, each one clock more
  int clocks = 0, last = 0, n_ret = 0, n_gap = 0, waits = 0, n_wait = 0;
  always @(posedge clk) begin
    clocks <= clocks + 1;
    if (arst_n && imem_vld && !imem_rdy) begin
      waits++;
      n_wait++;
    end
    if (arst_n && rvfi_valid) begin
      int g;
      g = gap_of(int'(rvfi_pc_rdata));
      if (g != 0) begin
        n_gap++;
        if (clocks - last != g + waits) begin
          $display("FAIL: pc %h retired %0d clocks after the one before, expected %0d + %0d waits",
                   rvfi_pc_rdata, clocks - last, g, waits);
          errors++;
        end
      end
      if (int'(rvfi_pc_rdata) == T16) check("rvfi_insn at T16", rvfi_insn, {16'd0, c_li(11, 9)});
      if (int'(rvfi_pc_rdata) == T32) check("rvfi_insn at T32", rvfi_insn, addi(13, 0, 12'h123));
      last <= clocks;
      waits = 0;
      n_ret++;
    end
  end

  initial begin : _run
    data = '{default: '0};
    #32ns arst_n = 1'b1;
    repeat (4) @(posedge clk);
    for (int c = 0; c < 2000 && halted !== 1'b1; c++) @(posedge clk);
    if (halted !== 1'b1) begin
      $display("FAIL: no halt (c.ebreak) after 2000 clocks");
      errors++;
    end
    repeat (4) @(posedge clk);
    check("32-bit across words, in sequence", data[0], 108);
    check("16-bit at a 2-mod-4 target", data[1], 9);
    check("32-bit at a 2-mod-4 target", data[2], 32'h123);
    check("return address", data[3], RET);
    check("mepc of the ecall", data[4], AT_ECALL);
    check("misa", data[5], 32'h4000_0104);
    check("two 16-bit in a word", data[6], 32'hFFFF_FFFF);
    check("back from the last halfword", data[7], 8);
    check("c.beqz, c.bnez compare with x0", data[8], 0);
    check("c.jal links to pc + 2", data[9], AT_CJAL + 2);
    check("c.jalr links to pc + 2", data[10], AT_CJALR + 2);
    if (n_gap != 14) begin
      $display("FAIL: %0d of the 14 timed instructions retired", n_gap);
      errors++;
    end
    $display("%s: PLUS_RVC, %0d instructions retired, %0d timed, %0d fetch waits",
             errors ? "FAIL" : "PASS", n_ret, n_gap, n_wait);
    $finish;
  end : _run
endmodule : tb_rvc
