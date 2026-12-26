// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 4 bench: the chip, cpu123_lab4, with a CPU step every clock
// (STEP_CLKS = 1). It presses S1 for the reset, then lets the CPU run.
//
// It checks every instruction against the RV32I reference
// (0.common/rv32i_ref_pkg.sv), in the clock where the CPU executes it
// (EXECUTE): the PC and the register write (rd and the value, or none).
// It also checks the LEDs, a clock later: LED5 ALUREG, LED4 ALUIMM,
// LED3..LED0 the result of an ALU instruction; all off for SYSTEM and for
// the illegal 0s past the program. 300 instructions: the program, then
// the 0s, then the program again. At the end, the registers must hold what
// prog.S says.
//
// TRACE=1: wave.csv (every clock of the first instructions) and
// commits.csv (every instruction), for draw-wave.py.
// WAVES=1: tb_cpu123_lab4.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab4
  import rv32i_ref_pkg::*;
#(
    parameter int SEED    = 1,
    parameter bit TRACE   = 1'b0,
    parameter bit WAVES   = 1'b0,
    parameter int N_INSTR = 300   // instructions to check
);

  logic       clk_27;
  logic       rst_btn;
  logic [5:0] led_n;

  cpu123_lab4 #(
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

  // for WaveCrux's RISC-V decoder: the instruction, its PC, and when
  logic        wave_valid;
  logic [31:0] wave_pc, wave_insn;
  assign wave_valid = dut.step & (dut.state == 2'd2);  // illegal 0s too
  assign wave_pc    = {dut.pc, 2'b00};
  assign wave_insn  = dut.instr;

  // the registers x1.. at the end, as prog.S says
  localparam int NREGS = 19;
  localparam logic [31:0] WANT[1:NREGS] = '{
      32'h2, 32'h1, 32'hffffffff, 32'h1, 32'h2, 32'h2, 32'h0, 32'h1, 32'h1, 32'h0,
      32'h3, 32'h2, 32'h1, 32'h1, 32'h80000000, 32'h08000000, 32'hf8000000, 32'hffffffff,
      32'h3fffffff
  };

  rv32i_ref ref_cpu;
  int       errors = 0;
  int       commits = 0;
  int       fw, fc;
  bit       led_due = 1'b0;
  logic [5:0] led_want;

  task automatic fail(string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %0t: %s", $time, what);
    end
  endtask

  initial begin
    int dummy;
    dummy   = $urandom(SEED);
    ref_cpu = new();
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab4.fst");
      $dumpvars(0, tb_cpu123_lab4);
    end
    if (TRACE) begin
      fw = $fopen("wave.csv", "w");
      $fwrite(fw, "clock,state,pc,instr,rs1,rs2,alu_out,rf_we,rd\n");
      fc = $fopen("commits.csv", "w");
      $fwrite(fc, "n,pc,instr,rd,wdata,next_pc\n");
    end

    rst_btn <= 1'b1;  // S1 pressed through the PLL's lock (1 us in the model)
    #2us;
    @(posedge dut.clk);
    rst_btn <= 1'b0;

    wait (commits == N_INSTR);
    repeat (4) @(posedge dut.clk);

    // the registers, as prog.S says: in the reference and in the CPU
    for (int r = 1; r <= NREGS; r++) begin
      if (ref_cpu.x[r] !== WANT[r]) begin
        fail($sformatf("reference x%0d = 0x%08h, prog.S says 0x%08h", r, ref_cpu.x[r], WANT[r]));
      end
      if (dut.rf[r] !== WANT[r]) begin
        fail($sformatf("x%0d = 0x%08h, want 0x%08h", r, dut.rf[r], WANT[r]));
      end
    end
    if (ref_cpu.bad_reads != 0) begin
      fail($sformatf("the program read %0d register(s) before writing them", ref_cpu.bad_reads));
    end

    $display("lab 4: %0d instructions checked", commits);
    if (TRACE) begin
      $fclose(fw);
      $fclose(fc);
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
    if (!rst_btn && dut.srst_n) begin
      clock++;
      if (TRACE && commits < 24) begin
        $fwrite(fw, "%0d,%0d,%0h,%08h,%0h,%0h,%0h,%0d,%0d\n", clock, dut.state,
                {dut.pc, 2'b00}, dut.instr, dut.rs1, dut.rs2, dut.alu_out, dut.rf_we,
                dut.instr[11:7]);
      end

      // the LEDs show the instruction of the clock before
      if (led_due && (led_n !== ~led_want)) begin
        fail($sformatf("LEDs %06b, want %06b", ~led_n, led_want));
      end
      led_due = 1'b0;

      if (dut.step && dut.state == 2'd2 && commits < N_INSTR) begin
        logic [31:0] insn;
        insn = dut.instr;
        if ({dut.pc, 2'b00} !== ref_cpu.pc) begin
          fail($sformatf("PC 0x%08h, want 0x%08h", {dut.pc, 2'b00}, ref_cpu.pc));
        end
        ref_cpu.exec(insn);
        if (dut.rf_we !== ref_cpu.we) begin
          fail($sformatf("0x%08h at 0x%08h: rf_we %b, want %b", insn, {dut.pc, 2'b00},
                         dut.rf_we, ref_cpu.we));
        end
        else if (ref_cpu.we && (dut.rf_wdat !== ref_cpu.wdata)) begin
          fail($sformatf("0x%08h at 0x%08h: x%0d <= 0x%08h, want 0x%08h", insn,
                         {dut.pc, 2'b00}, ref_cpu.rd, dut.rf_wdat, ref_cpu.wdata));
        end

        // what the LEDs must show next clock
        led_want = '0;
        if ((insn[6:0] == 7'b0110011) || (insn[6:0] == 7'b0010011)) begin
          led_want[5] = (insn[6:0] == 7'b0110011);
          led_want[4] = (insn[6:0] == 7'b0010011);
          led_want[3:0] = ref_cpu.wdata[3:0];
        end
        led_due = 1'b1;

        if (TRACE) begin
          $fwrite(fc, "%0d,%0h,%08h,%0d,%0h,%0h\n", commits, {dut.pc, 2'b00}, insn,
                  ref_cpu.we ? ref_cpu.rd : 0, ref_cpu.wdata, ref_cpu.next_pc);
        end
        commits++;
      end
    end
  end

  initial begin
    #5ms;
    $display("FAIL: time out, %0d instructions", commits);
    $finish;
  end

endmodule : tb_cpu123_lab4

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 4: the ALU
// -----------------------------------------------------------------------------
