// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// CPU123 lab 11 bench: lab 10's programs (the riscv-tests) on lab 9's chip,
// cpu123_lab9, each one's trace into rtl/NAME.trace, line for line as the
// ISS writes its trace (2.iss/iss-trace.cpp):
//
//   PC INSTR [xN=VALUE] [mADDR=BYTES]
//
// all in hex: the instruction's address and word, in the clock the core
// ends it; the register it wrote (none for x0); for a store, its address
// (from the core's adder) and the bytes the chip's memory holds there one
// clock later, the lowest address first. A store to TOHOST (0x8000_0008)
// ends the test: "tohost=V".
// This bench checks nothing itself: run-sim.sh compares the two traces.
// It fails only when a test does not end.
//
// tests.txt: one test a line, its name and its words (as lab 10).
// WAVES=1: tb_cpu123_lab11.fst, for WaveCrux.
//==========================================================================

module tb_cpu123_lab11 #(
    parameter int SEED      = 1,
    parameter bit WAVES     = 1'b0,
    parameter int MAX_INSTR = 20_000  // a test that runs longer has hung
);

  localparam logic [31:0] TOHOST = 32'h8000_0008;
  localparam int WORDS = 2048;  // lab 9's memory: 8 KB

  logic       clk_27;
  logic       rst_btn;
  logic [5:0] led_n;

  cpu123_lab9 #(
      .TICK_CLKS (2)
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

  logic [31:0] img[WORDS];
  bit          running = 1'b0;  // a test runs: trace its instructions
  bit          done;  // it wrote TOHOST
  int          commits, total = 0, ft;
  bit          st_due = 1'b0;  // a store's line waits for its bytes
  logic [31:0] st_addr;
  int          st_bytes;
  string       line, name;

  initial begin
    int    fl, words, n_tests, n_ended, dummy;
    dummy = $urandom(SEED);
    if (WAVES) begin
      $dumpfile("tb_cpu123_lab11.fst");
      $dumpvars(0, tb_cpu123_lab11);
    end
    fl = $fopen("tests.txt", "r");
    if (fl == 0) begin
      $display("FAIL: no tests.txt");
      $finish;
    end

    rst_btn = 1'b1;  // S1 pressed through the PLL's lock (1 us in the model)
    #2us;
    n_tests = 0;
    n_ended = 0;
    while ($fscanf(fl, "%s %d", name, words) == 2) begin
      // S1 pressed: the CPU stops; then the test into the memory
      rst_btn = 1'b1;
      repeat (4) @(posedge dut.clk);
      for (int w = 0; w < WORDS; w++) begin
        img[w] = '0;
      end
      $readmemh({"tests/", name, ".hex"}, img);
      for (int w = 0; w < WORDS; w++) begin
        dut.u_mem.g_lane[0].mem[w] = img[w][7:0];
        dut.u_mem.g_lane[1].mem[w] = img[w][15:8];
        dut.u_mem.g_lane[2].mem[w] = img[w][23:16];
        dut.u_mem.g_lane[3].mem[w] = img[w][31:24];
      end
      ft = $fopen({"rtl/", name, ".trace"}, "w");

      // S1 let go: the test runs
      commits = 0;
      done    = 1'b0;
      @(posedge dut.clk);
      rst_btn = 1'b0;
      running = 1'b1;
      wait (done || (commits >= MAX_INSTR));
      @(posedge dut.clk);  // the last line out
      running = 1'b0;
      $fclose(ft);
      total += commits;
      n_tests++;
      if (done) begin
        n_ended++;
      end
      else begin
        $display("ERROR: %s: no end after %0d instructions", name, commits);
      end
    end
    $fclose(fl);

    $display("lab 11: %0d tests on lab 9's chip, %0d ended; %0d instructions in rtl/*.trace",
             n_tests, n_ended, total);
    if ((n_ended == n_tests) && (n_tests > 0)) begin
      $display("PASS");
    end
    else begin
      $display("FAIL");
    end
    $finish;
  end

  always @(posedge dut.clk) begin
    if (running && dut.srst_n && !dut.srst) begin
      // a store of the clock before: its bytes, now in the memory
      if (st_due) begin
        line = {line, $sformatf(" m%08h=", st_addr)};
        for (int i = 0; i < st_bytes; i++) begin
          line = {line, $sformatf("%02h", dut_byte(st_addr + i))};
        end
        $fdisplay(ft, "%s", line);
      end
      st_due = 1'b0;

      if (dut.u_core.retire && !done) begin
        logic [31:0] insn;
        insn = dut.u_core.instr;
        line = $sformatf("%08h %08h", {dut.u_core.pc, 2'b00}, insn);
        if (dut.u_core.rf_we) begin
          line = {line, $sformatf(" x%0d=%08h", insn[11:7], dut.u_core.rf_wdat)};
        end
        if (insn[6:0] == 7'b0100011) begin  // STORE
          st_addr  = 32'(dut.u_core.ls_addr);
          st_bytes = 1 << insn[13:12];
          if (st_addr == TOHOST) begin
            line = {line, $sformatf(" tohost=%08h", dut.u_core.rs2)};
            $fdisplay(ft, "%s", line);
            done = 1'b1;
          end
          else begin
            st_due = 1'b1;  // the line, next clock
          end
        end
        else begin
          $fdisplay(ft, "%s", line);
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

endmodule : tb_cpu123_lab11

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 11: the ISS
// -----------------------------------------------------------------------------
