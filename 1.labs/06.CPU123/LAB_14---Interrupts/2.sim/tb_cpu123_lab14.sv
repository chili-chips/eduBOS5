// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 14 bench: the chip, cpu123_lab14, running the C program
// (1.gowin/sw/main.c), which sleeps in WFI and counts the presses of S2,
// each one an interrupt. The bench presses S2 three times, each press with
// bounces, and once makes a glitch shorter than the debounce time:
//   1. while the CPU sleeps in WFI
//   2. in WFI again: its line starts the printing
//   3. while it prints (a random clock from SEED): in any instruction
// The tick every TICK_CLKS = 2 clocks, the UART at UART_CLKS = 4 clocks a
// bit, S2 debounced in DEBOUNCE_CLKS = 8 clocks: the same program, faster.
//
// It checks every instruction against the reference (0.common/
// rv32i_ref_pkg.sv, machine mode, mie and mip with the external bit), in
// the clock where the core ends it, and exceptions as lab 13. Between
// instructions (FETCH_INSTR), with mip from the core's irq_ext: the core
// takes the interrupt in exactly the clocks the reference says it is due,
// and then mepc, mcause, the next PC as the reference.
//
// Latency, in clocks:
//   - S2's pin (its last bounce) to pending: DEBOUNCE_CLKS + 2, from the
//     clock edge where the synchronizer's first flop takes the new level
//     (the second flop: 1 more; the count to DEBOUNCE_CLKS; pending)
//   - pending to the interrupt (from the clock pending is 1 to the clock
//     the core takes it): 1 in WFI (WFI ends in the first, FETCH_INSTR
//     takes it in the next); 0 to 4 while the CPU runs (0: it is between
//     two instructions; 4: it has just begun a load that crosses two
//     words, 5 steps)
// The console: the banner, a line for each press, with the mepc the
// reference had; the LEDs: the count, 3. The glitch: no press.
//
// TRACE=1: wave.csv (every clock, around the first interrupt), for
// draw-wave.py. WAVES=1: tb_cpu123_lab14.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab14
  import rv32i_ref_pkg::*;
  import prog_pkg::*;
#(
    parameter int SEED          = 1,
    parameter bit TRACE         = 1'b0,
    parameter bit WAVES         = 1'b0,
    parameter int TICK_CLKS     = 2,
    parameter int UART_CLKS     = 4,
    parameter int DEBOUNCE_CLKS = 8
);

  logic       clk_27;
  logic       rst_btn;
  logic       irq_btn = 1'b0;
  logic [5:0] led_n;
  logic       uart_tx;

  cpu123_lab14 #(
      .TICK_CLKS     (TICK_CLKS),
      .UART_CLKS     (UART_CLKS),
      .DEBOUNCE_CLKS (DEBOUNCE_CLKS)
  ) dut (
      .clk_27  (clk_27),
      .rst_btn (rst_btn),
      .irq_btn (irq_btn),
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

  rv32i_ref    ref_cpu;
  int          errors = 0;
  int          commits = 0;
  int          n_intr = 0;
  string       got = "";  // what the console showed
  bit          got_line = 1'b0;  // a line ended (pulses)
  bit          st_due = 1'b0;
  logic [31:0] st_addr;
  int          fw;
  int          clock = 0;
  int          trace_from = 0;  // TRACE: the first clock in wave.csv
  int          presses_begun = 0;  // press() calls so far
  logic [31:0] mepcs[$];  // the mepc of each interrupt, as the reference had it
  int          pend_clock, pin_clock;  // when pending rose; when the pin last changed
  bit          pend_q = 1'b0;  // btn_pend, the clock before
  logic        btn_q = 1'b0;  // irq_btn, the clock before
  int          lat_pin[$], lat_irq[$];  // the latencies of each press
  bit          in_wfi_at_pend[$];  // the CPU was in WFI when pending rose

  task automatic fail(string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %0t: %s", $time, what);
    end
  endtask

  // the console: 8N1, UART_CLKS clocks a bit; from the end of the reset on,
  // with the line idle
  initial begin
    logic [7:0] c;
    wait (dut.srst_n === 1'b0);
    forever begin
      wait ((dut.srst_n === 1'b1) && (uart_tx === 1'b1));
      @(negedge uart_tx);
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
      if (c == 8'h0a) begin
        got_line = 1'b1;
        @(posedge dut.clk);
        got_line = 1'b0;
      end
    end
  end

  // S2: bounces (a few short changes), then held; the same to let go
  task automatic press(int hold);
    presses_begun <= presses_begun + 1;
    for (int i = 0; i < 3; i++) begin
      irq_btn <= 1'b1;
      repeat (1 + i) @(posedge dut.clk);
      irq_btn <= 1'b0;
      repeat (2) @(posedge dut.clk);
    end
    irq_btn <= 1'b1;
    repeat (hold) @(posedge dut.clk);
    for (int i = 0; i < 2; i++) begin
      irq_btn <= 1'b0;
      repeat (2) @(posedge dut.clk);
      irq_btn <= 1'b1;
      @(posedge dut.clk);
    end
    irq_btn <= 1'b0;
    repeat (3 * DEBOUNCE_CLKS) @(posedge dut.clk);
  endtask

  task automatic wait_lines(int n);  // to n lines on the console
    int lines;
    forever begin
      lines = 0;
      foreach (got[i]) begin
        lines += int'(got[i] == 8'h0a);
      end
      if (lines >= n) begin
        break;
      end
      @(posedge got_line);
    end
  endtask

  initial begin
    int    dummy;
    string want;
    dummy   = $urandom(SEED);
    ref_cpu = new();
    ref_cpu.mem_on   = 1'b1;
    ref_cpu.priv_on  = 1'b1;
    ref_cpu.mie_mask = 32'h0000_0800;  // MEIE, MEIP
    for (int w = 0; w < PROG_WORDS; w++) begin
      ref_cpu.mem_w(32'(4 * w), PROG[w]);
    end
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab14.fst");
      $dumpvars(0, tb_cpu123_lab14);
    end
    if (TRACE) begin
      fw = $fopen("wave.csv", "w");
      $fwrite(fw, "clock,irq_btn,s2_level,pend,state,pc,instr,retire,intr,irq,next_pc,mepc,");
      $fwrite(fw, "mcause,mie\n");
    end

    rst_btn <= 1'b1;
    #2us;
    @(posedge dut.clk);
    rst_btn <= 1'b0;

    // the banner, then the CPU asleep
    wait_lines(2);
    wait (dut.u_core.wfi_wait == 1'b1);
    repeat (20) @(posedge dut.clk);

    // a glitch: shorter than the debounce time, no press
    irq_btn <= 1'b1;
    repeat (DEBOUNCE_CLKS - 3) @(posedge dut.clk);
    irq_btn <= 1'b0;
    repeat (3 * DEBOUNCE_CLKS) @(posedge dut.clk);
    if (n_intr != 0) begin
      fail("a glitch shorter than the debounce time made a press");
    end

    press(2 * DEBOUNCE_CLKS);  // 1: in WFI
    wait_lines(3);  // its line is out: the CPU sleeps again

    // 2: while it prints: start the line, then a random clock in it
    wait (dut.u_core.wfi_wait == 1'b1);
    repeat (20) @(posedge dut.clk);
    press(2 * DEBOUNCE_CLKS);  // (this one's line starts the printing)
    begin
      int n0;
      n0 = got.len();
      wait (got.len() >= n0 + 10);  // well into the line: the handler is over
    end
    repeat ($urandom % 64) @(posedge dut.clk);
    press(2 * DEBOUNCE_CLKS);
    wait_lines(5);

    if (n_intr != 3) begin
      fail($sformatf("%0d interrupts, want 3", n_intr));
    end
    repeat (8) @(posedge dut.clk);

    want = "\015\nCPU123 lab 14: press S2\015\n";
    foreach (mepcs[i]) begin
      want = {want, "S2: press ", hex8(i + 1), ", the interrupt came at mepc ", hex8(mepcs[i]),
              "\015\n"};
    end
    if (got != want) begin
      fail("the console is not what the program must print");
      $display("--- want:\n%s--- got:\n%s---", want, got);
    end
    if (~led_n !== 6'(n_intr)) begin
      fail($sformatf("LEDs %06b, want the press count %0d", ~led_n, n_intr));
    end
    foreach (lat_pin[i]) begin
      if (lat_pin[i] != DEBOUNCE_CLKS + 2) begin
        fail($sformatf("press %0d: pin to pending %0d clocks, want %0d", i + 1, lat_pin[i],
                       DEBOUNCE_CLKS + 2));
      end
      if (in_wfi_at_pend[i] ? (lat_irq[i] != 1) : ((lat_irq[i] < 0) || (lat_irq[i] > 4))) begin
        fail($sformatf("press %0d: pending to the interrupt %0d clocks, want %s", i + 1,
                       lat_irq[i], in_wfi_at_pend[i] ? "1 (in WFI)" : "0 to 4"));
      end
    end
    if ((ref_cpu.bad_reads != 0) || (ref_cpu.bad_loads != 0)) begin
      fail($sformatf("the program read %0d register(s) and %0d memory byte(s) never written",
                     ref_cpu.bad_reads, ref_cpu.bad_loads));
    end

    $display("lab 14: %0d instructions checked, %0d interrupts, each in the clock the", commits,
             n_intr);
    $display("  reference says it is due; latency in clocks, S2's pin to pending, pending to");
    $display("  the interrupt:");
    foreach (lat_pin[i]) begin
      if (in_wfi_at_pend[i]) begin
        $display("    press %0d: %0d, %0d (in WFI)", i + 1, lat_pin[i], lat_irq[i]);
      end
      else begin
        $display("    press %0d: %0d, %0d (running)", i + 1, lat_pin[i], lat_irq[i]);
      end
    end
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
      if (TRACE && (trace_from == 0) && (presses_begun > 0)) begin  // the first press
        trace_from = clock;
      end
      if (TRACE && (trace_from > 0) && (clock < trace_from + 48)) begin  // 48 clocks from it
        $fwrite(fw, "%0d,%0d,%0d,%0d,%0d,%0h,%08h,%0d,%0d,%0d,%0h,%0h,%0h,%0d\n", clock,
                irq_btn, dut.s2_level, dut.btn_pend, dut.u_core.state, {dut.u_core.pc, 2'b00},
                dut.u_core.instr, dut.u_core.retire, dut.u_core.intr, dut.u_core.irq_ext,
                {dut.u_core.next_pc, 2'b00}, {dut.u_core.mepc, 2'b00}, dut.u_core.mcause,
                dut.u_core.st_mie);
      end

      // S2's pin changed (the bench drives it after a clock edge): the
      // pin's latency starts again
      if (irq_btn != btn_q) begin
        pin_clock = clock;
      end
      btn_q = irq_btn;

      // pending rises: the latencies start (and the pin's ends)
      if (dut.btn_pend && !pend_q) begin
        pend_clock = clock;
        lat_pin.push_back(clock - pin_clock);
        in_wfi_at_pend.push_back((int'(dut.u_core.state) == 2) && dut.u_core.instr_decode.WFI);
      end
      pend_q = dut.btn_pend;

      // the store of the clock before: its bytes
      if (st_due) begin
        for (int i = -1; i <= 4; i++) begin
          if (!ref_cpu.mem.exists(st_addr + i)) begin
            continue;
          end
          if (dut_byte(st_addr + i) !== ref_cpu.mem_b(st_addr + i)) begin
            fail($sformatf("after the store at 0x%08h: byte 0x%08h = 0x%02h, want 0x%02h",
                           st_addr, st_addr + i, dut_byte(st_addr + i),
                           ref_cpu.mem_b(st_addr + i)));
          end
        end
      end
      st_due = 1'b0;

      // between instructions: is an interrupt due? the core must take it now
      if (int'(dut.u_core.state) == 0) begin
        ref_cpu.mip = 32'(dut.u_core.irq_ext) << 11;
        if ({dut.u_core.pc, 2'b00} !== ref_cpu.pc) begin
          fail($sformatf("FETCH_INSTR at 0x%08h, want 0x%08h", {dut.u_core.pc, 2'b00},
                         ref_cpu.pc));
        end
        if (dut.u_core.intr !== ref_cpu.irq_due()) begin
          fail($sformatf("at 0x%08h: interrupt %b, the reference says %b", ref_cpu.pc,
                         dut.u_core.intr, ref_cpu.irq_due()));
        end
        else if (dut.u_core.intr) begin
          ref_cpu.take_irq();
          n_intr++;
          mepcs.push_back(ref_cpu.mepc);
          lat_irq.push_back(clock - pend_clock);
          if (32'(dut.u_core.imem_addr) << 2 !== ref_cpu.pc) begin
            fail($sformatf("the interrupt: fetch from 0x%08h, want mtvec 0x%08h",
                           32'(dut.u_core.imem_addr) << 2, ref_cpu.pc));
          end
        end
      end

      if (dut.u_core.retire || dut.u_core.trap) begin
        logic [31:0] insn, pc;
        insn = dut.u_core.instr;
        pc   = {dut.u_core.pc, 2'b00};
        if (pc !== ref_cpu.pc) begin
          fail($sformatf("PC 0x%08h, want 0x%08h", pc, ref_cpu.pc));
        end
        ref_cpu.io_rdata = dut.dmem_rdat;
        ref_cpu.exec(insn);
        if (dut.u_core.trap !== ref_cpu.trap) begin
          fail($sformatf("0x%08h at 0x%08h: trap %b, want %b", insn, pc, dut.u_core.trap,
                         ref_cpu.trap));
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
        else if (ref_cpu.st &&
                 !(ref_cpu.addr inside {32'h8000_0000, 32'h8000_000C, 32'h8000_0010})) begin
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

endmodule : tb_cpu123_lab14

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 14: interrupts
// -----------------------------------------------------------------------------
