// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 15 bench: riscv-tests on the lab's chip, cpu123_lab15, as lab
// 10 runs them on lab 9's: one test after the other, in one simulation. S1
// pressed, the test's image (output/tests/NAME.hex, from run-sim.sh)
// written into the chip's memory, S1 let go; the test ends with a word to
// TOHOST (0x8000_0008): 1 passed, else TESTNUM * 2 + 1, the case that
// failed.
// The tests: lab 10's rv32ui (RV32I, its environment: no CSRs), and the
// rv32mi tests that apply to this CPU (lab 13's 2.sim/riscv-tests: CSRs,
// traps, with an environment that has them). S2 is never pressed.
//
// Each test runs in step with the reference (0.common/rv32i_ref_pkg.sv,
// machine mode on, its memory loaded with the same image): every
// instruction's PC, word, register write and next PC, whether it traps,
// and a trap's mcause and mtval; and the bytes of every store.
//
// tests.txt: one test a line, its name and its words. WAVES=1:
// tb_cpu123_lab15_tests.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab15_tests
  import rv32i_ref_pkg::*;
#(
    parameter int SEED      = 1,
    parameter bit WAVES     = 1'b0,
    parameter int MAX_INSTR = 20_000  // a test that runs longer has hung
);

  localparam logic [31:0] TOHOST = 32'h8000_0008;
  localparam int WORDS = 2048;  // the chip's memory: 8 KB

  logic       clk_27;
  logic       rst_btn;
  logic [5:0] led_n;
  logic       uart_tx;

  cpu123_lab15 #(
      .TICK_CLKS (2),
      .UART_CLKS (4)
  ) dut (
      .clk_27  (clk_27),
      .rst_btn (rst_btn),
      .irq_btn (1'b0),  // S2 never pressed: no interrupts
      .led_n   (led_n),
      .uart_tx (uart_tx)
  );

  initial begin
    clk_27 = 1'b0;
    forever #18.518ns clk_27 = ~clk_27;
  end

  // for WaveCrux's RISC-V decoder: the instruction, its PC, and when
  logic        wave_valid;
  logic [31:0] wave_pc, wave_insn;
  assign wave_valid = dut.u_core.retire | dut.u_core.trap;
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

  rv32i_ref    ref_cpu;
  logic [31:0] img[WORDS];
  bit          running = 1'b0;  // a test runs: check its instructions
  bit          done;  // it wrote TOHOST
  logic [31:0] result;
  int          errors = 0;
  int          commits, total = 0, traps = 0;
  bit          st_due = 1'b0;
  logic [31:0] st_addr;
  string       name;

  task automatic fail(string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %0t: %s: %s", $time, name, what);
    end
  endtask

  initial begin
    int    fl, words, n_tests, n_pass, dummy;
    string failed;
    dummy = $urandom(SEED);
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab15_tests.fst");
      $dumpvars(0, tb_cpu123_lab15_tests);
    end
    fl = $fopen("tests.txt", "r");
    if (fl == 0) begin
      $display("FAIL: no tests.txt");
      $finish;
    end

    rst_btn <= 1'b1;  // S1 pressed through the PLL's lock (1 us in the model)
    #2us;
    n_tests = 0;
    n_pass  = 0;
    failed  = "";
    while ($fscanf(fl, "%s %d", name, words) == 2) begin
      // S1 pressed: the CPU stops; then the test into the memory
      rst_btn <= 1'b1;
      repeat (4) @(posedge dut.clk);
      for (int w = 0; w < WORDS; w++) begin
        img[w] = '0;
      end
      $readmemh({"tests/", name, ".hex"}, img);
      ref_cpu         = new();
      ref_cpu.mem_on  = 1'b1;
      ref_cpu.priv_on = 1'b1;
      ref_cpu.mie_mask = 32'h0000_0880;  // mie, mip: the external and timer bits
      @(negedge dut.clk);  // away from the read ports' edge
      for (int w = 0; w < WORDS; w++) begin
        dut.u_mem.g_lane[0].mem[w] = img[w][7:0];
        dut.u_mem.g_lane[1].mem[w] = img[w][15:8];
        dut.u_mem.g_lane[2].mem[w] = img[w][23:16];
        dut.u_mem.g_lane[3].mem[w] = img[w][31:24];
        if (w < words) begin
          ref_cpu.mem_w(32'(4 * w), img[w]);
        end
      end

      // S1 let go: the test runs
      commits = 0;
      done    = 1'b0;
      @(posedge dut.clk);
      rst_btn <= 1'b0;
      running <= 1'b1;
      wait (done || (commits >= MAX_INSTR));
      running <= 1'b0;
      total += commits;
      n_tests++;
      if (!done) begin
        fail($sformatf("no end after %0d instructions", commits));
        failed = {failed, " ", name};
      end
      else if (result == 32'd1) begin
        n_pass++;
      end
      else begin
        fail($sformatf("the test reports case %0d failed (TOHOST 0x%08h)", result >> 1, result));
        failed = {failed, " ", name};
      end
      if ((ref_cpu.bad_reads != 0) || (ref_cpu.bad_loads != 0)) begin
        fail($sformatf("it read %0d register(s) and %0d memory byte(s) never written",
                       ref_cpu.bad_reads, ref_cpu.bad_loads));
      end
    end
    $fclose(fl);

    $display("lab 15: %0d riscv-tests on lab 15's CPU, %0d passed; %0d instructions checked,",
             n_tests, n_pass, total);
    $display("  %0d of them traps", traps);
    if (failed != "") begin
      $display("  failed:%s", failed);
    end
    if ((errors == 0) && (n_tests > 0)) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  end

  always @(posedge dut.clk) begin
    if (running && dut.srst_n) begin
      // the store of the clock before: its bytes, and the ones around them
      if (st_due) begin
        for (int i = -1; i <= 4; i++) begin
          if (!ref_cpu.mem.exists(st_addr + i)) begin
            continue;  // never written, not in the image: unknown
          end
          if (dut_byte(st_addr + i) !== ref_cpu.mem_b(st_addr + i)) begin
            fail($sformatf("after the store at 0x%08h: byte 0x%08h = 0x%02h, want 0x%02h",
                           st_addr, st_addr + i, dut_byte(st_addr + i),
                           ref_cpu.mem_b(st_addr + i)));
          end
        end
      end
      st_due = 1'b0;

      if ((dut.u_core.retire || dut.u_core.trap) && !done) begin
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
        ref_cpu.io_rdata = dut.dmem_rdat;  // used only by an I/O load
        ref_cpu.exec(insn);
        if (dut.u_core.trap !== ref_cpu.trap) begin
          fail($sformatf("0x%08h at 0x%08h: trap %b, want %b", insn, pc, dut.u_core.trap,
                         ref_cpu.trap));
        end
        else if (ref_cpu.trap) begin
          traps++;
          if ((32'(dut.u_core.cause) !== ref_cpu.mcause)
              || (dut.u_core.tval !== ref_cpu.mtval)) begin
            fail($sformatf("0x%08h at 0x%08h: mcause %0d mtval 0x%08h, want %0d 0x%08h", insn,
                           pc, dut.u_core.cause, dut.u_core.tval, ref_cpu.mcause,
                           ref_cpu.mtval));
          end
        end
        if (dut.u_core.rf_we !== ref_cpu.we) begin
          fail($sformatf("0x%08h at 0x%08h: rf_we %b, want %b", insn, pc, dut.u_core.rf_we,
                         ref_cpu.we));
        end
        else if (ref_cpu.we && (dut.u_core.rf_wdat !== ref_cpu.wdata)) begin
          fail($sformatf("0x%08h at 0x%08h: x%0d <= 0x%08h, want 0x%08h", insn, pc, ref_cpu.rd,
                         dut.u_core.rf_wdat, ref_cpu.wdata));
        end
        // (a trap: mtvec, in the next clock)
        if (!ref_cpu.trap && ({dut.u_core.next_pc, 2'b00} !== ref_cpu.next_pc)) begin
          fail($sformatf("0x%08h at 0x%08h: next PC 0x%08h, want 0x%08h", insn, pc,
                         {dut.u_core.next_pc, 2'b00}, ref_cpu.next_pc));
        end
        if (ref_cpu.st && ref_cpu.io) begin
          if (ref_cpu.addr == TOHOST) begin
            result = ref_cpu.st_data;
            done   = 1'b1;
          end
          else begin
            fail($sformatf("a store to I/O 0x%08h", ref_cpu.addr));
          end
        end
        else if (ref_cpu.st) begin
          st_addr = ref_cpu.addr;
          st_due  = 1'b1;
        end
        commits++;
      end
    end
  end

  initial begin
    #500ms;
    $display("FAIL: time out");
    $finish;
  end

endmodule : tb_cpu123_lab15_tests

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 15: riscv-tests
// -----------------------------------------------------------------------------
