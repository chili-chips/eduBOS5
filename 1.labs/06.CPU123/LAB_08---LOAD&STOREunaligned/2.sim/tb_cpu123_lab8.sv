// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 8 bench: the chip, cpu123_lab8, with a CPU step every clock
// (STEP_CLKS = 1). It presses S1 for the reset, then lets the CPU run.
//
// It checks every instruction against the RV32I reference
// (0.common/rv32i_ref_pkg.sv, with its memory on, loaded with prog_pkg),
// in the clock where the core ends it (retire): the PC, the instruction
// (the memory's word there), the register write (rd and the value, or
// none; a load's data) and the next PC. After each store, the bytes it
// wrote must be in the memory, as the reference has them, and the bytes
// around them unchanged. It also checks the LEDs, a clock after retire:
// LED5 LOAD, LED4 STORE, LED3 two accesses, LED2..LED0 what goes to rd.
// At the end: the registers as prog.S says, the data as the reference has
// them, and every kind of load and store done, aligned and across words.
//
// TRACE=1: wave.csv (every clock of the first instructions) and
// commits.csv (every instruction), for draw-wave.py.
// WAVES=1: tb_cpu123_lab8.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab8
  import rv32i_ref_pkg::*;
  import prog_pkg::*;
#(
    parameter int SEED    = 1,
    parameter bit TRACE   = 1'b0,
    parameter bit WAVES   = 1'b0,
    parameter int N_INSTR = 80   // instructions to check: 3 passes and more
);

  logic       clk_27;
  logic       rst_btn;
  logic [5:0] led_n;

  cpu123_lab8 #(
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
  assign wave_valid = dut.u_core.retire;
  assign wave_pc    = {dut.u_core.pc, 2'b00};
  assign wave_insn  = dut.u_core.instr;

  // a byte of the chip's memory
  function automatic logic [7:0] dut_byte(logic [31:0] a);
    case (a[1:0])
      2'd0:    return dut.u_mem.g_lane[0].mem[a[12:2]];
      2'd1:    return dut.u_mem.g_lane[1].mem[a[12:2]];
      2'd2:    return dut.u_mem.g_lane[2].mem[a[12:2]];
      default: return dut.u_mem.g_lane[3].mem[a[12:2]];
    endcase
  endfunction

  // the access crosses into the next word
  function automatic bit crosses(logic [31:0] a, int size);
    return (int'(a[1:0]) + size) > 4;
  endfunction

  // the registers at the end, as prog.S says (x10: data, from the reference)
  localparam int NREGS = 16;
  localparam logic [31:0] WANT[1:NREGS] = '{
      32'h05e7270c, 32'h0000000c, 32'h00000027, 32'hffffffe7, 32'h000000e7, 32'h000005e7,
      32'h0000270c, 32'h270c0ca4, 32'h05e7270c, 32'h0, 32'h0000270c, 32'he7270ca8,
      32'h0caead05, 32'hb3b2b127, 32'hffffa405, 32'h0000a405
  };

  rv32i_ref ref_cpu;
  int       errors = 0;
  int       commits = 0;
  int       fw, fc;
  bit       led_due = 1'b0, st_due = 1'b0;
  logic [5:0]  led_want;
  logic [31:0] st_addr, data_at;
  int          n_ld[8], n_st[8], n_two_ld, n_two_st;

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
    ref_cpu.mem_on = 1'b1;
    for (int w = 0; w < PROG_WORDS; w++) begin
      ref_cpu.mem_w(32'(4 * w), PROG[w]);
    end
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab8.fst");
      $dumpvars(0, tb_cpu123_lab8);
    end
    if (TRACE) begin
      fw = $fopen("wave.csv", "w");
      $fwrite(fw, "clock,state,pc,instr,ls_addr,dmem_addr,dmem_we,dmem_wdat,dmem_rdat,rf_we,rd,");
      $fwrite(fw, "rf_wdat\n");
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
      if (r == 10) begin
        continue;
      end
      if (ref_cpu.x[r] !== WANT[r]) begin
        fail($sformatf("reference x%0d = 0x%08h, prog.S says 0x%08h", r, ref_cpu.x[r], WANT[r]));
      end
      if (dut.u_core.rf[r] !== WANT[r]) begin
        fail($sformatf("x%0d = 0x%08h, want 0x%08h", r, dut.u_core.rf[r], WANT[r]));
      end
    end
    // the data, all 20 bytes
    data_at = ref_cpu.x[10];
    for (int i = 0; i < 20; i++) begin
      if (dut_byte(data_at + i) !== ref_cpu.mem_b(data_at + i)) begin
        fail($sformatf("data + %0d = 0x%02h, want 0x%02h", i, dut_byte(data_at + i),
                       ref_cpu.mem_b(data_at + i)));
      end
    end
    foreach (n_ld[f]) begin
      if ((f inside {0, 1, 2, 4, 5}) && (n_ld[f] == 0)) begin
        fail($sformatf("no load with funct3 %0d", f));
      end
      if ((f inside {0, 1, 2}) && (n_st[f] == 0)) begin
        fail($sformatf("no store with funct3 %0d", f));
      end
    end
    if ((n_two_ld == 0) || (n_two_st == 0)) begin
      fail("no load or no store across two words");
    end
    if ((ref_cpu.bad_reads != 0) || (ref_cpu.bad_loads != 0)) begin
      fail($sformatf("the program read %0d register(s) and %0d memory byte(s) never written",
                     ref_cpu.bad_reads, ref_cpu.bad_loads));
    end

    $display("lab 8: %0d instructions checked; loads LB %0d LH %0d LW %0d LBU %0d LHU %0d,",
             commits, n_ld[0], n_ld[1], n_ld[2], n_ld[4], n_ld[5]);
    $display("  stores SB %0d SH %0d SW %0d; across two words: %0d loads, %0d stores",
             n_st[0], n_st[1], n_st[2], n_two_ld, n_two_st);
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
      if (TRACE && commits < 30) begin
        $fwrite(fw, "%0d,%0d,%0h,%08h,%0h,%0h,%04b,%08h,%08h,%0d,%0d,%0h\n", clock,
                dut.u_core.state, {dut.u_core.pc, 2'b00}, dut.u_core.instr, dut.u_core.ls_addr,
                {dut.dmem_addr, 2'b00}, dut.dmem_we, dut.dmem_wdat, dut.dmem_rdat,
                dut.u_core.rf_we, dut.u_core.instr[11:7], dut.u_core.rf_wdat);
      end

      // the LEDs show the instruction that ended the clock before
      if (led_due && (led_n !== ~led_want)) begin
        fail($sformatf("LEDs %06b, want %06b", ~led_n, led_want));
      end
      led_due = 1'b0;

      // the store of the clock before: its bytes, and the ones around them
      if (st_due) begin
        for (int i = -1; i <= 4; i++) begin
          if (!ref_cpu.mem.exists(st_addr + i)) begin
            continue;  // never written, not in the program: unknown
          end
          if (dut_byte(st_addr + i) !== ref_cpu.mem_b(st_addr + i)) begin
            fail($sformatf("after the store at 0x%08h: byte 0x%08h = 0x%02h, want 0x%02h",
                           st_addr, st_addr + i, dut_byte(st_addr + i),
                           ref_cpu.mem_b(st_addr + i)));
          end
        end
      end
      st_due = 1'b0;

      if (dut.u_core.retire && commits < N_INSTR) begin
        logic [31:0] insn, pc;
        insn = dut.u_core.instr;
        pc   = {dut.u_core.pc, 2'b00};
        if (pc !== ref_cpu.pc) begin
          fail($sformatf("PC 0x%08h, want 0x%08h", pc, ref_cpu.pc));
        end
        if (insn !== {ref_cpu.mem_b(pc + 3), ref_cpu.mem_b(pc + 2), ref_cpu.mem_b(pc + 1),
                      ref_cpu.mem_b(pc)}) begin
          fail($sformatf("at 0x%08h: instruction 0x%08h, not the memory's", pc, insn));
        end
        ref_cpu.exec(insn);
        if (dut.u_core.rf_we !== ref_cpu.we) begin
          fail($sformatf("0x%08h at 0x%08h: rf_we %b, want %b", insn, pc, dut.u_core.rf_we,
                         ref_cpu.we));
        end
        else if (ref_cpu.we && (dut.u_core.rf_wdat !== ref_cpu.wdata)) begin
          fail($sformatf("0x%08h at 0x%08h: x%0d <= 0x%08h, want 0x%08h", insn, pc, ref_cpu.rd,
                         dut.u_core.rf_wdat, ref_cpu.wdata));
        end
        if ({dut.u_core.next_pc, 2'b00} !== ref_cpu.next_pc) begin
          fail($sformatf("0x%08h at 0x%08h: next PC 0x%08h, want 0x%08h", insn, pc,
                         {dut.u_core.next_pc, 2'b00}, ref_cpu.next_pc));
        end
        if (ref_cpu.ld) begin
          n_ld[insn[14:12]]++;
          n_two_ld += int'(crosses(ref_cpu.addr, ref_cpu.size));
        end
        if (ref_cpu.st) begin
          n_st[insn[14:12]]++;
          n_two_st += int'(crosses(ref_cpu.addr, ref_cpu.size));
          st_addr = ref_cpu.addr;
          st_due  = 1'b1;
        end

        // what the LEDs must show next clock
        led_want = '0;
        if (insn[6:0] != 7'b1110011) begin
          led_want[5] = ref_cpu.ld;
          led_want[4] = ref_cpu.st;
          led_want[3] = (ref_cpu.ld || ref_cpu.st) && crosses(ref_cpu.addr, ref_cpu.size);
          if (ref_cpu.we) begin
            led_want[2:0] = ref_cpu.wdata[2:0];
          end
        end
        led_due = 1'b1;

        if (TRACE) begin
          $fwrite(fc, "%0d,%0h,%08h,%0d,%0h,%0h\n", commits, pc, insn,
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

endmodule : tb_cpu123_lab8

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 8: loads and stores
// -----------------------------------------------------------------------------
