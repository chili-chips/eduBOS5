// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 9 bench: the chip, cpu123_lab9, running the C program
// (1.gowin/sw/main.c), with a tick every TICK_CLKS = 2 clocks, not every
// millisecond: the program's half second is 1000 clocks here.
//
// It checks every instruction against the RV32I reference
// (0.common/rv32i_ref_pkg.sv, its memory loaded with prog_pkg), in the
// clock where the core ends it: the PC, the instruction (the memory's word
// there), the register write and the next PC. An I/O load gives the
// reference what the chip read; that must be right too: the LED register
// as last written, the tick counter never going back. After each store to
// memory, its bytes, as the reference has them. The LEDs must follow each
// store to the LED register.
// The program must show the primes below 64, then the running light, then
// the primes again: the LEDs' values are checked in that order.
//
// TRACE=1: wave.csv (every clock, to the second LED value) and
// commits.csv (every instruction), for draw-wave.py.
// WAVES=1: tb_cpu123_lab9.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab9
  import rv32i_ref_pkg::*;
  import prog_pkg::*;
#(
    parameter int SEED      = 1,
    parameter bit TRACE     = 1'b0,
    parameter bit WAVES     = 1'b0,
    parameter int TICK_CLKS = 2
);

  logic       clk_27;
  logic       rst_btn;
  logic [5:0] led_n;

  cpu123_lab9 #(
      .TICK_CLKS (TICK_CLKS)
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

  // what the LEDs must show: the primes below 64, then the running light,
  // then the first primes again
  localparam int NSHOW = 32;
  localparam logic [5:0] SHOW[NSHOW] = '{
      2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61,
      1, 2, 4, 8, 16, 32, 16, 8, 4, 2,
      2, 3, 5, 7
  };

  rv32i_ref ref_cpu;
  int       errors = 0;
  int       commits = 0;
  int       shown = 0;  // LED register writes
  int       n_io_ld = 0;
  int       fw, fc;
  bit       st_due = 1'b0, led_due = 1'b0;
  logic [31:0] st_addr, last_ticks = '0;
  logic [5:0]  led_reg = '0;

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
      $dumpfile("tb_cpu123_lab9.fst");
      $dumpvars(0, tb_cpu123_lab9);
    end
    if (TRACE) begin
      fw = $fopen("wave.csv", "w");
      $fwrite(fw, "clock,state,pc,instr,ls_addr,dmem_io,dmem_addr,dmem_we,dmem_wdat,dmem_rdat,");
      $fwrite(fw, "rf_we,rd,rf_wdat,ticks,led\n");
      fc = $fopen("commits.csv", "w");
      $fwrite(fc, "n,pc,instr,rd,wdata,next_pc\n");
    end

    rst_btn <= 1'b1;  // S1 pressed through the PLL's lock (1 us in the model)
    #2us;
    @(posedge dut.clk);
    rst_btn <= 1'b0;

    wait (shown == NSHOW);
    repeat (4) @(posedge dut.clk);

    if (n_io_ld == 0) begin
      fail("the program never read the tick counter");
    end
    if ((ref_cpu.bad_reads != 0) || (ref_cpu.bad_loads != 0)) begin
      fail($sformatf("the program read %0d register(s) and %0d memory byte(s) never written",
                     ref_cpu.bad_reads, ref_cpu.bad_loads));
    end

    $display("lab 9: %0d instructions checked, %0d tick reads; the LEDs showed %0d values:",
             commits, n_io_ld, shown);
    $display("  the primes below 64, the running light, the primes again");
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
      if (TRACE && shown < 2) begin  // to the second LED value
        $fwrite(fw, "%0d,%0d,%0h,%08h,%0h,%0d,%0h,%04b,%08h,%08h,%0d,%0d,%0h,%0h,%0d\n", clock,
                dut.u_core.state, {dut.u_core.pc, 2'b00}, dut.u_core.instr, dut.u_core.ls_addr,
                dut.dmem_io, {dut.dmem_addr, 2'b00}, dut.dmem_we, dut.dmem_wdat, dut.dmem_rdat,
                dut.u_core.rf_we, dut.u_core.instr[11:7], dut.u_core.rf_wdat, dut.ticks,
                dut.led);
      end

      // the LED pins, two clocks after the store: the register, then the pin
      if (led_due && (led_n !== ~led_reg)) begin
        fail($sformatf("LEDs %06b, want %06b", ~led_n, led_reg));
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

      if (dut.u_core.retire && shown < NSHOW) begin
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

        // I/O: what it read must be right
        if (ref_cpu.ld && ref_cpu.io) begin
          n_io_ld++;
          if (ref_cpu.addr == 32'h8000_0000) begin
            if (dut.dmem_rdat !== {26'd0, led_reg}) begin
              fail($sformatf("LED register read 0x%08h, want 0x%08h", dut.dmem_rdat, led_reg));
            end
          end
          else if (ref_cpu.addr == 32'h8000_0004) begin
            if ((dut.dmem_rdat < last_ticks) || $isunknown(dut.dmem_rdat)) begin
              fail($sformatf("tick counter read 0x%08h, after 0x%08h", dut.dmem_rdat,
                             last_ticks));
            end
            last_ticks = dut.dmem_rdat;
          end
          else begin
            fail($sformatf("a load from 0x%08h: not an I/O register", ref_cpu.addr));
          end
        end
        if (ref_cpu.st && ref_cpu.io) begin
          if (ref_cpu.addr != 32'h8000_0000) begin
            fail($sformatf("a store to 0x%08h: not an I/O register", ref_cpu.addr));
          end
          else begin
            led_reg = ref_cpu.st_data[5:0];
            led_due = 1'b0;  // the pins follow two clocks later
            if (led_reg !== SHOW[shown]) begin
              fail($sformatf("LED value %0d is %0d, want %0d", shown, led_reg, SHOW[shown]));
            end
            shown++;
          end
        end
        else if (ref_cpu.st) begin
          st_addr = ref_cpu.addr;
          st_due  = 1'b1;
        end

        if (TRACE) begin
          $fwrite(fc, "%0d,%0h,%08h,%0d,%0h,%0h\n", commits, pc, insn,
                  ref_cpu.we ? ref_cpu.rd : 0, ref_cpu.wdata, ref_cpu.next_pc);
        end
        commits++;
      end
      else if (shown > 0) begin
        led_due = 1'b1;  // checked from the clock after
      end
    end
  end

  initial begin
    #5ms;
    $display("FAIL: time out, %0d instructions, %0d LED values", commits, shown);
    $finish;
  end

endmodule : tb_cpu123_lab9

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 9: size and C
// -----------------------------------------------------------------------------
