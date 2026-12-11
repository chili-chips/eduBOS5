// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 2 bench: the chip, cpu123_lab2, with a step every clock
// (STEP_CLKS = 1). It presses S1 for the reset, then lets the PC walk the
// 8-word ROM N_ROUNDS times. At each step it checks:
//   - the PC: one word (4 bytes) on; the ROM sees its bits [4:2] only, so
//     after the 8th word it reads word 0 again
//   - the instruction register: what the assembler makes of the ROM's
//     comment (the list below)
//   - the decoder: one bit, the one of the opcode (SYSTEM for an unknown)
//   - the five immediates, against the RISC-V spec's bit maps
//   - the LEDs, a clock later: LED5 the beat, LED4 ALUREG, LED3 ALUIMM,
//     LED2 LOAD, LED1 STORE, LED0 JAL; all off for SYSTEM
//
// TRACE=1: wave.csv (every clock of the first steps), for draw-wave.py.
// WAVES=1: tb_cpu123_lab2.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab2 #(
    parameter int SEED     = 1,
    parameter bit TRACE    = 1'b0,
    parameter bit WAVES    = 1'b0,
    parameter int N_ROUNDS = 3
);

  logic       clk_27;
  logic       rst_btn;
  logic [5:0] led_n;

  cpu123_lab2 #(
      .STEP_CLKS (1)
  ) dut (
      .clk_27  (clk_27),
      .rst_btn (rst_btn),
      .led_n   (led_n)
  );

  initial begin
    clk_27 = 1'b0;
    forever #18.518ns clk_27 = ~clk_27;
  end

  // the ROM, as riscv-none-elf-as assembles its comments
  localparam logic [31:0] GOLDEN[8] = '{
      32'h000000b3,  // add  x1, x0, x0
      32'h00108093,  // addi x1, x1, 1
      32'h00108093,
      32'h00108093,
      32'h00108093,
      32'h0000a103,  // lw   x2, 0(x1)
      32'h0020a023,  // sw   x2, 0(x1)
      32'h00100073   // ebreak
  };

  // for WaveCrux's RISC-V decoder: the instruction, its PC, and when
  logic        wave_valid;
  logic [31:0] wave_pc, wave_insn;
  assign wave_valid = dut.step;
  assign wave_pc    = {dut.pc - 30'd1, 2'b00};
  assign wave_insn  = dut.instr;

  int         errors = 0;
  int         steps = 0;
  int         fw;
  bit         led_due = 1'b0;
  logic [5:0] led_want;

  task automatic fail(string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %0t: %s", $time, what);
    end
  endtask

  // the decode the RISC-V spec gives: ALUREG ALUIMM BRNCH JALR JAL AUIPC
  // LUI LOAD STORE SYSTEM, a bit each
  function automatic logic [9:0] decode(logic [6:0] op);
    unique case (op)
      7'b0110011: return 10'b10_0000_0000;
      7'b0010011: return 10'b01_0000_0000;
      7'b1100011: return 10'b00_1000_0000;
      7'b1100111: return 10'b00_0100_0000;
      7'b1101111: return 10'b00_0010_0000;
      7'b0010111: return 10'b00_0001_0000;
      7'b0110111: return 10'b00_0000_1000;
      7'b0000011: return 10'b00_0000_0100;
      7'b0100011: return 10'b00_0000_0010;
      default:    return 10'b00_0000_0001;
    endcase
  endfunction

  task automatic check_step(logic [31:0] i);
    logic [31:0] want;
    if (dut.instr_decode !== decode(i[6:0])) begin
      fail($sformatf("0x%08h: decode %010b, want %010b", i, dut.instr_decode, decode(i[6:0])));
    end
    want = {{20{i[31]}}, i[31:20]};
    if (dut.imm_iload !== want) fail($sformatf("0x%08h: I imm 0x%08h", i, dut.imm_iload));
    want = {i[31:12], 12'd0};
    if (dut.imm_uload !== want) fail($sformatf("0x%08h: U imm 0x%08h", i, dut.imm_uload));
    want = {{20{i[31]}}, i[31:25], i[11:7]};
    if (dut.imm_store !== want) fail($sformatf("0x%08h: S imm 0x%08h", i, dut.imm_store));
    want = {{20{i[31]}}, i[7], i[30:25], i[11:8], 1'b0};
    if (dut.imm_brnch !== want) fail($sformatf("0x%08h: B imm 0x%08h", i, dut.imm_brnch));
    want = {{12{i[31]}}, i[19:12], i[20], i[30:21], 1'b0};
    if (dut.imm_jump !== want) fail($sformatf("0x%08h: J imm 0x%08h", i, dut.imm_jump));
  endtask

  initial begin
    int dummy;
    dummy = $urandom(SEED);
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab2.fst");
      $dumpvars(0, tb_cpu123_lab2);
    end
    if (TRACE) begin
      fw = $fopen("wave.csv", "w");
      $fwrite(fw, "clock,pc,instr,ALUREG,ALUIMM,LOAD,STORE,SYSTEM,imm_iload,imm_store\n");
    end

    rst_btn = 1'b1;  // S1 pressed through the PLL's lock (1 us in the model)
    #2us;
    @(posedge dut.clk);
    rst_btn = 1'b0;

    wait (steps == 8 * N_ROUNDS + 1);
    repeat (4) @(posedge dut.clk);

    $display("lab 2: %0d instructions decoded, %0d rounds of the ROM", steps - 1, N_ROUNDS);
    if (TRACE) begin
      $fclose(fw);
    end
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  end

  int clock = 0;

  // at step k the instruction register holds the ROM's word k - 1 (the
  // reset's NOP at step 0), and the PC points at word k
  always @(posedge dut.clk) begin
    if (!rst_btn && dut.srst_n && !dut.srst) begin
      clock++;
      if (TRACE && steps < 12) begin
        $fwrite(fw, "%0d,%0h,%08h,%0d,%0d,%0d,%0d,%0d,%0h,%0h\n", clock, {dut.pc, 2'b00},
                dut.instr, dut.instr_decode.ALUREG, dut.instr_decode.ALUIMM, dut.instr_decode.LOAD,
                dut.instr_decode.STORE, dut.instr_decode.SYSTEM, dut.imm_iload, dut.imm_store);
      end

      if (led_due && (led_n !== ~led_want)) begin
        fail($sformatf("LEDs %06b, want %06b", ~led_n, led_want));
      end
      led_due = 1'b0;

      if (dut.step && steps <= 8 * N_ROUNDS) begin
        if ({dut.pc, 2'b00} !== 32'(steps * 4)) begin
          fail($sformatf("PC 0x%08h, want 0x%08h", {dut.pc, 2'b00}, steps * 4));
        end
        if (steps > 0) begin
          if (dut.instr !== GOLDEN[(steps-1)%8]) begin
            fail($sformatf("instruction 0x%08h, want 0x%08h", dut.instr, GOLDEN[(steps-1)%8]));
          end
          check_step(dut.instr);
          led_want = '0;
          if (dut.instr[6:0] != 7'b1110011) begin
            led_want = {
              dut.beat,
              decode(dut.instr[6:0])[9],
              decode(dut.instr[6:0])[8],
              decode(dut.instr[6:0])[2],
              decode(dut.instr[6:0])[1],
              decode(dut.instr[6:0])[5]
            };
          end
          led_due = 1'b1;
        end
        steps++;
      end
    end
  end

  initial begin
    #5ms;
    $display("FAIL: time out, %0d steps", steps);
    $finish;
  end

endmodule : tb_cpu123_lab2

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 2: the instruction decoder
// -----------------------------------------------------------------------------
