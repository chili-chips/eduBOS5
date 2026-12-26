// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 13 bench: the chip, cpu123_lab13, running the C program
// (1.gowin/sw/main.c), which makes five kinds of trap on purpose and
// reports each one on the console. The tick every TICK_CLKS = 2 clocks,
// the UART at UART_CLKS = 4 clocks a bit: the same program, faster.
//
// It checks every instruction against the reference (0.common/
// rv32i_ref_pkg.sv, machine mode on, its memory loaded with prog_pkg), in
// the clock where the core ends it: the PC, the instruction, the register
// write and the next PC; and whether it trapped. A trap must be one the
// reference takes too, with the same mcause, mepc and mtval, and go to
// mtvec. After each store to memory, its bytes, as the reference has them.
//
// The console: the bench reads the UART line (8N1) and compares every
// character with the text the program must print, made here from the
// traps the reference took: the banner, a line for each trap (a system
// call prints its character instead), the count, "end". The LEDs must end
// at the number of traps; the program must have taken each of the five
// kinds.
//
// TRACE=1: wave.csv (every clock, around the first trap), for
// draw-wave.py. WAVES=1: tb_cpu123_lab13.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab13
  import rv32i_ref_pkg::*;
  import prog_pkg::*;
#(
    parameter int SEED      = 1,
    parameter bit TRACE     = 1'b0,
    parameter bit WAVES     = 1'b0,
    parameter int TICK_CLKS = 2,
    parameter int UART_CLKS = 4
);

  logic       clk_27;
  logic       rst_btn;
  logic [5:0] led_n;
  logic       uart_tx;

  cpu123_lab13 #(
      .TICK_CLKS (TICK_CLKS),
      .UART_CLKS (UART_CLKS)
  ) dut (
      .clk_27  (clk_27),
      .rst_btn (rst_btn),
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

  function automatic string hex8(logic [31:0] v);
    return $sformatf("0x%08h", v);
  endfunction

  function automatic string cause_name(logic [31:0] c);
    case (c)
      32'd0:   return "misaligned jump";
      32'd2:   return "illegal instruction";
      32'd3:   return "ebreak";
      32'd11:  return "ecall";
      default: return "other";
    endcase
  endfunction

  rv32i_ref ref_cpu;
  int       errors = 0;
  int       commits = 0;
  int       n_traps = 0;
  int       n_cause[16];
  string    want = "\015\nCPU123 lab 13: traps\015\n";  // what the console must show
  string    got = "";  // what it showed
  bit       got_end = 1'b0;  // it showed "end"
  bit       st_due = 1'b0;
  logic [31:0] st_addr;
  int       fw;
  int       clock = 0;

  task automatic fail(string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %0t: %s", $time, what);
    end
  endtask

  // the console: 8N1, UART_CLKS clocks a bit; each character into got.
  // From the end of the reset on, with the line idle
  initial begin
    logic [7:0] c;
    wait (dut.srst_n === 1'b0);
    forever begin
      wait ((dut.srst_n === 1'b1) && (uart_tx === 1'b1));
      @(negedge uart_tx);  // the start bit
      repeat (UART_CLKS / 2) @(posedge dut.clk);
      if (uart_tx !== 1'b0) begin  // a false start: no character
        fail("UART: a start bit shorter than half a bit");
        continue;
      end
      for (int i = 0; i < 8; i++) begin
        repeat (UART_CLKS) @(posedge dut.clk);
        c[i] = uart_tx;
      end
      repeat (UART_CLKS) @(posedge dut.clk);
      if (uart_tx !== 1'b1) begin
        fail("UART: no stop bit");
      end
      got = {got, string'(c)};
      if ((got.len() >= 5) && (got.substr(got.len() - 5, got.len() - 1) == "end\015\n")) begin
        got_end = 1'b1;
      end
    end
  end

  initial begin
    int dummy;
    dummy   = $urandom(SEED);
    ref_cpu = new();
    ref_cpu.mem_on  = 1'b1;
    ref_cpu.priv_on = 1'b1;
    foreach (n_cause[i]) begin
      n_cause[i] = 0;
    end
    for (int w = 0; w < PROG_WORDS; w++) begin
      ref_cpu.mem_w(32'(4 * w), PROG[w]);
    end
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab13.fst");
      $dumpvars(0, tb_cpu123_lab13);
    end
    if (TRACE) begin
      fw = $fopen("wave.csv", "w");
      $fwrite(fw, "clock,state,pc,instr,retire,trap,rf_we,rd,rf_wdat,next_pc,mepc,mcause,");
      $fwrite(fw, "mtval,mie\n");
    end

    rst_btn <= 1'b1;  // S1 pressed through the PLL's lock (1 us in the model)
    #2us;
    @(posedge dut.clk);
    rst_btn <= 1'b0;

    // to the end of the program's report
    wait (got_end);
    repeat (8) @(posedge dut.clk);

    want = {want, "traps: ", hex8(n_traps), "\015\nend\015\n"};
    if (got != want) begin
      fail("the console is not what the program must print");
      $display("--- want:\n%s--- got:\n%s---", want, got);
    end
    if (~led_n !== 6'(n_traps)) begin
      fail($sformatf("LEDs %06b, want the trap count %0d", ~led_n, n_traps));
    end
    if ((n_cause[0] != 1) || (n_cause[2] != 2) || (n_cause[3] != 1) || (n_cause[11] != 4)) begin
      fail($sformatf("traps: %0d misaligned, %0d illegal, %0d ebreak, %0d ecall; want 1 2 1 4",
                     n_cause[0], n_cause[2], n_cause[3], n_cause[11]));
    end
    if ((ref_cpu.bad_reads != 0) || (ref_cpu.bad_loads != 0)) begin
      fail($sformatf("the program read %0d register(s) and %0d memory byte(s) never written",
                     ref_cpu.bad_reads, ref_cpu.bad_loads));
    end

    $display("lab 13: %0d instructions checked, %0d traps (each as the reference took it),",
             commits, n_traps);
    $display("  %0d console characters as the program must print them", got.len());
    if (TRACE) begin
      $fclose(fw);
    end
    $display("the console, as the bench read it:\n%s", got);
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  end

  always @(posedge dut.clk) begin
    if (!rst_btn && dut.srst_n) begin
      clock++;
      if (TRACE && (n_traps < 2)) begin  // to the second trap
        $fwrite(fw, "%0d,%0d,%0h,%08h,%0d,%0d,%0d,%0d,%0h,%0h,%0h,%0h,%0h,%0d\n", clock,
                dut.u_core.state, {dut.u_core.pc, 2'b00}, dut.u_core.instr, dut.u_core.retire,
                dut.u_core.trap, dut.u_core.rf_we, dut.u_core.instr[11:7], dut.u_core.rf_wdat,
                {dut.u_core.next_pc, 2'b00}, {dut.u_core.mepc, 2'b00}, dut.u_core.mcause,
                dut.u_core.mtval, dut.u_core.st_mie);
      end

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

      if (dut.u_core.retire || dut.u_core.trap) begin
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
          // what the core writes into mcause, mepc, mtval at this edge
          if ((32'(dut.u_core.cause) !== ref_cpu.mcause)
              || (dut.u_core.tval !== ref_cpu.mtval)) begin
            fail($sformatf("0x%08h at 0x%08h: mcause %0d mtval 0x%08h, want %0d 0x%08h", insn,
                           pc, dut.u_core.cause, dut.u_core.tval, ref_cpu.mcause,
                           ref_cpu.mtval));
          end
          n_traps++;
          n_cause[ref_cpu.mcause[3:0]]++;
          // what the handler prints for it
          if ((ref_cpu.mcause == 32'd11) && (ref_cpu.x[17] == 32'd1)) begin
            want = {want, string'(ref_cpu.x[10][7:0])};
          end
          else begin
            want = {want, "trap: ", cause_name(ref_cpu.mcause), ", mepc ", hex8(ref_cpu.mepc),
                    ", mtval ", hex8(ref_cpu.mtval), "\015\n"};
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
        if (ref_cpu.st && !ref_cpu.io) begin
          st_addr = ref_cpu.addr;
          st_due  = 1'b1;
        end
        else if (ref_cpu.st && !(ref_cpu.addr inside {32'h8000_0000, 32'h8000_000C})) begin
          fail($sformatf("a store to 0x%08h: not an I/O register", ref_cpu.addr));
        end
        commits++;
      end
    end
  end

  initial begin
    #5ms;
    $display("FAIL: time out, %0d instructions; the console so far:\n%s", commits, got);
    $finish;
  end

endmodule : tb_cpu123_lab13

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 13: CSRs and traps
// -----------------------------------------------------------------------------
