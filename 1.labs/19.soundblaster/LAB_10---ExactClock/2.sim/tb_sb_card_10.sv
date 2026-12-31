// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 10, bench: part 8's tb_sb_card on two clocks, and what is
// new (11 to 13, below). The Sound Blaster alone (sb_card), on its bus as
// the CPU drives it, with a memory for the DMA. Each part of the card, by
// its ports, against what Creative's Hardware Programming Guide (and
// DOSBox-X, for the bits it leaves open) says:
//   1. the DSP's reset: busy, then aa; E1 3.02, D8, 20, F2 and the IRQ
//   2. the mixer's reset values and read-back, the stereo bit
//   3. the OPL3 at 220, 222, 228 and the AdLib's 388: the AdLib test (timer
//      1 sets the status), every data write inside the window
//   4. the 8237: address, count, page, the flip-flop, the status
//   5. the DMA: single-cycle (14), auto-init (1C) with DA, the bytes in
//      order at 256 - TC us, the IRQs, the count after TC
//   6. stereo: left, right, left; pause and continue; 14 during auto-init
//   7. high-speed (91, 90): busy, no commands, a reset ends 90
//   8. the direct DAC (10), the speaker, the mix at a tick
//   9. the FIFO: TC 233 with slow memory reads, no underrun; then a planted
//      one (the DMA masked mid-block) must set the flag
//  10. E0 (the inverse), E4 then E8 (also across a reset), 80: silence on
//      the DAC, the IRQ after (len + 1) x (256 - TC) us, no DRQ
// No underrun in any of the PCM checks (5-7). Part 10:
//  11. the clock: measured, its reset; every OPL3 write the CPU made gets to
//      the chip, once, in order; a sample each 576 clocks of clk_opl
//  12. a burst of 40 writes: the FIFO fills, the CPU waits, none is lost
//  13. the clock stops, comes back wrong (27 MHz), then right: the CPU never
//      hangs, writes meanwhile are dropped, the FM plays again
//==========================================================================

module tb_sb_card_10;
  import soc_pkg::*;

  logic clk = 1'b0, arst_n = 1'b0;

  always #4.63ns clk = ~clk;  // 108 MHz

  soc_if bus (
      .arst_n (arst_n),
      .clk    (clk)
  );
  soc_if mem (
      .arst_n (arst_n),
      .clk    (clk)
  );

  // clk_opl: half a period, 0: stopped. +phase=n: it starts 1.9 n ns late
  realtime opl_half = 0;
  logic    clk_opl = 1'b0;
  localparam realtime HALF_OK = 17.4603ns;  // 28.63636 MHz

  int ph = 0;
  initial begin
    void'($value$plusargs("phase=%d", ph));
    #(1.9ns * ph);
    forever begin
      if (opl_half == 0) begin
        #100ns;
      end
      else begin
        #(opl_half) clk_opl = ~clk_opl;
      end
    end
  end

  logic tick_1us = 1'b0;
  logic tick, fm_arst_n, opl_arst_n;
  int   n_clk = 0;

  always @(posedge clk) begin
    n_clk <= n_clk + 1;
    tick_1us <= ((n_clk + 1) % 108) == 0;
  end

  logic signed [15:0] out_l, out_r;
  logic underrun;

  sb_card #(
      .MEAS_MS (1)
  ) dut (
      .bus      (bus),
      .mem      (mem),
      .tick_1us (tick_1us),
      .clk_opl    (clk_opl),
      .fm_arst_n  (fm_arst_n),
      .opl_arst_n (opl_arst_n),
      .tick       (tick),
      .spk      (16'sd0),
      .out_l    (out_l),
      .out_r    (out_r),
      .underrun (underrun)
  );

  // the assertions: on from the audio side's first reset. Before it, the
  // flops (opl_arst_n too) hold Verilator's random start, as real flops
  // at power-up: no state is known yet, so nothing can be checked. Not a
  // tool bug; the reset is what makes the state known
  initial begin
    $assertcontrol(4, 255, 255);  // off: unique case too
    wait (opl_arst_n === 1'b0);
    wait (opl_arst_n === 1'b1);
    $assertcontrol(3, 255, 255);  // on
  end

  int errors = 0, checks = 0;

  task automatic check(input bit ok, input string what);
    checks++;
    if (!ok) begin
      errors++;
      if (errors <= 20) begin
        $display("ERROR %t: %s", $realtime, what);
      end
    end
  endtask

  //--------------------------------------
  // The memory: a byte array, answered in mem_wait + 1 clocks
  //--------------------------------------
  logic [7:0] ram[int];
  int         mem_wait = 3;

  function automatic logic [7:0] ram_byte(input int a);
    return ram.exists(a) ? ram[a] : 8'h00;
  endfunction

  initial begin
    mem.rdy  = 1'b0;
    mem.rdat = '0;
    forever begin
      @(posedge clk);
      if (mem.vld === 1'b1) begin
        int a;
        a = int'({mem.addr, 2'b00}) & 32'h007f_fffc;
        repeat (mem_wait) @(posedge clk);
        mem.rdat <= {ram_byte(a + 3), ram_byte(a + 2), ram_byte(a + 1), ram_byte(a)};
        mem.rdy  <= 1'b1;
        @(posedge clk);
        mem.rdy <= 1'b0;
      end
    end
  end

  //--------------------------------------
  // The CPU's side: a port at a time
  //--------------------------------------
  task automatic io(input logic [15:0] p, input bit w, input logic [7:0] d,
                    output logic [7:0] q);
    @(negedge clk);
    bus.vld  = 1'b1;
    bus.addr = {4'h5, 10'h000, p};
    bus.we   = w ? 4'hF : 4'h0;
    bus.wdat = {24'h0, d};
    @(posedge clk);
    while (bus.rdy !== 1'b1) begin
      @(posedge clk);
    end
    q = bus.rdat[7:0];
    @(negedge clk);
    bus.vld = 1'b0;
  endtask

  task automatic outb(input logic [15:0] p, input logic [7:0] d);
    logic [7:0] q;
    io(p, 1'b1, d, q);
  endtask

  task automatic inb(input logic [15:0] p, output logic [7:0] q);
    io(p, 1'b0, 8'h00, q);
  endtask

  task automatic expect_in(input logic [15:0] p, input logic [7:0] want, input string what);
    logic [7:0] q;
    inb(p, q);
    check(q == want, $sformatf("%s: port %03x reads %02x, wants %02x", what, p, q, want));
  endtask

  task automatic us(input int n);
    repeat (n * 108) @(posedge clk);
  endtask

  task automatic dsp_w(input logic [7:0] d);
    logic [7:0] q;
    int n = 0;
    do begin
      inb(16'h022C, q);
      n++;
    end while (q[7] && n < 1000);
    outb(16'h022C, d);
  endtask

  task automatic dsp_r(output logic [7:0] d);
    logic [7:0] q;
    int n = 0;
    do begin
      inb(16'h022E, q);
      n++;
    end while (!q[7] && n < 1000);
    check(q[7] == 1'b1, "the DSP has no byte to read");
    inb(16'h022A, d);
  endtask

  task automatic dsp_reset();
    logic [7:0] q;
    outb(16'h0226, 8'h01);
    expect_in(16'h022C, 8'hAA, "in reset: busy");
    us(3);
    outb(16'h0226, 8'h00);
    expect_in(16'h022E, 8'h2A, "just after the reset: no byte yet");
    dsp_r(q);
    check(q == 8'hAA, $sformatf("the reset's byte: %02x, wants aa", q));
    expect_in(16'h022E, 8'h2A, "aa read: none left");
    expect_in(16'h022C, 8'h2A, "after the reset: not busy");
  endtask

  // the 8237's channel 1: memory to the card, from addr, n bytes
  task automatic dma1(input int addr, input int n, input bit autoinit);
    outb(16'h000A, 8'h05);
    outb(16'h000C, 8'h00);
    outb(16'h000B, autoinit ? 8'h59 : 8'h49);
    outb(16'h0002, 8'(addr));
    outb(16'h0002, 8'(addr >> 8));
    outb(16'h0083, 8'(addr >> 16));
    outb(16'h0003, 8'(n - 1));
    outb(16'h0003, 8'((n - 1) >> 8));
    outb(16'h000A, 8'h01);
  endtask

  //--------------------------------------
  // The DAC: each byte it takes, and when
  //--------------------------------------
  logic [7:0] popped[$];
  longint     pop_at[$];
  bit         pop_l[$];  // stereo: the byte went left

  always @(posedge clk) begin
    if (dut.u_dsp.pop === 1'b1) begin
      popped.push_back(dut.u_dsp.fifo[dut.u_dsp.rp]);
      pop_at.push_back(longint'(n_clk));
      pop_l.push_back(!dut.u_dsp.stereo || !dut.u_dsp.lr);
    end
  end

  // 80: when it starts, its IRQ, any DMA request during it
  longint t_fresh = 0, t_irq = 0, t_80 = 0;
  bit     watch_drq = 1'b0, irq_q = 1'b0;
  int     drq_seen = 0, n_irq_up = 0;

  always @(posedge clk) begin
    if (dut.u_dsp.fresh === 1'b1) begin
      t_fresh = longint'(n_clk);
    end
    if ((dut.u_dsp.irq === 1'b1) && !irq_q && watch_drq) begin
      t_irq = longint'(n_clk);
      n_irq_up++;
    end
    irq_q = (dut.u_dsp.irq === 1'b1);
    if (watch_drq && (dut.u_dsp.drq === 1'b1)) begin
      drq_seen++;
    end
  end

  // the OPL3 writes: as the CPU made them, as the chip's bus has them.
  // Every data cycle starts in the window
  int         fm_writes = 0;
  logic [9:0] cpu_wr[$], chip_wr[$];
  bit         full_seen = 1'b0;
  logic       cs_q = 1'b1;
  bit         opl_rst = 1'b0;  // reset seen: until then the flops hold noise
  int         opl_clk_n = 0, last_fresh = -1, n_fresh = 0, bad_fresh = 0;

  always @(posedge clk) begin
    if ((dut.fm_wr === 1'b1) && (fm_arst_n === 1'b1)) begin
      cpu_wr.push_back({dut.fm_port, dut.wdat});
    end
    if (dut.fm_full === 1'b1) begin
      full_seen = 1'b1;
    end
  end

  always @(posedge clk_opl) begin
    opl_clk_n++;
    if (opl_arst_n !== 1'b1) begin
      cs_q       = 1'b1;
      last_fresh = -1;
      opl_rst    = 1'b1;
    end
    else if (opl_rst) begin
      if ((dut.u_fm.u_fm.cs_n === 1'b0) && cs_q) begin
        chip_wr.push_back({dut.u_fm.u_fm.address, dut.u_fm.u_fm.din});
        if (dut.u_fm.u_fm.address[0] == 1'b1) begin
          fm_writes++;
          check(dut.u_fm.u_fm.steps <= 190, "an OPL3 data write outside the window");
        end
      end
      cs_q = dut.u_fm.u_fm.cs_n;
      if (dut.u_fm.fresh === 1'b1) begin
        if ((last_fresh >= 0) && (opl_clk_n - last_fresh != 576)) begin
          bad_fresh++;
        end
        last_fresh = opl_clk_n;
        n_fresh++;
      end
    end
  end

  // a status read waits for the chip: after it, both lists are the same
  task automatic fm_same(input string what);
    logic [7:0] q;
    inb(16'h0388, q);
    check(cpu_wr.size() == chip_wr.size(), $sformatf("%s: %0d OPL3 writes, the chip has %0d",
                                                     what, cpu_wr.size(), chip_wr.size()));
    for (int i = 0; i < cpu_wr.size() && i < chip_wr.size(); i++) begin
      if (cpu_wr[i] != chip_wr[i]) begin
        check(0, $sformatf("%s: write %0d is %03x, the chip has %03x", what, i, cpu_wr[i],
                           chip_wr[i]));
        break;
      end
    end
  endtask

  task automatic khz_check(input int want, input bit ok, input string what);
    logic [7:0] lo, hi;
    inb(16'h0084, lo);
    inb(16'h0085, hi);
    check(int'({hi, lo}) >= want - 16 && int'({hi, lo}) <= want + 16, $sformatf(
          "%s: %0d kHz, wants %0d", what, {hi, lo}, want));
    expect_in(16'h0086, 8'(ok), what);
  endtask

  task automatic irq_check(input bit want, input string what);
    logic [7:0] q;
    inb(16'h0020, q);
    check(q[5] == want, $sformatf("%s: IRQ 5 is %0d", what, q[5]));
  endtask

  // the bytes taken from n on: mem from addr, at period us each
  task automatic pops_check(input int from, input int addr, input int n, input int period,
                            input string what);
    check(popped.size() >= from + n, $sformatf("%s: %0d bytes taken, wants %0d", what,
                                               popped.size() - from, n));
    for (int i = 0; i < n && from + i < popped.size(); i++) begin
      if (popped[from+i] != ram_byte(addr + i)) begin
        check(0, $sformatf("%s: byte %0d is %02x, wants %02x", what, i, popped[from+i],
                           ram_byte(addr + i)));
        break;
      end
      if ((i > 0) && (pop_at[from+i] - pop_at[from+i-1] != period * 108)) begin
        check(0, $sformatf("%s: byte %0d after %0d clocks, wants %0d", what, i,
                           pop_at[from+i] - pop_at[from+i-1], period * 108));
        break;
      end
    end
    check(underrun == 1'b0, $sformatf("%s: the FIFO ran empty (underrun)", what));
  endtask

  //--------------------------------------
  // The tests
  //--------------------------------------
  localparam logic [7:0] MIX_REGS[6] = '{8'h04, 8'h22, 8'h26, 8'h28, 8'h2E, 8'h0E};
  localparam logic [7:0] E0_VALS[4] = '{8'h00, 8'hAA, 8'h5C, 8'hFF};

  initial begin : tests
    logic [7:0] q, q2;
    int n0;
    bus.vld  = 1'b0;
    bus.addr = '0;
    bus.we   = '0;
    bus.wdat = '0;
    for (int i = 0; i < 4096; i++) begin
      ram[32'h12_0000+i] = 8'((i * 37 + 11) ^ (i >> 3));
    end
    repeat (5) @(posedge clk);
    arst_n <= 1'b1;
    repeat (5) @(posedge clk);

    //--- 11. the clock: none, then right after a whole measurement
    us(10);
    khz_check(0, 1'b0, "no clock yet");
    opl_half = HALF_OK;
    us(2100);
    khz_check(28636, 1'b1, "the clock is there");
    check(opl_arst_n == 1'b1, "the audio side is still in reset");

    //--- 1. the DSP
    dsp_reset();
    dsp_w(8'hE1);
    dsp_r(q);
    dsp_r(q2);
    check({q, q2} == 16'h0302, $sformatf("E1: %0d.%0d, wants 3.2", q, q2));
    dsp_w(8'hD8);
    dsp_r(q);
    check(q == 8'h00, "D8 after the reset: the speaker is off");
    dsp_w(8'hD1);
    dsp_w(8'hD8);
    dsp_r(q);
    check(q == 8'hFF, "D8 after D1: on");
    dsp_w(8'h20);
    dsp_r(q);
    check(q == 8'h80, "20: the ADC's silence, 80");
    irq_check(1'b0, "no IRQ yet");
    dsp_w(8'hF2);
    us(1);
    irq_check(1'b1, "F2");
    expect_in(16'h022E, 8'h2A, "+E answers the IRQ");
    irq_check(1'b0, "after +E");

    //--- 2. the mixer
    outb(16'h0224, 8'h00);
    outb(16'h0225, 8'h00);
    for (int i = 0; i < 6; i++) begin
      logic [7:0] r, want;
      r    = MIX_REGS[i];
      want = (i < 3) ? 8'h99 : 8'h11;  // voice, master, MIDI: 4, 4 (-11 dB)
      outb(16'h0224, r);
      expect_in(16'h0225, want, $sformatf("mixer %02x after its reset", r));
    end
    outb(16'h0224, 8'h0A);
    expect_in(16'h0225, 8'h00, "mixer 0A after its reset");
    outb(16'h0224, 8'h30);
    expect_in(16'h0225, 8'h0A, "mixer 30: not an SB Pro register");
    outb(16'h0224, 8'h04);
    outb(16'h0225, 8'h5A);
    expect_in(16'h0225, 8'h5B, "mixer 04 written 5a");
    outb(16'h0224, 8'h0A);
    outb(16'h0225, 8'hFF);
    expect_in(16'h0225, 8'h06, "mixer 0A written ff");
    outb(16'h0224, 8'h0C);
    outb(16'h0225, 8'h2E);
    expect_in(16'h0225, 8'h2E, "mixer 0C written 2e");
    outb(16'h0224, 8'h0E);
    outb(16'h0225, 8'h22);
    expect_in(16'h0225, 8'h33, "mixer 0E written 22");
    check(dut.stereo == 1'b1, "0E bit 1: stereo");
    outb(16'h0225, 8'h00);
    outb(16'h0224, 8'h00);
    outb(16'h0225, 8'h55);
    outb(16'h0224, 8'h04);
    expect_in(16'h0225, 8'h99, "mixer 04 after a second reset");

    //--- 3. the OPL3: the AdLib test at 388, the status at 220 and 228
    outb(16'h0388, 8'h04);
    outb(16'h0389, 8'h60);
    outb(16'h0388, 8'h04);
    outb(16'h0389, 8'h80);
    expect_in(16'h0388, 8'h00, "the AdLib test: the timers stopped");
    outb(16'h0388, 8'h02);
    outb(16'h0389, 8'hFF);
    outb(16'h0388, 8'h04);
    outb(16'h0389, 8'h21);
    us(100);
    inb(16'h0388, q);
    check((q & 8'hE0) == 8'hC0, $sformatf("the AdLib test: status %02x, wants c0", q));
    expect_in(16'h0220, q, "220: the same status");
    expect_in(16'h0228, q, "228: the same status");
    expect_in(16'h0222, 8'hFF, "222 reads ff");
    outb(16'h0220, 8'h04);
    outb(16'h0221, 8'h60);
    outb(16'h0220, 8'h04);
    outb(16'h0221, 8'h80);
    expect_in(16'h0220, 8'h00, "the timers reset");
    outb(16'h0222, 8'h05);  // bank 1: OPL3 mode
    outb(16'h0223, 8'h01);
    fm_same("OPL3 mode");
    check(dut.u_fm.u_fm.u_opl3.glb.newm == 1'b1, "105 written at 222, 223: OPL3 mode");
    outb(16'h038A, 8'h05);  // and the AdLib's bank 1 port
    outb(16'h038B, 8'h00);
    fm_same("OPL2 mode");
    check(dut.u_fm.u_fm.u_opl3.glb.newm == 1'b0, "105 written at 38a, 38b");
    check(fm_writes == 8, $sformatf("%0d OPL3 data writes seen, wants 8", fm_writes));

    //--- 4. the 8237
    dma1(32'h12_3456, 16'h0100, 1'b0);
    outb(16'h000A, 8'h05);  // masked again: only the registers
    outb(16'h000C, 8'h00);
    expect_in(16'h0002, 8'h56, "the address, low");
    expect_in(16'h0002, 8'h34, "the address, high");
    expect_in(16'h0003, 8'hFF, "the count, low");
    expect_in(16'h0003, 8'h00, "the count, high");
    expect_in(16'h0083, 8'h12, "the page");
    expect_in(16'h0008, 8'h00, "the status: no TC");
    expect_in(16'h0004, 8'hFF, "channel 2's address: not here");

    //--- 5. single-cycle: 40 bytes at TC f0 (16 us)
    dsp_w(8'h40);
    dsp_w(8'hF0);
    dma1(32'h12_0000, 40, 1'b0);
    n0 = popped.size();
    dsp_w(8'h14);
    dsp_w(8'd39);
    dsp_w(8'h00);
    us(40 * 16 + 40);
    pops_check(n0, 32'h12_0000, 40, 16, "14");
    us(100);
    check(popped.size() == n0 + 40, $sformatf("14: %0d bytes, wants 40", popped.size() - n0));
    irq_check(1'b1, "14's end");
    expect_in(16'h0008, 8'h02, "the 8237's status: TC");
    expect_in(16'h0008, 8'h00, "TC: cleared by the read");
    outb(16'h000C, 8'h00);
    expect_in(16'h0003, 8'hFF, "the count after TC: ffff");
    expect_in(16'h0003, 8'hFF, "the count after TC: ffff");
    expect_in(16'h0002, 8'h28, "the address after 40 bytes");
    inb(16'h022E, q);
    irq_check(1'b0, "after +E");
    // the DAC's byte, through the speaker (on) into the mix
    begin
      int want;
      want = ((int'(ram_byte(32'h12_0000 + 39)) - 128) * 256 * 72 >>> 8) * 72 >>> 8;
      @(posedge tick);
      repeat (20) @(posedge clk);
      check(int'(out_l) == want, $sformatf("the mix: %0d, wants %0d (voice, master -11 dB)",
                                           out_l, want));
    end

    //--- auto-init: blocks of 16, the 8237 over 32; DA after the second IRQ
    dsp_w(8'h40);
    dsp_w(8'hF8);  // 8 us
    dma1(32'h12_0100, 32, 1'b1);
    dsp_w(8'h48);
    dsp_w(8'd15);
    dsp_w(8'h00);
    n0 = popped.size();
    dsp_w(8'h1C);
    for (int b = 0; b < 3; b++) begin
      automatic int k = 0;
      do begin
        inb(16'h0020, q);
        us(1);
        k++;
      end while (!q[5] && k < 2000);
      check(q[5] == 1'b1, $sformatf("1C: no IRQ for block %0d", b));
      inb(16'h022E, q);
      if (b == 1) begin
        dsp_w(8'hDA);
      end
    end
    us(300);
    check(popped.size() == n0 + 48, $sformatf("1C, DA: %0d bytes, wants 48", popped.size() - n0));
    pops_check(n0, 32'h12_0100, 32, 8, "1C, blocks 1 and 2");
    pops_check(n0 + 32, 32'h12_0100, 16, 8, "1C, block 3: the 8237 auto-initialized");
    irq_check(1'b0, "DA: no more blocks");

    //--- 6. stereo: 8 bytes, left first after 0E is written
    outb(16'h0224, 8'h0E);
    outb(16'h0225, 8'h02);
    dsp_w(8'h40);
    dsp_w(8'hF0);
    dma1(32'h12_0200, 8, 1'b0);
    n0 = popped.size();
    dsp_w(8'h14);
    dsp_w(8'd7);
    dsp_w(8'h00);
    us(8 * 16 + 40);
    pops_check(n0, 32'h12_0200, 8, 16, "stereo");
    for (int i = 0; i < 8 && n0 + i < pop_l.size(); i++) begin
      check(pop_l[n0+i] == (i % 2 == 0), $sformatf("stereo: byte %0d to the %s", i,
                                                  pop_l[n0+i] ? "left" : "right"));
    end
    check(dut.u_dsp.dac_l == ram_byte(32'h12_0206) && dut.u_dsp.dac_r == ram_byte(32'h12_0207),
          "stereo: the DAC's last pair");
    inb(16'h022E, q);
    outb(16'h0225, 8'h00);
    // pause and continue
    dma1(32'h12_0300, 20, 1'b0);
    n0 = popped.size();
    dsp_w(8'h14);
    dsp_w(8'd19);
    dsp_w(8'h00);
    us(5 * 16 + 4);
    dsp_w(8'hD0);
    q2 = 8'(popped.size() - n0);
    us(200);
    check(popped.size() - n0 == int'(q2), "D0: the DAC goes on");
    dsp_w(8'hD4);
    us(20 * 16 + 40);
    check(popped.size() - n0 == 20, $sformatf("D4: %0d bytes, wants 20", popped.size() - n0));
    pops_check(n0, 32'h12_0300, 5, 16, "before D0");
    inb(16'h022E, q);
    // 14 during auto-init: it starts when the block ends
    dma1(32'h12_0400, 24, 1'b0);
    dsp_w(8'h48);
    dsp_w(8'd15);
    dsp_w(8'h00);
    n0 = popped.size();
    dsp_w(8'h1C);
    dsp_w(8'h14);
    dsp_w(8'd7);
    dsp_w(8'h00);
    us(24 * 16 + 200);
    check(popped.size() - n0 == 24, $sformatf("1C then 14: %0d bytes, wants 16 + 8",
                                              popped.size() - n0));
    pops_check(n0, 32'h12_0400, 24, 16, "1C then 14");
    inb(16'h022E, q);

    //--- 7. high-speed: 91 (single), busy until its end
    dsp_w(8'h48);
    dsp_w(8'd15);
    dsp_w(8'h00);
    dma1(32'h12_0500, 16, 1'b0);
    n0 = popped.size();
    dsp_w(8'h91);
    expect_in(16'h022C, 8'hAA, "91: busy");
    outb(16'h022C, 8'hD3);  // not taken
    us(16 * 16 + 60);
    check(popped.size() - n0 == 16, "91: 16 bytes");
    expect_in(16'h022C, 8'h2A, "91 ended: not busy");
    dsp_w(8'hD8);
    dsp_r(q);
    check(q == 8'hFF, "91: the D3 sent during it was not taken");
    inb(16'h022E, q);
    // 90 (auto-init): only a reset ends it
    dma1(32'h12_0500, 16, 1'b1);
    dsp_w(8'h90);
    us(40 * 16);
    expect_in(16'h022C, 8'hAA, "90: busy after its blocks");
    check(underrun == 1'b0, "90: the FIFO ran empty (underrun)");
    dsp_reset();
    n0 = popped.size();
    us(100);
    check(popped.size() == n0, "the reset ended 90");

    //--- 8. the direct DAC and the speaker
    dsp_w(8'hD1);
    outb(16'h0224, 8'h04);
    outb(16'h0225, 8'hFF);
    outb(16'h0224, 8'h22);
    outb(16'h0225, 8'hDD);
    dsp_w(8'h10);
    dsp_w(8'hC0);
    us(1);
    check(dut.u_dsp.pcm_l == 16'sh4000 && dut.u_dsp.pcm_r == 16'sh4000, "10 c0: 4000 out");
    @(posedge tick);
    repeat (20) @(posedge clk);
    check(int'(out_r) == (16384 * 161 >>> 8), $sformatf("the mix: %0d, wants %0d", out_r,
                                                        16384 * 161 >>> 8));
    dsp_w(8'hD3);
    us(1);
    check(dut.u_dsp.pcm_l == 16'sh0, "D3: silence");
    expect_in(16'h0080, 8'h00, "the POST code, as reset");
    outb(16'h0080, 8'h5A);
    expect_in(16'h0080, 8'h5A, "the POST code");
    expect_in(16'h0300, 8'hFF, "an empty port");

    //--- 9. the FIFO at the fastest legal rate, the memory slow
    // TC 233 is 23 us a byte (44.1 kHz mono). Each read takes 48 clocks
    // (0.44 us), the SoC's worst: a fabric access and a refresh first.
    // The CPU polls the card's ports all the while
    mem_wait = 47;
    dsp_w(8'h40);
    dsp_w(8'd233);
    dma1(32'h12_0600, 64, 1'b0);
    n0 = popped.size();
    dsp_w(8'h14);
    dsp_w(8'd63);
    dsp_w(8'h00);
    begin
      automatic int k = 0;
      while ((popped.size() < n0 + 64) && (k < 20000)) begin
        inb(16'h0020, q);
        inb(16'h0388, q);
        k++;
      end
    end
    pops_check(n0, 32'h12_0600, 64, 23, "TC 233, the memory slow");
    inb(16'h022E, q);
    mem_wait = 3;
    // planted: channel 1 masked mid-block, so the FIFO runs dry
    dsp_w(8'h40);
    dsp_w(8'hF0);
    dma1(32'h12_0700, 32, 1'b0);
    dsp_w(8'h14);
    dsp_w(8'd31);
    dsp_w(8'h00);
    us(8 * 16);
    check(underrun == 1'b0, "planted: an underrun before the mask");
    outb(16'h000A, 8'h05);
    us(8 * 16);
    check(underrun == 1'b1, "planted: DMA masked mid-block, but no underrun");
    dsp_reset();
    check(underrun == 1'b0, "planted: the DSP's reset leaves the underrun set");

    //--- 10. E0, E4 and E8, 80
    foreach (E0_VALS[i]) begin
      dsp_w(8'hE0);
      dsp_w(E0_VALS[i]);
      dsp_r(q);
      check(q == ~E0_VALS[i], $sformatf("E0 %02x: %02x, wants %02x", E0_VALS[i], q, ~E0_VALS[i]));
    end
    dsp_w(8'hE4);
    dsp_w(8'h3C);
    dsp_w(8'hE8);
    dsp_r(q);
    check(q == 8'h3C, $sformatf("E4 3c, E8: %02x", q));
    dsp_w(8'hE4);
    dsp_w(8'hC3);
    dsp_reset();
    dsp_w(8'hE8);
    dsp_r(q);
    check(q == 8'hC3, $sformatf("E4 c3, the DSP's reset, E8: %02x", q));
    // 80: 10 bytes of silence at 16 us, then the IRQ; no DMA request
    dsp_w(8'hD1);
    dsp_w(8'h10);
    dsp_w(8'hC0);
    dsp_w(8'h40);
    dsp_w(8'hF0);
    n0 = popped.size();
    dsp_w(8'h80);
    dsp_w(8'd9);
    dsp_w(8'h00);
    t_80      = t_fresh;
    t_irq     = 0;
    watch_drq <= 1'b1;
    us(8);
    check(dut.u_dsp.pcm_l == 16'sh4000, "80: the DAC changed before its first byte");
    us(10);
    check(dut.u_dsp.pcm_l == 16'sh0 && dut.u_dsp.pcm_r == 16'sh0, "80: no silence after a byte");
    us(200);
    watch_drq <= 1'b0;
    begin
      automatic longint dt = t_irq - t_80;
      check(dt >= 159 * 108 && dt <= 160 * 108 + 4, $sformatf(
            "80, 10 bytes at TC f0: the IRQ after %0d clocks, wants 160 us (%0d)", dt, 160 * 108));
    end
    check(drq_seen == 0, $sformatf("80: DRQ for %0d clocks", drq_seen));
    check(popped.size() == n0, "80: the FIFO popped");
    check(n_irq_up == 1, $sformatf("80: %0d IRQs, wants 1", n_irq_up));
    inb(16'h022E, q);
    dsp_w(8'hD3);

    //--- 12. a burst: 20 registers, 40 writes, no waiting. A0..A8 and more
    full_seen = 1'b0;
    for (int i = 0; i < 20; i++) begin
      outb(i[0] ? 16'h0222 : 16'h0220, 8'(8'hA0 + (i % 9)));
      outb(i[0] ? 16'h0223 : 16'h0221, 8'(i * 13 + 5));
    end
    check(full_seen, "the burst never filled the FIFO");
    fm_same("the burst");

    //--- 13. the clock stops: the CPU goes on. A full FIFO holds it a
    // measurement at most; then writes are dropped
    n0       = n_fresh;
    opl_half = 0;
    for (int i = 0; i < 20; i++) begin
      outb(16'h0220, 8'(i));
      outb(16'h0221, 8'(i));
    end
    us(1100);
    khz_check(0, 1'b0, "the clock stopped");
    expect_in(16'h0388, 8'h00, "no clock: the status");
    outb(16'h0221, 8'h77);
    dsp_w(8'hE1);
    dsp_r(q);
    dsp_r(q2);
    check({q, q2} == 16'h0302, "no clock: the DSP still answers");
    opl_half = 18.518ns;  // the 27 MHz the MS5351M may come up with
    us(2100);
    khz_check(27000, 1'b0, "27 MHz: wrong");
    check(opl_arst_n == 1'b0, "27 MHz: the audio side runs");
    check(n_fresh <= n0 + 1, "a sample with no right clock");
    cpu_wr.delete();
    chip_wr.delete();
    opl_half = HALF_OK;
    us(2100);
    khz_check(28636, 1'b1, "the clock is back");
    outb(16'h0222, 8'h05);
    outb(16'h0223, 8'h01);
    fm_same("the clock is back");
    check(dut.u_fm.u_fm.u_opl3.glb.newm == 1'b1, "the clock is back: 105 written");
    n0 = n_fresh;
    us(200);
    check(n_fresh - n0 >= 9 && n_fresh - n0 <= 10, $sformatf("%0d samples in 200 us", n_fresh - n0));
    check(bad_fresh == 0, $sformatf("%0d samples not 576 clocks apart", bad_fresh));

    $display("tb_sb_card_10: %0d checks, %0d bytes through the DAC, %0d OPL3 data writes, %0d errors",
             checks, popped.size(), fm_writes, errors);
    $display("%s: tb_sb_card_10", (errors == 0 && checks > 170) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(40ms);
    $display("ERROR: timeout");
    $display("FAIL: tb_sb_card_10");
    $finish;
  end

endmodule : tb_sb_card_10

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
