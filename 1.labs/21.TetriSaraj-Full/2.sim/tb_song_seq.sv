// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 21: song_seq and opl_share, alone. A song from make_card.py plays; a
// CPU writes other OPL3 registers all the time, its two halves apart by
// random gaps. A model of the card keeps one register number, as the chip.
//
//   - the sequencer's writes: seq_ref.py's, each in its ms
//   - the CPU's writes: each in the register it meant
//   - a pause: every key up, the song's time stands still; then it goes on
//   - a new song: the old one's keys up, then from its start
//   - the end without a loop: ended, every key up
//   - a memory that once takes 600 ms: the events it held up come at once, the
//     later ones in their ms
//
// The clock's ms are short here (MS_CLKS clocks), so a song is quick.
//==========================================================================

module tb_song_seq #(
    parameter string HEX  = "song.hex",
    parameter string REF  = "song.ref",
    parameter int    SEED = 1
);
  import soc_pkg::*;

  localparam int US_CLKS = 4;  // clocks between two tick_1us: 108 on the board
  localparam int CARD_CLKS = 40;  // the card's answer

  logic clk = 1'b0;
  logic arst_n = 1'b1;
  logic tick_1us = 1'b0;

  always #4.63ns clk = ~clk;

  soc_if b_seq (
      .arst_n (arst_n),
      .clk    (clk)
  );
  soc_if b_mem (
      .arst_n (arst_n),
      .clk    (clk)
  );
  soc_if b_cpu (
      .arst_n (arst_n),
      .clk    (clk)
  );
  soc_if b_card (
      .arst_n (arst_n),
      .clk    (clk)
  );

  logic opl_vld, opl_rdy;
  logic [8:0] opl_reg;
  logic [7:0] opl_dat;

  song_seq dut (
      .bus      (b_seq),
      .mem      (b_mem),
      .tick_1us (tick_1us),
      .opl_vld  (opl_vld),
      .opl_rdy  (opl_rdy),
      .opl_reg  (opl_reg),
      .opl_dat  (opl_dat)
  );

  opl_share u_share (
      .cpu     (b_cpu),
      .card    (b_card),
      .seq_vld (opl_vld),
      .seq_rdy (opl_rdy),
      .seq_reg (opl_reg),
      .seq_dat (opl_dat)
  );

  int errors = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      errors++;
      if (errors <= 10) begin
        $display("ERROR %t: %s", $realtime, what);
      end
    end
  endtask

  int us_cnt = 0;

  always @(posedge clk) begin : _tick
    us_cnt   <= (us_cnt == US_CLKS - 1) ? 0 : us_cnt + 1;
    tick_1us <= (us_cnt == US_CLKS - 1);
  end : _tick

  //--------------------------------------
  // The song's memory: an answer after 3 to 30 clocks
  //--------------------------------------
  logic [31:0] song[8192];
  int mem_left = 0;
  bit slow = 1'b0;  // the next answer takes SLOW_MS
  bit slow_now = 1'b0;  // ... this one: set at its start
  int slow_end = 0;  // ... the song's ms when it came
  localparam int SLOW_MS = 600;

  always @(posedge clk) begin : _mem
    b_mem.rdy <= 1'b0;
    if ((b_mem.vld === 1'b1) && (b_mem.rdy !== 1'b1)) begin
      if (mem_left == 0) begin
        mem_left <= slow ? SLOW_MS * 1000 * US_CLKS : $urandom_range(3, 30);
        slow_now <= slow;
        if (slow) begin
          slow <= 1'b0;
        end
      end
      else if (mem_left == 1) begin
        mem_left  <= 0;
        b_mem.rdy <= 1'b1;
        check(b_mem.we === 4'h0, "the sequencer writes the SDRAM");
        b_mem.rdat <= song[b_mem.addr[14:2]];
        if (slow_now) begin
          slow_now <= 1'b0;
          slow_end <= int'(dut.now);
        end
      end
      else begin
        mem_left <= mem_left - 1;
      end
    end
  end : _mem

  //--------------------------------------
  // The card: one register number, then the data. Who wrote: by the
  // register, the CPU keeps to 60 to 7f, bank 1
  //--------------------------------------
  typedef struct {
    int ms;
    int r;
    int d;
  } write_t;

  write_t want[$], got[$];
  int cpu_want[$], cpu_got[$];
  logic [8:0] num = '0;
  int card_left = 0;

  always @(posedge clk) begin : _card
    logic [15:0] p;
    b_card.rdy <= 1'b0;
    if ((b_card.vld === 1'b1) && (b_card.rdy !== 1'b1)) begin
      if (card_left == 0) begin
        card_left <= CARD_CLKS;
      end
      else if (card_left == 1) begin
        card_left   <= 0;
        b_card.rdy  <= 1'b1;
        b_card.rdat <= 32'h5A;
        p = b_card.addr[17:2];
        if ((b_card.we != '0) && (p[15:2] == 14'h88)) begin
          if (p[0] == 1'b0) begin
            num <= {p[1], b_card.wdat[7:0]};
          end
          else begin
            check(p[1] === num[8], "the data's port is of the other bank");
            if (num[8:5] == 4'b1011) begin
              cpu_got.push_back(int'({num, b_card.wdat[7:0]}));
            end
            else begin
              got.push_back('{int'(dut.now), int'(num), int'(b_card.wdat[7:0])});
            end
          end
        end
      end
      else begin
        card_left <= card_left - 1;
      end
    end
  end : _card

  //--------------------------------------
  // The CPU on the card: OPL3 writes, now and then another port
  //--------------------------------------
  bit cpu_go = 1'b0, cpu_idle = 1'b1;

  task automatic io(input int port, input int d, input bit wr);
    b_cpu.vld  <= 1'b1;
    b_cpu.addr <= {4'h5, 10'h0, 16'(port)};
    b_cpu.we   <= wr ? 4'hF : 4'h0;
    b_cpu.wdat <= 32'(d);
    do @(posedge clk); while (b_cpu.rdy !== 1'b1);
    b_cpu.vld <= 1'b0;
    if (!wr) begin
      check(b_cpu.rdat === 32'h5A, "the CPU's read");
    end
    repeat ($urandom_range(1, 200)) @(posedge clk);
  endtask

  initial begin
    b_cpu.vld  = 1'b0;
    b_cpu.addr = '0;
    b_cpu.we   = '0;
    b_cpu.wdat = '0;
    forever begin
      int r, d;
      @(posedge clk);
      if (cpu_go) begin
        cpu_idle = 1'b0;
        r = $urandom_range('h160, 'h17F);
        d = $urandom_range(0, 255);
        io('h222, r & 'hFF, 1'b1);
        if ($urandom_range(0, 3) == 0) begin
          io('h22E, 0, 1'b0);
        end
        cpu_want.push_back(r << 8 | d);
        io('h223, d, 1'b1);
        cpu_idle = 1'b1;
      end
    end
  end

  //--------------------------------------
  // The sequencer's registers
  //--------------------------------------
  task automatic seq(input int at, input logic [31:0] d, input bit wr, output logic [31:0] q);
    b_seq.vld  <= 1'b1;
    b_seq.addr <= 30'(at >> 2);
    b_seq.we   <= wr ? 4'hF : 4'h0;
    b_seq.wdat <= d;
    do @(posedge clk); while (b_seq.rdy !== 1'b1);
    q = b_seq.rdat;
    b_seq.vld <= 1'b0;
    @(posedge clk);
  endtask

  // the writes so far: the reference's from i0 on, shifted by ms0
  task automatic compare(input int i0, input int n, input string what);
    check(got.size() >= n, $sformatf("%s: %0d writes, not %0d", what, got.size(), n));
    for (int i = 0; i < n && i < got.size(); i++) begin
      if (got[i].r != want[i0+i].r || got[i].d != want[i0+i].d ||
          (got[i].ms - want[i0+i].ms > 1 && got[i].ms > slow_end + 2) || got[i].ms < want[i0+i].ms) begin
        check(0, $sformatf("%s: write %0d: %0d ms, %03x = %02x; the reference %0d ms, %03x = %02x",
                           what, i, got[i].ms, got[i].r, got[i].d, want[i0+i].ms, want[i0+i].r,
                           want[i0+i].d));
        return;
      end
    end
  endtask

  // song_seq's state between two events: no write of its own in flight
  localparam logic [2:0] SEQ_REST = 3'd0;

  function automatic int keys_now();
    int k = 0;
    foreach (got[i]) begin
      if (got[i].r >= 'hB0 && got[i].r <= 'hB8) begin
        k[got[i].r-'hB0] = (got[i].d & 'h20) != 0;
      end
    end
    return k;
  endfunction

  initial begin : tests
    logic [31:0] q;
    int fd, n, n_all, t_pause, rnd;
    write_t w;
    rnd = $urandom(SEED);
    b_seq.vld  = 1'b0;
    b_seq.addr = '0;
    b_seq.we   = '0;
    b_seq.wdat = '0;
    $readmemh(HEX, song);
    fd = $fopen(REF, "r");
    while ($fscanf(fd, "%d %h %h", w.ms, w.r, w.d) == 3) begin
      want.push_back(w);
    end
    $fclose(fd);
    n_all = want.size();
    if (n_all < 50) begin
      $fatal(1, "tb_song_seq: no reference in %s", REF);
    end
    #1ns arst_n <= 1'b0;
    repeat (8) @(posedge clk);
    arst_n <= 1'b1;
    repeat (8) @(posedge clk);
    cpu_go = 1'b1;

    //--- a song, to its end, no loop
    seq(4, 32'h1, 1'b1, q);
    seq(0, 32'h0010_0000, 1'b1, q);
    do seq(8, '0, 1'b0, q); while (q[31] !== 1'b1);
    repeat (500) @(posedge clk);
    compare(0, n_all, "a song");
    check(got.size() == n_all && keys_now() == 0, "a song: the end");
    seq(8, '0, 1'b0, q);
    check(q[24:16] === 9'h0, "status: a key on after the end");
    $display("tb_song_seq: a song: %0d writes, %0d ms, the CPU's %0d", got.size(), q[15:0],
             cpu_got.size());

    //--- again, a pause in a note, then on; a new song in another note
    got.delete();
    seq(0, 32'h0010_0000, 1'b1, q);
    do seq(8, '0, 1'b0, q); while (q[15:0] < 16'd700 || q[24:16] == 9'h0);
    seq(4, 32'h0, 1'b1, q);
    // the write in flight ends, then a key-off per key on
    for (int i = 0; i < 20_000 && !(dut.state == SEQ_REST && dut.keys == '0); i++) begin
      @(posedge clk);
    end
    seq(8, '0, 1'b0, q);
    t_pause = int'(q[15:0]);
    n = got.size();
    check(keys_now() == 0 && q[24:16] === 9'h0, "a pause: a key stays on");
    repeat (100_000) @(posedge clk);
    seq(8, '0, 1'b0, q);
    check(int'(q[15:0]) == t_pause && got.size() == n, "a pause: the song goes on");
    seq(4, 32'h3, 1'b1, q);
    do seq(8, '0, 1'b0, q); while (int'(q[15:0]) < t_pause + 1500 || q[24:16] == 9'h0);
    // after the pause: the reference's writes, those of the pause left out
    while (got.size() > 0 && !(got[0].ms >= t_pause + 1)) begin
      void'(got.pop_front());
    end
    n = 0;
    while (want[n].ms < t_pause + 1) begin
      n++;
    end
    compare(n, got.size() - 2, "after the pause");
    $display("tb_song_seq: a pause at %0d ms, then %0d writes", t_pause, got.size());

    seq(0, 32'h0010_0000, 1'b1, q);
    // the old song's write in flight ends first: the log starts after it
    wait (dut.state == SEQ_REST);
    got.delete();
    // the old song's keys go up, then the new song starts
    wait (dut.restart == 1'b0);
    n = 0;
    while (got.size() > 0 && got[0].r >= 'hB0 && got[0].r <= 'hB8) begin
      check((got[0].d & 'h20) == 0, "a new song: not a key off first");
      void'(got.pop_front());
      n++;
    end
    check(n > 0, "a new song: the old one's key stays on");
    //--- to the loop, and into the song again
    do seq(8, '0, 1'b0, q); while (int'(q[15:0]) < want[n_all-1].ms + 1200);
    n = got.size();
    check(n > n_all + 20, "the loop: the song is over");
    for (int i = n_all; i < n; i++) begin
      w    = want[i-n_all];
      w.ms = w.ms + loop_ms();
      want.push_back(w);
    end
    compare(0, n, "the loop");
    $display("tb_song_seq: a loop: %0d writes", n);

    //--- one answer of the memory far too late
    seq(0, 32'h0010_0000, 1'b1, q);
    repeat (2000) @(posedge clk);
    seq(0, 32'h0010_0000, 1'b1, q);
    // a write the old start began still ends: the log starts at the restart
    wait (dut.restart == 1'b0);
    got.delete();
    do seq(8, '0, 1'b0, q); while (q[15:0] < 16'd700 || q[24:16] == 9'h0);
    slow = 1'b1;
    do seq(8, '0, 1'b0, q); while (int'(q[15:0]) < 4000);
    while (got.size() > 0 && got[0].ms > 700) begin
      void'(got.pop_front());  // the old song's keys, up
    end
    n = 0;
    foreach (got[i]) begin
      n += (i < n_all && got[i].ms > want[i].ms + 1);
    end
    check(n > 0, "a slow memory: nothing was late");
    compare(0, got.size(), "a slow memory");
    $display("tb_song_seq: a slow memory, to %0d ms: %0d writes late, %0d in all", slow_end, n,
             got.size());
    slow_end = 0;

    cpu_go = 1'b0;
    repeat (2000) @(posedge clk);
    wait (cpu_idle);
    check(cpu_got.size() == cpu_want.size() && cpu_got.size() > 1000,
          $sformatf("the CPU's writes: %0d of %0d", cpu_got.size(), cpu_want.size()));
    foreach (cpu_want[i]) begin
      if (i < cpu_got.size() && cpu_got[i] != cpu_want[i]) begin
        check(0, $sformatf("the CPU's write %0d: %05x, it meant %05x", i, cpu_got[i], cpu_want[i]));
        break;
      end
    end
    $display("%s: tb_song_seq, %0d errors", errors == 0 ? "PASS" : "FAIL", errors);
    $finish;
  end

  // the song's length: the waits of its events
  function automatic int loop_ms();
    int t = 0;
    for (int i = 0; i < 8192; i++) begin
      t += int'(song[i][31:20]);
      if (song[i][19:18] == 2'd3) begin
        break;
      end
    end
    return t;
  endfunction

  initial begin : watchdog
    #(3s);
    $display("FAIL: tb_song_seq: timeout");
    $finish;
  end

endmodule : tb_song_seq

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 21: TetriSaraj, the full game
// -----------------------------------------------------------------------------
