// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 2, bench: the host bus, the register file, the timers and
// the time base, from the YMF262's bus. Nuked-OPL3 has no timers, so the
// expected values come from the datasheet:
//   1. the time base: 36 slots a sample, at 35 MHz and at 105 MHz
//   2. timer 1: a flag after (256 - preset) x 4 samples; the IRQ
//   3. 04 with bit 7 clears the flags and keeps the timers running
//   4. timer 2: 16 samples a step; a masked timer sets no flag
//   5. C0 in OPL2 and OPL3 mode; a second data cycle, the same register;
//      in OPL2 mode a bank 1 write goes to bank 0
//   6. reads: the status at address 0, ff elsewhere
//==========================================================================

module tb_opl3_host
  import opl3_pkg::*;
  import opl3_regs_pkg::*;
;

  localparam int SAMPLE_CLKS = 704;

  logic clk = 1'b0;
  logic srst_n = 1'b0;

  initial begin
    forever begin
      #14.286ns clk = ~clk;  // 35 MHz
    end
  end

  //--------------------------------------
  // The blocks under test
  //--------------------------------------
  logic                                    cs_n = 1'b1;
  logic                                    wr_n = 1'b1;
  logic         [                    1:0] address = '0;
  logic         [                    7:0] din = '0;
  logic         [                    7:0] dout;
  logic         [                    7:0] status;
  opl3_reg_wr_t                            reg_wr;
  glb_regs_t                               glb;
  logic                                    irq_rst;
  ch_out_t      [BANKS-1:0][CHANNELS-1:0] ch_out;
  logic         [                    3:0] kon_led;
  logic                                    irq_n;
  logic                                    sample_en;
  logic                                    slot_en;
  logic         [                    5:0] slot;
  logic                                    sample_en_105;
  logic                                    slot_en_105;
  logic         [                    5:0] slot_105;

  opl3_strobes #(
      .SAMPLE_CLKS (SAMPLE_CLKS)
  ) u_strobes (
      .clk       (clk),
      .srst_n    (srst_n),
      .ce        (1'b1),
      .sample_en (sample_en),
      .slot_en   (slot_en),
      .slot      (slot)
  );

  // the same at 105 MHz's count: 2112 clocks a sample
  opl3_strobes #(
      .SAMPLE_CLKS (3 * SAMPLE_CLKS)
  ) u_strobes_105 (
      .clk       (clk),
      .srst_n    (srst_n),
      .ce        (1'b1),
      .sample_en (sample_en_105),
      .slot_en   (slot_en_105),
      .slot      (slot_105)
  );

  opl3_host_if u_host (
      .clk     (clk),
      .srst_n  (srst_n),
      .ce      (1'b1),
      .cs_n    (cs_n),
      .wr_n    (wr_n),
      .address (address),
      .din     (din),
      .dout    (dout),
      .newm    (glb.newm),
      .status  (status),
      .reg_wr  (reg_wr)
  );

  opl3_regs u_regs (
      .clk     (clk),
      .srst_n  (srst_n),
      .ce      (1'b1),
      .reg_wr  (reg_wr),
      .glb     (glb),
      .irq_rst (irq_rst),
      .ch_out  (ch_out),
      .kon_led (kon_led)
  );

  opl3_timers u_timers (
      .clk       (clk),
      .srst_n    (srst_n),
      .ce        (1'b1),
      .sample_en (sample_en),
      .regs      (glb.timer),
      .irq_rst   (irq_rst),
      .status    (status),
      .irq_n     (irq_n)
  );

  //--------------------------------------
  // Checks and the bus
  //--------------------------------------
  int errors = 0;
  int checks = 0;

  task automatic check(input bit ok, input string what);
    checks++;
    if (!ok) begin
      errors++;
      $display("ERROR %t: %s", $realtime, what);
    end
  endtask

  // one bus cycle: wr_n low for 2 clocks, then high for 2
  task automatic cycle(input logic [1:0] a, input logic [7:0] d);
    @(posedge clk);
    address <= a;
    din     <= d;
    cs_n    <= 1'b0;
    wr_n    <= 1'b0;
    repeat (2) @(posedge clk);
    cs_n <= 1'b1;
    wr_n <= 1'b1;
    repeat (2) @(posedge clk);
  endtask

  task automatic write(input logic [8:0] r, input logic [7:0] d);
    cycle({r[8], 1'b0}, r[7:0]);
    cycle({r[8], 1'b1}, d);
  endtask

  task automatic read(input logic [1:0] a, output logic [7:0] d);
    @(posedge clk);
    address <= a;
    @(posedge clk);
    d = dout;
  endtask

  // just after a sample strobe: a write then starts a timer early in a sample
  task automatic after_sample();
    do begin
      @(posedge clk);
    end while (sample_en !== 1'b1);
  endtask

  // samples from now until the status has a bit of mask set; give up at max
  task automatic samples_to_flag(input logic [7:0] mask, input int max, output int n);
    n = 0;
    while (((status & mask) == 8'h00) && (n <= max)) begin
      @(posedge clk);
      n += int'(sample_en);
    end
  endtask

  // a sample of the time base: its length and its slots
  task automatic one_sample(input int clks, input int slot_clks, input bit fast);
    int n_clk;
    int n_slot;
    int gap;
    int last;
    n_clk  = 0;
    n_slot = 0;
    gap    = 0;
    last   = 0;
    while ((fast ? sample_en_105 : sample_en) !== 1'b1) begin
      @(posedge clk);
    end
    do begin
      if ((fast ? slot_en_105 : slot_en) == 1'b1) begin
        if (n_slot > 0) begin
          gap = n_clk - last;
          check(gap == slot_clks, $sformatf("%0d clocks: slot %0d is %0d clocks long", clks,
                                            n_slot - 1, gap));
        end
        check((fast ? slot_105 : slot) == 6'(n_slot), $sformatf("%0d clocks: slot %0d is %0d",
                                                                clks, n_slot, fast ? slot_105 :
                                                                slot));
        last = n_clk;
        n_slot++;
      end
      @(posedge clk);
      n_clk++;
    end while ((fast ? sample_en_105 : sample_en) !== 1'b1);
    check(n_clk == clks, $sformatf("a sample: %0d clocks, want %0d", n_clk, clks));
    check(n_slot == 36, $sformatf("%0d clocks: %0d slots a sample, want 36", clks, n_slot));
    $display("time base: %0d clocks a sample, %0d slots of %0d clocks, %0d idle", n_clk,
             n_slot, slot_clks, clks - 36 * slot_clks);
  endtask

  //--------------------------------------
  // The test
  //--------------------------------------
  initial begin : tests
    int         n;
    logic [7:0] d;

    repeat (4) @(posedge clk);
    srst_n <= 1'b1;
    repeat (2) @(posedge clk);

    // 0. after the reset
    check((status == 8'h00) && (irq_n == 1'b1), $sformatf("reset: status %h", status));
    check(ch_out[1][8] == CH_OUT_OPL2, "reset: a channel goes to A and B");

    // 1. the time base
    one_sample(SAMPLE_CLKS, SAMPLE_CLKS / 36, 1'b0);
    one_sample(3 * SAMPLE_CLKS, 3 * SAMPLE_CLKS / 36, 1'b1);

    // 2. timer 1: 4 steps of 4 samples
    write(9'h002, 8'hfc);
    after_sample();
    write(9'h004, 8'h01);
    samples_to_flag(8'h40, 100, n);
    check(n == 16, $sformatf("timer 1, preset fc: a flag after %0d samples, want 16", n));
    check(status == 8'hc0, $sformatf("timer 1: status %h, want c0", status));
    @(posedge clk);
    check(irq_n == 1'b0, "timer 1: no IRQ");

    // 3. the flags clear; timer 1 runs on, from its preset
    write(9'h004, 8'h80);
    @(posedge clk);  // irq_n: a clock after the flags
    check((status == 8'h00) && (irq_n == 1'b1), $sformatf("IRQ reset: status %h, irq_n %b",
                                                          status, irq_n));
    check(glb.timer.st1 == 1'b1, "IRQ reset: it stopped timer 1");
    samples_to_flag(8'h40, 100, n);
    check((n >= 1) && (n <= 16), $sformatf("timer 1 again: %0d samples", n));

    // 4. timer 2: one step, 16 samples; timer 1 stops
    write(9'h003, 8'hff);
    write(9'h004, 8'h80);
    after_sample();
    write(9'h004, 8'h02);
    samples_to_flag(8'h20, 100, n);
    check(n == 16, $sformatf("timer 2, preset ff: a flag after %0d samples, want 16", n));
    check(status == 8'ha0, $sformatf("timer 2: status %h, want a0", status));
    // timer 2 masked, both started: only timer 1's flag
    write(9'h004, 8'h80);
    write(9'h004, 8'h23);
    samples_to_flag(8'h60, 100, n);
    repeat (20 * SAMPLE_CLKS) @(posedge clk);
    check(status == 8'hc0, $sformatf("timer 2 masked: status %h, want c0", status));
    write(9'h004, 8'h80);
    write(9'h004, 8'h00);

    // 5. C0: OPL2 mode keeps A and B; OPL3 mode takes bits 7..4
    write(9'h0c5, 8'hf1);
    check(ch_out[0][5] == 5'b00111, $sformatf("OPL2, C5 = f1: %b, want 00111", ch_out[0][5]));
    // OPL2 mode: A1 is dropped, bank 1 is bank 0 (but for 105)
    write(9'h1c2, 8'hc1);
    check((ch_out[0][2] == 5'b00111) && (ch_out[1][2] == CH_OUT_OPL2), $sformatf(
          "OPL2, 1C2 = c1: bank 0 %b, bank 1 %b; want 00111, 00110", ch_out[0][2], ch_out[1][2]));
    write(9'h105, 8'h01);
    check(glb.newm == 1'b1, "105: no OPL3 mode");
    write(9'h1c2, 8'hc0);
    check(ch_out[1][2] == 5'b11000, $sformatf("OPL3, 1C2 = c0: %b, want 11000", ch_out[1][2]));
    cycle(2'b11, 8'h51);  // data again: the same register
    check(ch_out[1][2] == 5'b01011, $sformatf("1C2 = 51: %b, want 01011", ch_out[1][2]));
    write(9'h0bd, 8'he5);
    write(9'h104, 8'h3f);
    write(9'h0b2, 8'h20);
    check((glb.bd == 8'he5) && (glb.conn == 6'h3f) && (kon_led == 4'b0100),
          $sformatf("BD %h, 104 %h, key-on %b", glb.bd, glb.conn, kon_led));

    // 6. reads
    read(2'b00, d);
    check(d == status, $sformatf("read 0: %h, the status is %h", d, status));
    read(2'b10, d);
    check(d == 8'hff, $sformatf("read 2: %h, want ff", d));

    $display("tb_opl3_host: %0d checks, %0d errors", checks, errors);
    // a run that checks nothing fails too
    $display("%s: tb_opl3_host", (errors == 0 && checks > 100) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(20ms);
    $display("ERROR: timeout");
    $display("FAIL: tb_opl3_host");
    $finish;
  end

endmodule : tb_opl3_host
