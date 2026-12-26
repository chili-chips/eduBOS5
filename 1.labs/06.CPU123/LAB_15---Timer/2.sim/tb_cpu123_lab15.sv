// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 15 bench: the chip, cpu123_lab15, running the C program
// (1.gowin/sw/main.c): a timer interrupt every 1000 counts of mtime (a
// millisecond on the board), and S2's interrupt. Here mtime counts every
// clock (MTIME_CLKS = 1), and starts near 2**32 (MTIME_INIT), so that
// within a few ticks it crosses into its high word; the UART at UART_CLKS
// = 4 clocks a bit, S2 debounced in DEBOUNCE_CLKS = 8 clocks.
//
// It checks every instruction against the reference (0.common/
// rv32i_ref_pkg.sv, machine mode, mie and mip with the external and the
// timer bits) and, between instructions, that the core takes an interrupt
// exactly when the reference says one is due, with mip from the core's
// irq_ext and irq_timer, and the same mcause and mepc. And:
//  - the tick rate: tick k comes when mtimecmp = C0 + 1000 * k (C0 the
//    first), so there is no drift. mtime - mtimecmp in the clock the core
//    takes it: 2 when the CPU sleeps in WFI (mtime reaches mtimecmp; mtip
//    the clock after, and WFI ends; FETCH_INSTR takes it in the next), 1
//    to 5 when it runs (the instruction in progress ends first), more
//    after S2's handler (the press first)
//  - mtime crosses 2**32 on the way, the ticks go on
//  - every write of mtimecmp is the safe one: low word all 1s, high word,
//    low word
//  - priority: S2 is pressed so that its pending flag and the timer's mtip
//    rise in the same clock: the external interrupt is taken first, then,
//    after its handler, the timer's
//  - the console: the banner, the press with the tick it came at; the
//    LEDs: the press count in LED5..LED1
// It runs N_TICKS ticks.
//
// TRACE=1: wave.csv (every clock, around the fourth tick), for
// draw-wave.py. WAVES=1: tb_cpu123_lab15.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab15
  import rv32i_ref_pkg::*;
  import prog_pkg::*;
#(
    parameter int          SEED          = 1,
    parameter bit          TRACE         = 1'b0,
    parameter bit          WAVES         = 1'b0,
    parameter int          UART_CLKS     = 4,
    parameter int          DEBOUNCE_CLKS = 8,
    parameter logic [63:0] MTIME_INIT    = 64'h0000_0000_FFFF_F000,
    parameter int          N_TICKS       = 12
);

  localparam int TICK = 1000;  // mtime counts a tick, the program's TICK_US

  logic       clk_27;
  logic       rst_btn;
  logic       irq_btn = 1'b0;
  logic [5:0] led_n;
  logic       uart_tx;

  cpu123_lab15 #(
      .TICK_CLKS     (2),
      .UART_CLKS     (UART_CLKS),
      .DEBOUNCE_CLKS (DEBOUNCE_CLKS),
      .MTIME_CLKS    (1),
      .MTIME_INIT    (MTIME_INIT)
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
  int          n_tick = 0, n_press = 0;
  logic [63:0] c0;  // the first tick's mtimecmp
  int          tick_late_wfi[$], tick_late_run[$];  // mtime - mtimecmp at each tick
  bit          crossed = 1'b0;  // a tick with mtime above 2**32
  logic [31:0] causes[$];  // every interrupt's mcause, in order
  string       got = "";
  bit          st_due = 1'b0;
  logic [31:0] st_addr;
  int          fw;
  int          clock = 0;
  int          trace_from = 0;  // TRACE: the first clock in wave.csv
  int          cmp_step = 0;  // the safe write: 0 none, 1 low all 1s, 2 high
  int          press_at_tick = -1;  // the ticks before S2's interrupt
  bit          pend_q = 1'b0, mtip_q = 1'b0;
  bit          wfi_slept = 1'b0;  // the clock before: a WFI in EXECUTE
  bit          both_rose = 1'b0;  // S2's pending and mtip rose in one clock

  function automatic string list_str(int q[$]);
    string s = "";
    foreach (q[i]) begin
      s = (i == 0) ? $sformatf("%0d", q[i]) : $sformatf("%s, %0d", s, q[i]);
    end
    return s;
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
    end
  end

  initial begin
    int    dummy;
    string want;
    dummy   = $urandom(SEED);
    ref_cpu = new();
    ref_cpu.mem_on   = 1'b1;
    ref_cpu.priv_on  = 1'b1;
    ref_cpu.mie_mask = 32'h0000_0880;  // MEIE, MTIE; MEIP, MTIP
    for (int w = 0; w < PROG_WORDS; w++) begin
      ref_cpu.mem_w(32'(4 * w), PROG[w]);
    end
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab15.fst");
      $dumpvars(0, tb_cpu123_lab15);
    end
    if (TRACE) begin
      fw = $fopen("wave.csv", "w");
      $fwrite(fw, "clock,mtime,mtimecmp,mtip,state,pc,instr,retire,intr,next_pc,mepc,mcause,");
      $fwrite(fw, "mie\n");
    end

    rst_btn <= 1'b1;
    #2us;
    @(posedge dut.clk);
    rst_btn <= 1'b0;

    // S2, so that pending rises with mtip: at the 6th tick. Pending rises
    // DEBOUNCE_CLKS + 2 clocks after the first synchronizer flop takes the
    // pin (as lab 14 measures), mtip 1 clock after mtime reaches mtimecmp:
    // the pin 1 + DEBOUNCE_CLKS + 2 - 1 clocks before
    wait (n_tick == 5);
    wait (dut.mtime + 64'(DEBOUNCE_CLKS + 1) == dut.mtimecmp);
    irq_btn <= 1'b1;
    repeat (3 * DEBOUNCE_CLKS) @(posedge dut.clk);
    irq_btn <= 1'b0;

    wait (n_tick == N_TICKS);
    repeat (400 * UART_CLKS) @(posedge dut.clk);  // the console line out

    want = {"\015\nCPU123 lab 15: a 1 ms tick; press S2\015\n", "S2: press 0x00000001 at tick ",
            hex8(press_at_tick), "\015\n"};
    if (got != want) begin
      fail("the console is not what the program must print");
      $display("--- want:\n%s--- got:\n%s---", want, got);
    end
    if (~led_n !== 6'b000010) begin
      fail($sformatf("LEDs %06b, want 000010 (one press)", ~led_n));
    end
    if (!crossed) begin
      fail("mtime never crossed 2**32");
    end
    begin  // the press and the tick: the press first, then the tick
      int i;
      i = -1;
      foreach (causes[j]) begin
        if (causes[j] == 32'h8000_000B) begin
          i = j;
        end
      end
      if ((i < 0) || (i + 1 >= causes.size()) || (causes[i+1] != 32'h8000_0007) ||
          !both_rose) begin
        fail("priority: no press and tick at once, the press first");
      end
    end
    if ((ref_cpu.bad_reads != 0) || (ref_cpu.bad_loads != 0)) begin
      fail($sformatf("the program read %0d register(s) and %0d memory byte(s) never written",
                     ref_cpu.bad_reads, ref_cpu.bad_loads));
    end

    $display("lab 15: %0d instructions checked, %0d ticks, each 1000 mtime counts after the",
             commits, n_tick);
    $display("  one before (mtime crossed 2**32); mtime - mtimecmp at the tick's interrupt:");
    $display("  in WFI %s; running %s", list_str(tick_late_wfi), list_str(tick_late_run));
    $display("  S2 pending and mtip in the same clock: the external interrupt first");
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
      if (TRACE && (trace_from == 0) && (n_tick == 3)
          && (dut.mtimecmp - dut.mtime < 64'd16)) begin
        trace_from = clock;  // 16 counts before the fourth tick
      end
      if (TRACE && (trace_from > 0) && (clock < trace_from + 24)) begin
        $fwrite(fw, "%0d,%0h,%0h,%0d,%0d,%0h,%08h,%0d,%0d,%0h,%0h,%0h,%0d\n", clock,
                dut.mtime[31:0], dut.mtimecmp[31:0], dut.mtip, dut.u_core.state,
                {dut.u_core.pc, 2'b00}, dut.u_core.instr, dut.u_core.retire, dut.u_core.intr,
                {dut.u_core.next_pc, 2'b00}, {dut.u_core.mepc, 2'b00}, dut.u_core.mcause,
                dut.u_core.st_mie);
      end
      both_rose |= (dut.btn_pend && !pend_q && dut.mtip && !mtip_q);
      pend_q = dut.btn_pend;
      mtip_q = dut.mtip;

      // mtimecmp: only the safe write, low all 1s, high, low
      if (dut.cmp_we[0]) begin
        if (cmp_step == 0) begin
          if (dut.dmem_wdat != 32'hffff_ffff) begin
            fail("mtimecmp: a low word not all 1s first");
          end
          cmp_step = 1;
        end
        else if (cmp_step == 2) begin
          cmp_step = 0;
        end
        else begin
          fail("mtimecmp: the low word twice, no high word between");
        end
      end
      if (dut.cmp_we[1]) begin
        if (cmp_step != 1) begin
          fail("mtimecmp: the high word, but the low word not all 1s just before");
        end
        cmp_step = 2;
      end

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
          causes.push_back(ref_cpu.mcause);
          if (32'(dut.u_core.imem_addr) << 2 !== ref_cpu.pc) begin
            fail($sformatf("the interrupt: fetch from 0x%08h, want mtvec 0x%08h",
                           32'(dut.u_core.imem_addr) << 2, ref_cpu.pc));
          end
          if (ref_cpu.mcause == 32'h8000_0007) begin  // a tick
            int late;
            if (n_tick == 0) begin
              c0 = dut.mtimecmp;
            end
            if (dut.mtimecmp != c0 + 64'(TICK * n_tick)) begin
              fail($sformatf("tick %0d: mtimecmp 0x%016h, want 0x%016h", n_tick, dut.mtimecmp,
                             c0 + 64'(TICK * n_tick)));
            end
            late = int'(dut.mtime - dut.mtimecmp);
            if ((causes.size() > 1) && (causes[causes.size()-2] == 32'h8000_000B) &&
                (n_press == 1) && (press_at_tick == n_tick)) begin
              // after S2's handler: the press came first
            end
            else if (wfi_slept) begin
              tick_late_wfi.push_back(late);
              if (late != 2) begin
                fail($sformatf("tick %0d: mtime - mtimecmp %0d, want 2 (in WFI)", n_tick, late));
              end
            end
            else begin
              tick_late_run.push_back(late);
              if ((late < 1) || (late > 5)) begin
                fail($sformatf("tick %0d: mtime - mtimecmp %0d, want 1 to 5", n_tick, late));
              end
            end
            crossed |= (dut.mtime[63:32] != '0);
            n_tick++;
          end
          else begin
            press_at_tick = n_tick;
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
        if (ref_cpu.st && !ref_cpu.io) begin
          st_addr = ref_cpu.addr;
          st_due  = 1'b1;
        end
        else if (ref_cpu.st && !(ref_cpu.addr inside {32'h8000_0000, 32'h8000_000C,
                                                       32'h8000_0010, 32'h8000_0028,
                                                       32'h8000_002C})) begin
          fail($sformatf("a store to 0x%08h: not an I/O register", ref_cpu.addr));
        end
        commits++;
      end
      wfi_slept = (int'(dut.u_core.state) == 2) && dut.u_core.instr_decode.WFI;
    end
  end

  initial begin
    #20ms;
    $display("FAIL: time out, %0d instructions, %0d ticks; the console so far:\n%s", commits,
             n_tick, got);
    $finish;
  end

endmodule : tb_cpu123_lab15

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 15: the timer
// -----------------------------------------------------------------------------
