// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 16 bench: lab 15's chip, cpu123_lab15, running lab 16's
// program (1.gowin/sw): three tasks, A and B register tests, C the
// console, switched round robin by the timer's tick and by yield (ecall).
// mtime counts every clock (MTIME_CLKS = 1): a tick every 1000 clocks.
// The bench presses S2 three times; each press, a console line.
//
// It checks every instruction, and every interrupt in the clock it is
// due, against the reference (0.common/rv32i_ref_pkg.sv), as lab 15's
// bench. And the context switch, from outside the software:
//  - the order: the scheduler writes the next task to the LEDs (one-hot)
//    before it returns; each switch must go to the next task, A, B, C, A..
//  - every register comes back: when the CPU stops a task (an interrupt,
//    or its ecall), the bench keeps that task's 31 registers and mepc, as
//    the reference has them; when an mret goes back into that task, the
//    reference's registers must be the kept ones, and its PC the kept
//    mepc (+ 4 after a yield's ecall)
//  - switches both by the tick and by yield; every task ran
//  - the console: the banner, then a line for each press, with A's and
//    B's rounds (more each line) and errors (0: the register tests found
//    no lost register either)
//
// WAVES=1: tb_cpu123_lab16.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab16
  import rv32i_ref_pkg::*;
  import prog_pkg::*;
#(
    parameter int SEED          = 1,
    parameter bit WAVES         = 1'b0,
    parameter int UART_CLKS     = 4,
    parameter int DEBOUNCE_CLKS = 8
);

  logic       clk_27;
  logic       rst_btn;
  logic       irq_btn = 1'b0;
  logic [5:0] led_n;
  logic       uart_tx;

  cpu123_lab15 #(
      .TICK_CLKS     (2),
      .UART_CLKS     (UART_CLKS),
      .DEBOUNCE_CLKS (DEBOUNCE_CLKS),
      .MTIME_CLKS    (1)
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

  rv32i_ref    ref_cpu;
  int          errors = 0;
  int          commits = 0;
  string       got = "";
  int          lines = 0;
  bit          st_due = 1'b0;
  logic [31:0] st_addr;
  int          cur = -1;  // the task that runs: 0 A, 1 B, 2 C; -1 main()
  logic [31:0] kept_x [3][32];  // each stopped task's registers
  logic [31:0] kept_pc[3];  // and where it goes on
  bit          kept   [3];
  int          n_tick = 0, n_yield = 0, n_press = 0, n_switch = 0, n_back = 0;
  int          runs   [3];  // how often each task got the CPU
  string       why = "";  // what stopped the task: tick or yield
  string       sched = "A";  // the first switches, for the log

  function automatic string task_name(int t);
    return (t == 0) ? "A" : (t == 1) ? "B" : "C";
  endfunction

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
      lines += int'(c == 8'h0a);
    end
  end

  task automatic press();
    irq_btn <= 1'b1;
    repeat (3 * DEBOUNCE_CLKS) @(posedge dut.clk);
    irq_btn <= 1'b0;
    repeat (3 * DEBOUNCE_CLKS) @(posedge dut.clk);
  endtask

  // the console's lines after the banner: A's and B's rounds and errors
  task automatic check_console();
    string banner, rest, line;
    int    p, a_r, a_e, b_r, b_e, last_a = -1, last_b = -1, n;
    banner = "\015\nCPU123 lab 16: tasks A, B, C\015\n";
    if ((got.len() < banner.len()) || (got.substr(0, banner.len() - 1) != banner)) begin
      fail("the console: no banner first");
      return;
    end
    rest = got.substr(banner.len(), got.len() - 1);
    n    = 0;
    while (rest.len() > 0) begin
      p = 0;
      while ((p < rest.len()) && (rest[p] != 8'h0a)) begin
        p++;
      end
      line = rest.substr(0, p);
      rest = (p + 1 < rest.len()) ? rest.substr(p + 1, rest.len() - 1) : "";
      if ($sscanf(line, "A: 0x%h rounds, 0x%h errors; B: 0x%h rounds, 0x%h errors", a_r, a_e,
                  b_r, b_e) != 4) begin
        fail($sformatf("the console: a line not as the program prints it: %s", line));
        continue;
      end
      if ((a_e != 0) || (b_e != 0)) begin
        fail($sformatf("the register tests found errors: A %0d, B %0d", a_e, b_e));
      end
      if ((a_r <= last_a) || (b_r <= last_b)) begin
        fail("the console: A or B did not go on between two lines");
      end
      last_a = a_r;
      last_b = b_r;
      n++;
    end
    if (n != 3) begin
      fail($sformatf("the console: %0d lines of rounds, want 3", n));
    end
  endtask

  initial begin
    int dummy;
    dummy   = $urandom(SEED);
    ref_cpu = new();
    ref_cpu.mem_on   = 1'b1;
    ref_cpu.priv_on  = 1'b1;
    ref_cpu.mie_mask = 32'h0000_0880;
    for (int w = 0; w < PROG_WORDS; w++) begin
      ref_cpu.mem_w(32'(4 * w), PROG[w]);
    end
    foreach (kept[t]) begin
      kept[t] = 1'b0;
      runs[t] = 0;
    end
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab16.fst");
      $dumpvars(0, tb_cpu123_lab16);
    end

    rst_btn <= 1'b1;
    #2us;
    @(posedge dut.clk);
    rst_btn <= 1'b0;

    // three presses, a few ticks apart (a random clock of the tick, SEED);
    // each a line, which C prints between its yields
    for (int i = 1; i <= 3; i++) begin
      wait (n_tick >= 4 * i);
      repeat ($urandom % 1000) @(posedge dut.clk);
      press();
      wait (lines >= 2 + i);
    end
    repeat (8) @(posedge dut.clk);

    check_console();
    if ((n_tick == 0) || (n_yield == 0)) begin
      fail($sformatf("switches: %0d by the tick, %0d by yield; want both", n_tick, n_yield));
    end
    foreach (runs[t]) begin
      if (runs[t] < 3) begin
        fail($sformatf("task %s ran %0d times", task_name(t), runs[t]));
      end
    end
    if (n_back == 0) begin
      fail("no task came back to the CPU");
    end
    if ((ref_cpu.bad_reads != 0) || (ref_cpu.bad_loads != 0)) begin
      fail($sformatf("the program read %0d register(s) and %0d memory byte(s) never written",
                     ref_cpu.bad_reads, ref_cpu.bad_loads));
    end

    // every tick and yield enters the scheduler; the first one leaves
    // main() for A, which is not a switch between tasks
    if (n_switch != n_tick + n_yield - 1) begin
      fail($sformatf("%0d switches, want %0d ticks + %0d yields - 1 (main to A)", n_switch,
                     n_tick, n_yield));
    end

    $display("lab 16: %0d instructions checked; %0d switches, round robin (%0d ticks and",
             commits, n_switch, n_tick);
    $display("  %0d yields, the first from main to A); A ran %0d times, B %0d, C %0d; %0d times a task came back with",
             n_yield, runs[0], runs[1], runs[2], n_back);
    $display("  all 31 registers and its PC as it left them; 3 console lines, 0 errors");
    $display("  the first switches: %s", sched);
    $display("the console, as the bench read it:\n%s", got);
    if (errors == 0) begin
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s)", errors);
    end
    $finish;
  end

  // a task stops: keep its registers, and where it goes on
  task automatic keep(logic [31:0] go_on);
    if (cur >= 0) begin
      for (int r = 0; r < 32; r++) begin
        kept_x[cur][r] = ref_cpu.x[r];
      end
      kept_pc[cur] = go_on;
      kept[cur]    = 1'b1;
    end
  endtask

  always @(posedge dut.clk) begin
    if (!rst_btn && dut.srst_n) begin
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
        ref_cpu.mip = (32'(dut.u_core.irq_ext) << 11) | (32'(dut.u_core.irq_timer) << 7);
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
          keep(ref_cpu.mepc);
          if (ref_cpu.mcause == 32'h8000_0007) begin
            n_tick++;
            why = "tick";
          end
          else begin
            n_press++;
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
        if (!ref_cpu.trap && ({dut.u_core.next_pc, 2'b00} !== ref_cpu.next_pc)) begin
          fail($sformatf("0x%08h at 0x%08h: next PC 0x%08h, want 0x%08h", insn, pc,
                         {dut.u_core.next_pc, 2'b00}, ref_cpu.next_pc));
        end

        if (ref_cpu.trap) begin  // a yield (ecall): the task goes on after it
          if ((ref_cpu.mcause == 32'd11) && (ref_cpu.x[17] == 32'd1)) begin
            keep(ref_cpu.mepc + 32'd4);
            n_yield++;
            why = "yield";
          end
          else begin
            fail($sformatf("a trap, mcause %0d, at 0x%08h", ref_cpu.mcause, pc));
          end
        end

        // the scheduler's choice: the LEDs, one-hot
        if (ref_cpu.st && (ref_cpu.addr == 32'h8000_0000)) begin
          int t;
          t = (ref_cpu.st_data == 32'd1) ? 0 : (ref_cpu.st_data == 32'd2) ? 1 :
              (ref_cpu.st_data == 32'd4) ? 2 : -1;
          if (t < 0) begin
            fail($sformatf("LEDs 0x%0h: not one task", ref_cpu.st_data));
          end
          else if ((cur >= 0) && (t != (cur + 1) % 3)) begin
            fail($sformatf("a switch from task %0d to %0d, want %0d", cur, t, (cur + 1) % 3));
          end
          if (cur >= 0) begin
            n_switch++;
            if (n_switch <= 12) begin
              sched = $sformatf("%s -%s-> %s", sched, why, task_name(t));
            end
          end
          cur = t;
        end

        // mret: back into a task; as it left, if it ran before
        if (ref_cpu.is_mret && (cur >= 0)) begin
          runs[cur]++;
          if (kept[cur]) begin
            n_back++;
            if (ref_cpu.pc !== kept_pc[cur]) begin
              fail($sformatf("task %0d goes on at 0x%08h, want 0x%08h", cur, ref_cpu.pc,
                             kept_pc[cur]));
            end
            for (int r = 1; r < 32; r++) begin
              if (ref_cpu.x[r] !== kept_x[cur][r]) begin
                fail($sformatf("task %0d: x%0d = 0x%08h, it left it 0x%08h", cur, r,
                               ref_cpu.x[r], kept_x[cur][r]));
              end
            end
          end
        end

        if (ref_cpu.st && !ref_cpu.io) begin
          st_addr = ref_cpu.addr;
          st_due  = 1'b1;
        end
        commits++;
      end
    end
  end

  initial begin
    #50ms;
    $display("FAIL: time out, %0d instructions, %0d ticks; the console so far:\n%s", commits,
             n_tick, got);
    $finish;
  end

endmodule : tb_cpu123_lab16

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 16: a context switch
// -----------------------------------------------------------------------------
