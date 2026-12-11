// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 3 bench: the chip, cpu123_lab3, with a CPU step every clock
// (STEP_CLKS = 1). It presses S1 for the reset, then lets the CPU run
// through its 8-instruction ROM N_ROUNDS times. It checks:
//   - the FSM: FETCH_INSTR, FETCH_REGS, EXECUTE, again and again, a step
//     each; the PC moves on by 4 in EXECUTE only (the ROM sees bits [4:2])
//   - each instruction fetched is what the assembler makes of the ROM's
//     comment (the list below)
//   - the write port: EXECUTE, an instruction with an rd, rd not x0
//   - the read ports: x0 reads 0; a register written before reads 0 too
//     (the write port writes 0 until lab 4)
//   - the LEDs, a clock later: LED5 EXECUTE, LED4 ALUREG, LED3 ALUIMM,
//     LED2 LOAD, LED1 STORE, LED0 JAL; all off for SYSTEM
//
// TRACE=1: wave.csv (every clock of the first instructions), for
// draw-wave.py. WAVES=1: tb_cpu123_lab3.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab3 #(
    parameter int SEED     = 1,
    parameter bit TRACE    = 1'b0,
    parameter bit WAVES    = 1'b0,
    parameter int N_ROUNDS = 3
);

  logic       clk_27;
  logic       rst_btn;
  logic [5:0] led_n;

  cpu123_lab3 #(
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
  assign wave_valid = dut.step & (dut.state == 2'd2);
  assign wave_pc    = {dut.pc, 2'b00};
  assign wave_insn  = dut.instr;

  int         errors = 0;
  int         executed = 0;
  int         fw;
  bit         written[32];
  logic [1:0] want_state = 2'd0;
  bit         led_due = 1'b0;
  logic [5:0] led_want;

  task automatic fail(string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %0t: %s", $time, what);
    end
  endtask

  initial begin
    int dummy;
    dummy = $urandom(SEED);
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab3.fst");
      $dumpvars(0, tb_cpu123_lab3);
    end
    if (TRACE) begin
      fw = $fopen("wave.csv", "w");
      $fwrite(fw, "clock,state,pc,instr,rs1,rs2,rf_we,rd\n");
    end

    rst_btn = 1'b1;  // S1 pressed through the PLL's lock (1 us in the model)
    #2us;
    @(posedge dut.clk);
    rst_btn = 1'b0;

    wait (executed == 8 * N_ROUNDS);
    repeat (4) @(posedge dut.clk);

    $display("lab 3: %0d instructions, %0d rounds of the ROM", executed, N_ROUNDS);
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

  always @(posedge dut.clk) begin
    if (!rst_btn && dut.srst_n && !dut.srst) begin
      clock++;
      if (TRACE && executed < 12) begin
        $fwrite(fw, "%0d,%0d,%0h,%08h,%0h,%0h,%0d,%0d\n", clock, dut.state, {dut.pc, 2'b00},
                dut.instr, dut.rs1, dut.rs2, dut.rf_we, dut.instr[11:7]);
      end

      if (led_due && (led_n !== ~led_want)) begin
        fail($sformatf("LEDs %06b, want %06b", ~led_n, led_want));
      end
      led_due = 1'b0;

      if (dut.step) begin
        if (dut.state !== want_state) begin
          fail($sformatf("state %0d, want %0d", dut.state, want_state));
        end
        want_state = (want_state == 2'd2) ? 2'd0 : want_state + 2'd1;

        if (dut.state == 2'd2 && executed < 8 * N_ROUNDS) begin
          logic [31:0] insn;
          logic [ 6:0] op;
          bit          has_rd;
          insn   = dut.instr;
          op     = insn[6:0];
          has_rd = (op != 7'b1100011) && (op != 7'b0100011) && (op != 7'b1110011);
          if ({dut.pc, 2'b00} !== 32'(executed * 4)) begin
            fail($sformatf("PC 0x%08h, want 0x%08h", {dut.pc, 2'b00}, executed * 4));
          end
          if (insn !== GOLDEN[executed%8]) begin
            fail($sformatf("instruction 0x%08h at 0x%02h, want 0x%08h", insn, (executed % 8) * 4,
                           GOLDEN[executed%8]));
          end
          if (dut.rf_we !== (has_rd && insn[11:7] != 5'd0)) begin
            fail($sformatf("0x%08h: rf_we %b", insn, dut.rf_we));
          end
          if ((insn[19:15] == 5'd0 || written[insn[19:15]]) && dut.rs1 !== '0) begin
            fail($sformatf("0x%08h: rs1 (x%0d) = 0x%08h, want 0", insn, insn[19:15], dut.rs1));
          end
          if ((op == 7'b0110011 || op == 7'b0100011) && (insn[24:20] == 5'd0
              || written[insn[24:20]]) && dut.rs2 !== '0) begin
            fail($sformatf("0x%08h: rs2 (x%0d) = 0x%08h, want 0", insn, insn[24:20], dut.rs2));
          end
          if (dut.rf_we) begin
            written[insn[11:7]] = 1'b1;
          end

          led_want = '0;
          if (op != 7'b1110011) begin
            led_want = {
              1'b1, op == 7'b0110011, op == 7'b0010011, op == 7'b0000011, op == 7'b0100011,
              op == 7'b1101111
            };
          end
          led_due = 1'b1;
          executed++;
        end
      end
    end
  end

  initial begin
    #5ms;
    $display("FAIL: time out, %0d instructions", executed);
    $finish;
  end

endmodule : tb_cpu123_lab3

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 3: register file and pipeline
// -----------------------------------------------------------------------------
