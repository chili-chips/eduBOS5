// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, part 8, bench: the Sound Blaster alone (sb_card), on its bus as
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
//  11. a command, the DSP's reset or a +E read in the clock of the DMA's byte
//      or 80's byte of silence, an 8237 address write in its read's clock;
//      TC 45 at power-up and after a reset
// No underrun in any of the PCM checks (5-7).
//==========================================================================

module tb_sb_card;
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

  // tick_1us every 108 clocks, the I2S frame every 2176
  logic tick_1us = 1'b0, tick = 1'b0;
  int   n_clk = 0;

  always @(posedge clk) begin
    n_clk <= n_clk + 1;
    tick_1us <= ((n_clk + 1) % 108) == 0;
    tick     <= ((n_clk + 1) % 2176) == 0;
  end

  logic signed [15:0] out_l, out_r;
  logic underrun;

  sb_card dut (
      .bus      (bus),
      .mem      (mem),
      .tick_1us (tick_1us),
      .tick     (tick),
      .spk      (16'sd0),
      .out_l    (out_l),
      .out_r    (out_r),
      .underrun (underrun)
  );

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
  // The memory: a byte array, answered in mem_wait + 1 clocks. mem_hold:
  // a read waits for mem_go (io_at sets it, to time the DMA's byte)
  //--------------------------------------
  logic [7:0] ram[int];
  int         mem_wait = 3;
  bit         mem_hold = 1'b0, mem_go = 1'b0;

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
        if (mem_hold) begin
          wait (mem_go || !mem_hold);
        end
        else begin
          repeat (mem_wait) @(posedge clk);
        end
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

  // an access timed to land in the clock of another event:
  //   AT_DACK  the DMA's byte (dack) in the clock of the write or read
  //   AT_RDY   the 8237's read answered (rdy) in that clock
  //   AT_SIL   80's byte of silence due in that clock
  // For the first two the memory is held (mem_hold) and the 8237 waits on it.
  typedef enum int {
    AT_DACK,
    AT_RDY,
    AT_SIL
  } at_t;

  task automatic io_at(input logic [15:0] p, input bit w, input logic [7:0] d, input at_t at);
    if (at == AT_SIL) begin
      // the next clock has tick_1us, and the byte is due at that tick
      do begin
        @(negedge clk);
      end while (!((dut.u_dsp.us == ~dut.u_dsp.tc) && (n_clk % 108 == 107)));
    end
    else begin
      wait (mem.vld === 1'b1);
      @(negedge clk);
    end
    mem_go   = (at == AT_DACK);
    bus.vld  = 1'b1;
    bus.addr = {4'h5, 10'h000, p};
    bus.we   = w ? 4'hF : 4'h0;
    bus.wdat = {24'h0, d};
    fork
      begin
        @(negedge clk);
        mem_go = mem_go || (at == AT_RDY);
      end
    join_none
    @(posedge clk);
    while (bus.rdy !== 1'b1) begin
      @(posedge clk);
    end
    @(negedge clk);
    bus.vld = 1'b0;
    mem_go  = 1'b0;
  endtask

  // the events io_at lines up: seen in the same clock
  int n_cmd_dack = 0, n_cmd_sil = 0, n_rst_dack = 0, n_stat_dack = 0, n_wr_rdy = 0;

  always @(posedge clk) begin
    if (dut.u_dsp.dack === 1'b1) begin
      n_cmd_dack  += int'(dut.u_dsp.cmd_wr === 1'b1);
      n_rst_dack  += int'(dut.u_dsp.reset_wr === 1'b1);
      n_stat_dack += int'(dut.u_dsp.status_rd === 1'b1);
    end
    n_cmd_sil += int'((dut.u_dsp.sil === 1'b1) && (dut.u_dsp.cmd_wr === 1'b1));
    n_wr_rdy  += int'((dut.u_dma.wr === 1'b1) && (mem.vld === 1'b1) && (mem.rdy === 1'b1));
  end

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

  // every OPL3 data cycle starts in the window
  int fm_writes = 0;

  always @(posedge clk) begin
    if ((dut.u_fm.ce === 1'b1) && (dut.u_fm.state == 2'd1) && (dut.u_fm.w_port[0] == 1'b1) &&
        (dut.u_fm.open == 1'b1)) begin
      fm_writes++;
      check(dut.u_fm.steps < 380, "an OPL3 data write outside the window");
    end
  end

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

    //--- 1. the DSP
    check(dut.u_dsp.tc == 8'd45, $sformatf("power-up: TC %0d, wants 45", dut.u_dsp.tc));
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
    us(1);
    check(dut.u_fm.u_opl3.glb.newm == 1'b1, "105 written at 222, 223: OPL3 mode");
    outb(16'h038A, 8'h05);  // and the AdLib's bank 1 port
    outb(16'h038B, 8'h00);
    us(1);
    check(dut.u_fm.u_opl3.glb.newm == 1'b0, "105 written at 38a, 38b");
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

    //--- 11. a command, a reset or a read in the clock of the DMA's byte
    // a command's last byte with a byte of the transfer it ends
    dsp_w(8'h40);
    dsp_w(8'hF0);
    for (int k = 0; k < 2; k++) begin
      logic [7:0] op;
      op       = (k == 0) ? 8'h14 : 8'h80;
      mem_hold = 1'b1;
      dma1(32'h12_0800, 200, 1'b0);
      dsp_w(8'h14);
      dsp_w(8'd99);
      dsp_w(8'h00);
      dsp_w(op);
      dsp_w((k == 0) ? 8'h09 : 8'h04);
      io_at(16'h022C, 1'b1, 8'h00, AT_DACK);
      check(n_cmd_dack == k + 1, $sformatf("%02x: its last byte missed the dack", op));
      check(dut.u_dsp.dsp.dma.on && (dut.u_dsp.dsp.dma.silent == (k == 1)) &&
            (dut.u_dsp.dsp.dma.left == ((k == 0) ? 16'd9 : 16'd4)), $sformatf(
            "%02x with a dack: on %0d, silent %0d, left %0d, wants %0d", op, dut.u_dsp.dsp.dma.on,
            dut.u_dsp.dsp.dma.silent, dut.u_dsp.dsp.dma.left, (k == 0) ? 9 : 4));
      mem_hold = 1'b0;
      dsp_reset();
      outb(16'h000A, 8'h05);
    end
    check(dut.u_dsp.tc == 8'd45, $sformatf("the DSP's reset: TC %0d, wants 45", dut.u_dsp.tc));
    // 14 with a block's last byte: the old block's IRQ, then the new block's
    dsp_w(8'h40);
    dsp_w(8'hF0);
    mem_hold = 1'b1;
    dma1(32'h12_0900, 5, 1'b0);
    n0 = popped.size();
    dsp_w(8'h14);
    dsp_w(8'h00);
    dsp_w(8'h00);
    dsp_w(8'h14);
    dsp_w(8'h03);
    io_at(16'h022C, 1'b1, 8'h00, AT_DACK);
    check(n_cmd_dack == 3, "14 on the last byte: it missed the dack");
    check(dut.u_dsp.dsp.dma.on && (dut.u_dsp.dsp.dma.left == 16'd3) && dut.u_dsp.irq, $sformatf(
          "14 on the last byte: on %0d, left %0d, IRQ %0d; wants 1, 3, 1", dut.u_dsp.dsp.dma.on,
          dut.u_dsp.dsp.dma.left, dut.u_dsp.irq));
    mem_hold = 1'b0;
    inb(16'h022E, q);
    us(5 * 16 + 40);
    irq_check(1'b1, "14 on the last byte: its own block's IRQ");
    check(popped.size() - n0 == 5, $sformatf("14 on the last byte: %0d bytes, wants 1 + 4",
                                             popped.size() - n0));
    inb(16'h022E, q);
    // 80 with 80's last byte of silence: the same
    dsp_w(8'h80);
    dsp_w(8'h00);
    dsp_w(8'h00);
    dsp_w(8'h80);
    dsp_w(8'h03);
    io_at(16'h022C, 1'b1, 8'h00, AT_SIL);
    check(n_cmd_sil == 1, "80 on 80's last byte: it missed the byte");
    check(dut.u_dsp.dsp.dma.on && dut.u_dsp.dsp.dma.silent && (dut.u_dsp.dsp.dma.left == 16'd3) &&
          dut.u_dsp.irq, $sformatf(
          "80 on 80's last byte: on %0d, left %0d, IRQ %0d; wants 1, 3, 1", dut.u_dsp.dsp.dma.on,
          dut.u_dsp.dsp.dma.left, dut.u_dsp.irq));
    inb(16'h022E, q);
    us(4 * 16 + 20);
    irq_check(1'b1, "80 on 80's last byte: its own IRQ");
    inb(16'h022E, q);
    // +E read with a block's last byte: the new IRQ stays
    mem_hold = 1'b1;
    dma1(32'h12_0a00, 1, 1'b0);
    dsp_w(8'h14);
    dsp_w(8'h00);
    dsp_w(8'h00);
    io_at(16'h022E, 1'b0, 8'h00, AT_DACK);
    check(n_stat_dack == 1, "+E read: it missed the dack");
    check(dut.u_dsp.irq == 1'b1, "+E read with a block's last byte: its IRQ lost");
    inb(16'h022E, q);
    // the DSP's reset with a block's last byte: no IRQ, nothing starts
    for (int k = 0; k < 2; k++) begin
      mem_hold = 1'b1;
      dsp_w(8'h40);
      dsp_w(8'hF0);
      dsp_w(8'h48);
      dsp_w(8'h00);
      dsp_w(8'h00);
      dma1(32'h12_0a00, 2, k == 1);
      dsp_w((k == 0) ? 8'h14 : 8'h1C);
      if (k == 0) begin
        dsp_w(8'h00);
        dsp_w(8'h00);
      end
      else begin  // a 14 waits for the auto-init block's end
        dsp_w(8'h14);
        dsp_w(8'h00);
        dsp_w(8'h00);
      end
      io_at(16'h0226, 1'b1, 8'h01, AT_DACK);
      check(n_rst_dack == k + 1, "reset: it missed the dack");
      check(!dut.u_dsp.irq && !dut.u_dsp.dsp.dma.on, $sformatf(
            "%s: a reset with its last byte: IRQ %0d, on %0d; wants 0, 0",
            (k == 0) ? "14" : "1C then 14", dut.u_dsp.irq, dut.u_dsp.dsp.dma.on));
      check(dut.u_dsp.tc == 8'd45, "a reset with a byte: TC not 45");
      mem_hold = 1'b0;
      us(3);
      outb(16'h0226, 8'h00);
      dsp_r(q);
      check(q == 8'hAA, $sformatf("a reset with a byte: %02x, wants aa", q));
      outb(16'h000A, 8'h05);
    end
    // the 8237: the address written in the clock of a byte's read
    mem_hold = 1'b1;
    dma1(32'h12_0b00, 4, 1'b0);
    dsp_w(8'h14);
    dsp_w(8'h03);
    dsp_w(8'h00);
    outb(16'h000C, 8'h00);
    io_at(16'h0002, 1'b1, 8'h40, AT_RDY);
    check(n_wr_rdy == 1, "8237: the write missed the read's rdy");
    outb(16'h000A, 8'h05);
    outb(16'h000C, 8'h00);
    inb(16'h0002, q);
    inb(16'h0002, q2);
    mem_hold = 1'b0;
    check({q2, q} == 16'h0B40, $sformatf(
          "8237: the address written with a byte: %02x%02x, wants 0b40 (the byte, then the write)",
          q2, q));
    dsp_reset();

    $display("tb_sb_card: %0d checks, %0d bytes through the DAC, %0d OPL3 data writes, %0d errors",
             checks, popped.size(), fm_writes, errors);
    $display("%s: tb_sb_card", (errors == 0 && checks > 100) ? "PASS" : "FAIL");
    $finish;
  end

  initial begin : watchdog
    #(20ms);
    $display("ERROR: timeout");
    $display("FAIL: tb_sb_card");
    $finish;
  end

endmodule : tb_sb_card

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
