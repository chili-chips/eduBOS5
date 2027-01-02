// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// PLUS_RTOS test of eduBOS5 (run-rtos.sh): what FreeRTOS needs from the core.
// A fixed program, built here from its instructions:
//  - Zicsr: every form (csrrw, csrrs, csrrc and the i ones) on mtvec and
//    mepc; mhartid (any other CSR) reads 0; mstatus shows MPP = 3
//  - two ecalls: the handler moves mepc on by 4 and mrets
//  - wfi: a NOP
//  - a loop of adds, multiplies, stores, loads and branches, while the bench raises the
//    timer and the external interrupt at random. The handler counts them and
//    clears each through a store. The loop's sums must come out as the
//    bench's own: an interrupt that lost or repeated an instruction shows
//  - requests raised while interrupts are off wait until they go on
//  - both requests raised at once while interrupts are off: the external
//    one (mcause 0x8000_000B) must be taken first, then the timer
//  - instret (PLUS_COUNTERS): an ecall and an interrupt's trap entry do not
//    retire, so they do not count
//  - ebreak at the end: the core halts
// The handler uses x26 to x31 only, so it saves nothing.
//==========================================================================
module tb_rtos;
  import edubos5_pkg::*;
  parameter int PLUS_3STG = 0;
  parameter bit STORE_WAIT = 1'b0;    // 1: a bus that holds stores at random
  parameter bit USE_BRAMRF = 1'b0;  // 1: needs PLUS_3STG = 1
  parameter int N_LOOP = 300;         // loop rounds
  // 1: the fetched word comes late at random, as a cache miss: the 3-state
  // core waits for it. The 2-state core takes it in one clock
  parameter bit IMEM_WAIT = (PLUS_3STG == 1);

  localparam int CODE = 256;  // program words
  localparam int DATA = 64;  // data words
  localparam int HANDLER = 128;  // the handler's word address: mtvec 0x200
  localparam int ACK = 60;  // a store of mcause here clears that request
  localparam int PRIO = 61;  // a store here raises both requests at once
  localparam int RES = 0;  // results, words 0 to 20
  localparam int BUF = 32;  // the loop's buffer, words 32 to 39

  logic clk = 1'b0;
  logic arst_n = 1'b0;
  always begin
    #5ns clk = ~clk;
  end

  //--- the program ---
  logic [31:0] code[CODE];
  int at = 0;

  task automatic put(logic [31:0] w);
    code[at] = w;
    at++;
  endtask

  // RV32I encoders: just the instructions the program uses
  function automatic logic [31:0] addi(logic [4:0] rd, rs1, logic [11:0] imm);
    return {imm, rs1, 3'd0, rd, 7'b001_0011};
  endfunction
  function automatic logic [31:0] slli(logic [4:0] rd, rs1, logic [4:0] sh);
    return {7'd0, sh, rs1, 3'd1, rd, 7'b001_0011};
  endfunction
  function automatic logic [31:0] andi(logic [4:0] rd, rs1, logic [11:0] imm);
    return {imm, rs1, 3'd7, rd, 7'b001_0011};
  endfunction
  function automatic logic [31:0] add(logic [4:0] rd, rs1, rs2);
    return {7'd0, rs2, rs1, 3'd0, rd, 7'b011_0011};
  endfunction
  function automatic logic [31:0] sub(logic [4:0] rd, rs1, rs2);
    return {7'b010_0000, rs2, rs1, 3'd0, rd, 7'b011_0011};
  endfunction
  function automatic logic [31:0] mul(logic [4:0] rd, rs1, rs2);
    return {7'd1, rs2, rs1, 3'd0, rd, 7'b011_0011};
  endfunction
  function automatic logic [31:0] xor_(logic [4:0] rd, rs1, rs2);
    return {7'd0, rs2, rs1, 3'd4, rd, 7'b011_0011};
  endfunction
  function automatic logic [31:0] lui(logic [4:0] rd, logic [19:0] imm);
    return {imm, rd, 7'b011_0111};
  endfunction
  function automatic logic [31:0] lw(logic [4:0] rd, rs1, logic [11:0] imm);
    return {imm, rs1, 3'd2, rd, 7'b000_0011};
  endfunction
  function automatic logic [31:0] sw(logic [4:0] rs2, rs1, logic [11:0] imm);
    return {imm[11:5], rs2, rs1, 3'd2, imm[4:0], 7'b010_0011};
  endfunction
  function automatic logic [31:0] branch(logic [2:0] f3, logic [4:0] rs1, rs2, int words);
    logic [12:0] b;
    b = 13'(4 * words);
    return {b[12], b[10:5], rs2, rs1, f3, b[4:1], b[11], 7'b110_0011};
  endfunction
  function automatic logic [31:0] csr(csr_op_t op, logic uimm, logic [4:0] rd, logic [11:0] a,
                                      logic [4:0] rs1);
    return {a, rs1, uimm, op, rd, 7'b111_0011};
  endfunction
  function automatic logic [31:0] priv(funct12_priv_t f);
    return {f, 5'd0, 3'd0, 5'd0, 7'b111_0011};
  endfunction
  localparam logic [11:0] MHARTID = 12'hF14;
  localparam logic [11:0] INSTRET = 12'hC02;
  localparam logic [2:0] BLT = 3'd4, BGE = 3'd5;

  // what the CSR part must leave in the results, word by word
  // (x2 to x14)
  logic [31:0] expect_csr[13] = '{
      32'h0, 32'h200,  // old mtvec, mtvec
      32'h0, 32'h1C, 32'h1C, 32'h10,  // csrrwi, csrrsi, csrrci on mepc, then mepc
      32'h40, 32'h10, 32'h50, 32'h10,  // x8, csrrs, csrrc with it, then mepc
      32'h0, 32'h1800,  // mhartid, mstatus: MPP = 3
      32'hABCD_1234  // csrrw: the old value whole, both halves
  };

  initial begin : _program
    int loop;
    code = '{default: 32'h0000_0013};
    // x26: ecalls, x27: interrupts, counted by the handler
    put(addi(26, 0, 0));
    put(addi(27, 0, 0));
    put(addi(1, 0, 12'h200));
    put(csr(CSR_RW, 0, 2, CSR_MTVEC, 1));  // x2 = old mtvec
    put(csr(CSR_RS, 0, 3, CSR_MTVEC, 0));  // csrr x3, mtvec
    put(csr(CSR_RW, 1, 4, CSR_MEPC, 5'h1C));  // csrrwi
    put(csr(CSR_RS, 1, 5, CSR_MEPC, 5'h03));  // csrrsi: the low bits stay 0
    put(csr(CSR_RC, 1, 6, CSR_MEPC, 5'h0C));  // csrrci
    put(csr(CSR_RS, 0, 7, CSR_MEPC, 0));
    put(addi(8, 0, 12'h40));
    put(csr(CSR_RS, 0, 9, CSR_MEPC, 8));
    put(csr(CSR_RC, 0, 10, CSR_MEPC, 8));
    put(csr(CSR_RS, 0, 11, CSR_MEPC, 0));
    put(csr(CSR_RS, 0, 12, MHARTID, 0));
    put(csr(CSR_RS, 0, 13, CSR_MSTATUS, 0));
    put(lui(14, 20'hABCD1));
    put(addi(14, 14, 12'h234));
    put(csr(CSR_RW, 0, 0, CSR_MEPC, 14));
    put(csr(CSR_RW, 0, 14, CSR_MEPC, 1));
    for (int r = 0; r < 13; r++) put(sw(5'(r + 2), 0, 12'(4 * (RES + r))));
    // instret across the ecalls: 16 (this read, 2 handlers of 7, wfi)
    put(csr(CSR_RS, 0, 2, INSTRET, 0));
    put(priv(ECALL));
    put(priv(WFI));
    put(priv(ECALL));
    put(csr(CSR_RS, 0, 3, INSTRET, 0));
    put(sub(3, 3, 2));
    put(sw(3, 0, 12'(4 * (RES + 19))));
    // interrupts on: mie = MEIE | MTIE (0x880), then mstatus.MIE
    put(lui(15, 20'h1));
    put(addi(15, 15, 12'(-12'h780)));
    put(csr(CSR_RW, 0, 0, CSR_MIE, 15));
    put(csr(CSR_RS, 0, 16, CSR_MIE, 0));
    put(csr(CSR_RS, 1, 0, CSR_MSTATUS, 5'h08));
    // the loop: x17 = i, x19 += i, buf[i % 8] = x19, x22 ^= buf[i % 8],
    // x25 += x19 * i (a multiply: an interrupt must not cut into it)
    put(addi(17, 0, 0));
    put(addi(18, 0, 12'(N_LOOP)));
    put(addi(19, 0, 0));
    put(addi(22, 0, 0));
    put(addi(25, 0, 0));
    loop = at;
    put(add(19, 19, 17));
    put(slli(20, 17, 2));
    put(andi(20, 20, 12'h1C));
    put(sw(19, 20, 12'(4 * BUF)));
    put(lw(21, 20, 12'(4 * BUF)));
    put(xor_(22, 22, 21));
    put(mul(24, 19, 17));
    put(add(25, 25, 24));
    put(addi(17, 17, 1));
    put(branch(BLT, 17, 18, loop - at));
    // priority: both requests raised while interrupts are off, then on
    put(csr(CSR_RC, 1, 0, CSR_MSTATUS, 5'h08));
    put(sw(0, 0, 12'(4 * PRIO)));
    for (int n = 0; n < 4; n++) put(addi(0, 0, 0));
    // instret across: 17 (this read, csrrsi, 2 handlers of 5, 4 NOPs, csrrci)
    put(csr(CSR_RS, 0, 5, INSTRET, 0));
    put(csr(CSR_RS, 1, 0, CSR_MSTATUS, 5'h08));
    for (int n = 0; n < 4; n++) put(addi(0, 0, 0));
    // interrupts off, the results
    put(csr(CSR_RC, 1, 0, CSR_MSTATUS, 5'h08));
    put(csr(CSR_RS, 0, 6, INSTRET, 0));
    put(sub(6, 6, 5));
    put(sw(6, 0, 12'(4 * (RES + 20))));
    put(sw(16, 0, 12'(4 * (RES + 13))));
    put(sw(19, 0, 12'(4 * (RES + 14))));
    put(sw(22, 0, 12'(4 * (RES + 15))));
    put(sw(25, 0, 12'(4 * (RES + 16))));
    put(sw(26, 0, 12'(4 * (RES + 17))));
    put(sw(27, 0, 12'(4 * (RES + 18))));
    put(priv(EBREAK));

    // the handler: an interrupt (mcause < 0) is counted and cleared; an
    // ecall is counted and skipped
    at = HANDLER;
    put(csr(CSR_RS, 0, 30, CSR_MCAUSE, 0));
    put(branch(BGE, 30, 0, 4));
    put(sw(30, 0, 12'(4 * ACK)));
    put(addi(27, 27, 1));
    put(priv(MRET));
    put(csr(CSR_RS, 0, 31, CSR_MEPC, 0));
    put(addi(31, 31, 4));
    put(csr(CSR_RW, 0, 0, CSR_MEPC, 31));
    put(addi(26, 26, 1));
    put(priv(MRET));
  end : _program

  //--- memories and the core ---
  cpu_pc_t imem_addr;
  cpu_data_t imem_rdat, dmem_wdat, dmem_rdat;
  cpu_addr_t dmem_addr;
  we_bs_t dmem_we;
  logic dmem_vld, dmem_rdy, ram_ready, load_wait, store_ok, halted, imem_rdy;
  logic irq_timer = 1'b0, irq_ext = 1'b0;
  logic [31:0] data[DATA];
  int n_ack = 0;
  logic prio = 1'b0;  // the priority case has begun: no random requests
  int n_prio = 0;  // the acks since
  logic [31:0] prio_cause[2] = '{default: '0};  // their mcause, in order

  // IMEM: synchronous read; IMEM_WAIT: one read in 4 is late, garbage
  // meanwhile. DMEM: as tb_halt.sv; a store of mcause to ACK clears that
  // request
  always @(posedge clk) begin
    logic ok;
    ok = !IMEM_WAIT || ($urandom % 4 != 0);
    imem_rdy  <= ok;
    imem_rdat <= ok ? code[imem_addr[9:2] % CODE] : $urandom;
    dmem_rdat <= data[dmem_addr[7:2]];
    ram_ready <= dmem_vld;
    load_wait <= dmem_vld & (dmem_we == NOWR) & ~ram_ready;
    store_ok  <= 1'($urandom % 2);
    if (arst_n & dmem_vld & (dmem_we == WORD) & (store_ok | ~STORE_WAIT)) begin
      data[dmem_addr[7:2]] <= dmem_wdat;
      if (dmem_addr[7:2] == ACK) begin
        if (dmem_wdat == 32'h8000_0007) irq_timer <= 1'b0;
        if (dmem_wdat == 32'h8000_000B) irq_ext <= 1'b0;
        n_ack++;
        if (prio) begin
          if (n_prio < 2) prio_cause[n_prio] <= dmem_wdat;
          n_prio++;
        end
      end
      if (dmem_addr[7:2] == PRIO) begin
        prio <= 1'b1;
        irq_timer <= 1'b1;
        irq_ext <= 1'b1;
      end
    end
  end
  assign dmem_rdy = (ram_ready & load_wait)
                  | (dmem_vld & (dmem_we != NOWR) & (store_ok | ~STORE_WAIT));

  edubos5 #(
      .PLUS_3STG    (PLUS_3STG),
      .USE_BRAMRF (USE_BRAMRF),
      .PLUS_HW_MUL   (1'b1),
      .PLUS_COUNTERS (1'b1),
      .PLUS_IRQ      (1'b1)
  ) uut (
      .clk,
      .arst_n,
      .irq_timer,
      .irq_ext,
      .imem_addr,
      .imem_half (),
      .imem_rdat,
      .imem_rdy,
      .imem_vld    (),
      .dmem_addr,
      .dmem_we,
      .dmem_strobe (),
      .dmem_wdat,
      .dmem_rdat,
      .dmem_rdy,
      .dmem_vld,
      .halt        (1'b0),
      .halted
  );

  //--- the interrupts: raised at random, each held until its ack ---
  initial begin : _irq
    @(posedge arst_n);
    repeat (20) @(posedge clk);
    irq_timer <= 1'b1;  // early: interrupts are still off, it must wait
    while (!halted) begin
      repeat (5 + $urandom % 40) @(posedge clk);
      if (!irq_timer && !irq_ext && !halted && !prio) begin
        if ($urandom % 4 == 0) irq_ext <= 1'b1;
        else irq_timer <= 1'b1;
      end
    end
  end : _irq

  //--- the run and the checks ---
  int errors = 0;

  function automatic void check(string what, logic [31:0] act, exp);
    if (act !== exp) begin
      $display("FAIL: %s: %h, expected %h", what, act, exp);
      errors++;
    end
  endfunction

  initial begin : _run
    logic [31:0] sum, mix, prod;
    data = '{default: '0};
    // 3 clocks of reset: the IMEM has read word 0 when the core starts
    #32ns arst_n = 1'b1;
    repeat (4) @(posedge clk);
    // halted is x until the reset acts at the first clock: compare with ===
    for (int c = 0; c < 200_000 && halted !== 1'b1; c++) @(posedge clk);
    if (halted !== 1'b1) begin
      $display("FAIL: no halt (ebreak) after 200000 clocks");
      errors++;
    end
    repeat (4) @(posedge clk);

    sum = 0;
    mix = 0;
    prod = 0;
    for (int i = 0; i < N_LOOP; i++) begin
      sum += i;
      mix ^= sum;
      prod += sum * i;
    end
    for (int r = 0; r < 13; r++) check($sformatf("CSR result %0d", r), data[RES+r], expect_csr[r]);
    check("mie", data[RES+13], 32'h880);
    check("loop sum", data[RES+14], sum);
    check("loop mix", data[RES+15], mix);
    check("loop products", data[RES+16], prod);
    check("ecalls", data[RES+17], 2);
    check("interrupts", data[RES+18], n_ack);
    check("instret across the ecalls", data[RES+19], 16);
    check("instret across 2 interrupts", data[RES+20], 17);
    check("priority: acks", 32'(n_prio), 2);
    check("priority: first, external", prio_cause[0], 32'h8000_000B);
    check("priority: then the timer", prio_cause[1], 32'h8000_0007);
    if (n_ack < 5) begin
      $display("FAIL: only %0d interrupts taken", n_ack);
      errors++;
    end
    $display("%s: PLUS_3STG=%0d STORE_WAIT=%0d USE_BRAMRF=%0d, %0d interrupts, %0d loop rounds",
             errors ? "FAIL" : "PASS", PLUS_3STG, STORE_WAIT, USE_BRAMRF, n_ack, N_LOOP);
    $finish;
  end : _run
endmodule : tb_rtos
