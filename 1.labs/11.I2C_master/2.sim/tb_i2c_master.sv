// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// i2c_master alone (eduSOC's, with its CSR and i2c_engine), at 100 and
// 400 kHz: two copies side by side, each with its own slave. The bench
// plays the firmware: it writes and reads the CSR fields as
// 4.sw/drivers/i2c.c does (wait for cmd_ready, write cmd, wait for
// tx_ready, write tx, read rx until valid, wait until busy falls).
//
// The slave (i2c_slave_check) is a small memory at 0x50, as an EEPROM or a
// monitor's EDID: a write sets its pointer, then stores bytes; a read goes
// on from the pointer. It knows the I2C specification (NXP UM10204), not
// i2c_master's insides, and checks the master against it:
//   - SCL low >= tLOW, SCL high >= tHIGH, the SCL period >= 1 / f_SCL
//   - a START's hold (tHD;STA), a repeated START's setup (tSU;STA), a
//     STOP's setup (tSU;STO), the bus free time between a STOP and a START
//     (tBUF)
//   - SDA from the master: changes only while SCL is low, after SCL fell
//     (a hold > 0) and early enough (tVD;DAT); steady tSU;DAT before SCL
//     rises
//   - START and STOP only where they may be: on a free bus, or after a
//     byte's ACK bit; never while it sends a byte the master ACKed
// It logs what it sees, "S a0 A 10 A Sr a1 A 11 N P", and the bench
// compares the log with what each test must put on the bus.
//
// The tests, at each speed:
//   1. write 3 bytes (write_multiple, stop)
//   2. read them back: the offset, a repeated START, 3 reads, NACK, STOP
//   3. a wrong address: no ACK; missed_ack, for a write and for a read
//   4. the CSR's other paths: a read ended by a stop alone; a read, then a
//      write (NACK, repeated START); write with a forced START; write on
//      to the same address with no new START
//   5. clock stretching: the slave holds SCL low after every ACK bit for 3
//      x tLOW; the same reads must come back, with the same timing
//   6. another master: it holds the bus (a START, SCL low, a STOP) while
//      ours is told to write; ours must not touch a line until tBUF after
//      the other's STOP
//   7. a stuck bus: a device holds SDA low; ours clears the bus after 25
//      ms (9 clocks, a STOP), then writes
//   8. a device holds SCL low: ours gives up after 25 ms (missed_ack)
//   9. the slave holds SCL low 30 ms in a byte: ours gives it up; the
//      next write clears the bus first
//
// TRACE=1 (the 100 kHz copy): edid_read.csv, the bus while the master
// reads 2 bytes from offset 0 (test 0); stretch.csv, test 5's first byte.
// Columns: t_ns, then SCL and SDA, each as the line, the master's pull and
// the slave's pull (1: pulls low).
//==========================================================================

module i2c_slave_check #(
    parameter logic [6:0] ADDR = 7'h50,
    parameter int         KHZ  = 100
) (
    inout wire  scl,
    inout wire  sda,
    input logic en  // the master is out of reset: check from here on
);
  // the spec's times, standard mode (100 kHz) or fast mode (400 kHz)
  localparam bit FAST = (KHZ == 400);
  localparam realtime T_LOW = FAST ? 1.3us : 4.7us;
  localparam realtime T_HIGH = FAST ? 0.6us : 4.0us;
  localparam realtime T_PERIOD = FAST ? 2.5us : 10us;
  localparam realtime T_HD_STA = FAST ? 0.6us : 4.0us;
  localparam realtime T_SU_STA = FAST ? 0.6us : 4.7us;
  localparam realtime T_SU_STO = FAST ? 0.6us : 4.0us;
  localparam realtime T_BUF = FAST ? 1.3us : 4.7us;
  localparam realtime T_SU_DAT = FAST ? 100ns : 250ns;
  localparam realtime T_VD_DAT = FAST ? 0.9us : 3.45us;
  localparam realtime T_OUT = 300ns;  // our SDA changes this long after SCL falls

  typedef enum {
    IDLE,      // the bus is free
    ADDR_IN,   // the address byte comes in
    BYTE_IN,   // a byte written to us
    ACK_OUT,   // we ACK
    BYTE_OUT,  // a byte we send
    ACK_IN,    // the master's ACK or NACK
    NACKED,    // the master said NACK: wait for its STOP or START
    IGNORE     // another device's address: wait for a STOP or START
  } st_t;

  logic [7:0] mem[256];
  logic [7:0] ptr = '0;
  logic [7:0] sh = '0;
  int         nbit = 0;
  bit         rw = 1'b0;  // 1: the master reads
  bit         first = 1'b0;  // the next byte written is the pointer
  bit         mack = 1'b0;  // the master's ACK
  st_t        st = IDLE;
  logic       scl_o = 1'b1;  // 0: we pull the line low
  logic       sda_o = 1'b1;

  assign scl = scl_o ? 1'bz : 1'b0;
  assign sda = sda_o ? 1'bz : 1'b0;

  int    stretch_ns = 0;  // the bench: hold SCL low this long after each ACK bit
  bit    clearing = 1'b0;  // the bench: a bus clear comes; until its STOP, one may end a byte
  int    n_stretch = 0;
  string log = "";
  int    errors = 0;

  realtime t_rise = -1us, t_fall = -1us, t_start = -1us, t_stop = -1us;
  realtime t_own = -1us;  // our last SDA change
  realtime t_msda = -1us;  // the master's last SDA change
  bit after_start = 1'b0;

  task automatic fail(input string what);
    errors++;
    if (errors <= 10) begin
      $display("ERROR %t i2c_slave_check %0d kHz: %s", $realtime, KHZ, what);
    end
  endtask

  task automatic at_least(input string what, input realtime t, input realtime min);
    if (t < min) begin
      fail($sformatf("%s %0.3f us, at least %0.3f us", what, t / 1us, min / 1us));
    end
  endtask

  task automatic say(input string s);
    log = (log == "") ? s : {log, " ", s};
  endtask

  task automatic set_sda(input logic v);
    if (v != sda_o) begin
      t_own = $realtime;
    end
    sda_o = v;
  endtask

  // a START or a STOP may come on a free bus, after a NACK, or in place of
  // the first bit of a byte written to us: while SCL is high in that bit
  function automatic bit may_frame();
    return clearing || (st == IDLE) || (st == NACKED) || (st == IGNORE) ||
        (((st == BYTE_IN) || (st == ADDR_IN)) && (nbit <= 1));
  endfunction

  // the next byte out of the memory
  task automatic load_byte();
    sh   = mem[ptr];
    ptr  = ptr + 8'd1;
    nbit = 0;
    st   = BYTE_OUT;
    say($sformatf("%02x", sh));
    set_sda(sh[7]);
  endtask

  // the bus at the start of the checks: idle
  always @(posedge en) begin
    if (scl !== 1'b1 || sda !== 1'b1) begin
      fail($sformatf("the bus not idle after the reset: SCL %b, SDA %b", scl, sda));
    end
  end

  //--------------------------------------
  // SDA: a START, a STOP, or the master's data
  //--------------------------------------
  always @(negedge sda) begin
    if (en && scl === 1'b1) begin  // a START
      if (!may_frame()) begin
        fail($sformatf("a START inside a byte (state %s, bit %0d)", st.name(), nbit));
      end
      if (st != IDLE) begin
        at_least("repeated START setup (tSU;STA)", $realtime - t_rise, T_SU_STA);
        say("Sr");
      end
      else begin
        if (t_stop >= 0) begin
          at_least("bus free time (tBUF)", $realtime - t_stop, T_BUF);
        end
        say("S");
      end
      t_start     = $realtime;
      after_start = 1'b1;
      st          = ADDR_IN;
      nbit        = 0;
      set_sda(1'b1);
    end
  end

  always @(posedge sda) begin
    if (en && scl === 1'b1 && t_rise >= 0) begin  // a STOP
      if (st == IDLE) begin
        fail("a STOP on a free bus");
      end
      else if (!may_frame()) begin
        fail($sformatf("a STOP inside a byte (state %s, bit %0d)", st.name(), nbit));
      end
      at_least("STOP setup (tSU;STO)", $realtime - t_rise, T_SU_STO);
      say("P");
      t_stop = $realtime;
      st     = IDLE;
      clearing = 1'b0;  // the bus clear ends with its STOP
      set_sda(1'b1);
    end
  end

  // the master's data: after SCL fell, and soon enough
  always @(sda) begin
    if (en && scl === 1'b0 && $realtime != t_own) begin
      t_msda = $realtime;
      if ($realtime <= t_fall) begin
        fail("SDA changed as SCL fell: no hold time");
      end
      if ($realtime - t_fall > T_VD_DAT) begin
        fail($sformatf("SDA changed %0.3f us after SCL fell, at most %0.3f us (tVD;DAT)",
                       ($realtime - t_fall) / 1us, T_VD_DAT / 1us));
      end
    end
  end

  //--------------------------------------
  // SCL rises: the timing of the low phase; read the bit
  //--------------------------------------
  always @(posedge scl) begin
    if (en && scl === 1'b1) begin
      if (t_fall >= 0) begin
        at_least("SCL low (tLOW)", $realtime - t_fall, T_LOW);
        if (t_msda > t_fall) begin
          at_least("SDA setup (tSU;DAT)", $realtime - t_msda, T_SU_DAT);
        end
      end
      if (t_rise >= 0 && t_fall > t_rise && st != IDLE) begin
        at_least("SCL period", $realtime - t_rise, T_PERIOD);
      end
      t_rise = $realtime;
      unique case (st)
        ADDR_IN, BYTE_IN: begin
          sh = {sh[6:0], sda === 1'b1};
          nbit++;
        end
        BYTE_OUT: nbit++;
        ACK_IN: mack = (sda === 1'b0);
        default: ;
      endcase
    end
  end

  //--------------------------------------
  // SCL falls: the timing of the high phase; the next bit, after T_OUT
  //--------------------------------------
  always @(negedge scl) begin
    if (en && scl === 1'b0) begin
      bit ack_end;
      at_least("SCL high (tHIGH)", $realtime - t_rise, T_HIGH);
      if (after_start) begin
        at_least("START hold (tHD;STA)", $realtime - t_start, T_HD_STA);
      end
      after_start = 1'b0;
      t_fall      = $realtime;
      ack_end     = (st == ACK_OUT) || (st == ACK_IN);
      if (ack_end && stretch_ns > 0) begin
        scl_o = 1'b0;  // clock stretching: we hold SCL low too
        n_stretch++;
      end
      #(T_OUT);
      unique case (st)
        ADDR_IN: begin
          if (nbit == 8) begin
            say($sformatf("%02x", sh));
            if (sh[7:1] == ADDR) begin
              rw    = sh[0];
              first = ~sh[0];
              st    = ACK_OUT;
              set_sda(1'b0);
              say("A");
            end
            else begin
              st = IGNORE;
              say("N");
            end
          end
        end
        BYTE_IN: begin
          if (nbit == 8) begin
            say($sformatf("%02x", sh));
            if (first) begin
              ptr = sh;
            end
            else begin
              mem[ptr] = sh;
              ptr      = ptr + 8'd1;
            end
            first = 1'b0;
            st    = ACK_OUT;
            set_sda(1'b0);
            say("A");
          end
        end
        ACK_OUT: begin
          set_sda(1'b1);
          nbit = 0;
          if (rw) begin
            load_byte();
          end
          else begin
            st = BYTE_IN;
          end
        end
        BYTE_OUT: begin
          if (nbit == 8) begin
            set_sda(1'b1);
            st = ACK_IN;
          end
          else begin
            set_sda(sh[7-nbit]);
          end
        end
        ACK_IN: begin
          say(mack ? "A" : "N");
          if (mack) begin
            load_byte();
          end
          else begin
            st = NACKED;
          end
        end
        default: ;
      endcase
      if (ack_end && stretch_ns > 0) begin
        #(stretch_ns * 1ns - T_OUT);
        scl_o = 1'b1;
      end
    end
  end
endmodule : i2c_slave_check

//==========================================================================
// One copy: i2c_master at KHZ, its slave, and the tests
//==========================================================================

module i2c_master_check
  import csr_pkg::*;
#(
    parameter int KHZ   = 100,
    parameter bit TRACE = 1'b0
) (
    input  logic clk,
    input  logic arst_n,
    output int   errors,
    output bit   finished
);
  localparam realtime T_LOW = (KHZ == 400) ? 1.5us : 5.0us;  // i2c_pkg's

  wire scl, sda;
  pullup (scl);
  pullup (sda);

  // another master (test 6): pulls the lines low or lets them go
  localparam realtime T_BUF = (KHZ == 400) ? 1.3us : 4.7us;  // the spec's
  logic other_scl = 1'b1;
  logic other_sda = 1'b1;
  bit   other_on = 1'b0;  // from its START to tBUF after its STOP
  int   n_clash = 0;  // ours pulled a line low meanwhile

  assign scl = other_scl ? 1'bz : 1'b0;
  assign sda = other_sda ? 1'bz : 1'b0;

  always @(dut.u_engine.scl_o or dut.u_engine.sda_o or other_on) begin
    if (other_on && ((dut.u_engine.scl_o == 1'b0) || (dut.u_engine.sda_o == 1'b0))) begin
      n_clash++;
    end
  end

  csr__out_t     from_csr;
  csr__i2c__in_t to_csr;
  logic          en = 1'b0;

  i2c_master #(
      .I2C_KHZ (KHZ)
  ) dut (
      .arst_n   (arst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (to_csr),
      .scl      (scl),
      .sda      (sda)
  );

  i2c_slave_check #(
      .ADDR (7'h50),
      .KHZ  (KHZ)
  ) u_slave (
      .scl (scl),
      .sda (sda),
      .en  (en)
  );

  int n_errors = 0;

  task automatic check(input bit ok, input string what);
    if (!ok) begin
      n_errors++;
      $display("ERROR %t %0d kHz: %s", $realtime, KHZ, what);
    end
  endtask

  //--------------------------------------
  // The pins for the drawings
  //--------------------------------------
  int fd = 0;

  always @(scl or sda or dut.u_engine.scl_o or dut.u_engine.sda_o or u_slave.scl_o or
           u_slave.sda_o) begin
    if (fd != 0) begin
      $fwrite(fd, "%0.1f,%b,%b,%b,%b,%b,%b\n", $realtime / 1ns, scl === 1'b1,
              ~dut.u_engine.scl_o, ~u_slave.scl_o, sda === 1'b1, ~dut.u_engine.sda_o,
              ~u_slave.sda_o);
    end
  end

  task automatic trace_on(input string name);
    if (TRACE) begin
      fd = $fopen(name, "w");
      $fwrite(fd, "t_ns,scl,scl_m,scl_s,sda,sda_m,sda_s\n");
    end
  endtask

  task automatic trace_off();
    if (fd != 0) begin
      $fclose(fd);
      fd = 0;
    end
  endtask

  //--------------------------------------
  // The firmware: the CSR fields, as 4.sw/drivers/i2c.c uses them. The
  // bench writes and reads between the clock edges
  //--------------------------------------
  task automatic csr_cmd(input logic [6:0] addr, input bit start, input bit read, input bit write,
                         input bit write_multiple, input bit stop);
    do begin
      @(negedge clk);
    end while (to_csr.status.cmd_ready.next !== 1'b1);
    from_csr.i2c.cmd.addr.value           = addr;
    from_csr.i2c.cmd.start.value          = start;
    from_csr.i2c.cmd.read.value           = read;
    from_csr.i2c.cmd.write.value          = write;
    from_csr.i2c.cmd.write_multiple.value = write_multiple;
    from_csr.i2c.cmd.stop.value           = stop;
    @(negedge clk);
    from_csr.i2c.cmd_trigger.write.value = 1'b1;  // a clock after the write
    @(negedge clk);
    from_csr.i2c.cmd_trigger.write.value = 1'b0;
  endtask

  task automatic csr_tx(input logic [7:0] b, input bit last);
    do begin
      @(negedge clk);
    end while (to_csr.status.tx_ready.next !== 1'b1);
    from_csr.i2c.tx.data.value = b;
    from_csr.i2c.tx.last.value = last;
    @(negedge clk);
    from_csr.i2c.tx_trigger.write.value = 1'b1;
    @(negedge clk);
    from_csr.i2c.tx_trigger.write.value = 1'b0;
  endtask

  // read rx until it holds a byte; each read takes what it holds
  task automatic csr_rx(output logic [7:0] b, output bit last);
    bit valid;
    do begin
      repeat (4) @(negedge clk);
      valid                          = to_csr.rx.valid.next;
      b                              = to_csr.rx.data.next;
      last                           = to_csr.rx.last.next;
      from_csr.i2c.rx.data.swacc     = 1'b1;
      @(negedge clk);
      from_csr.i2c.rx.data.swacc     = 1'b0;
    end while (valid !== 1'b1);
  endtask

  // wait until busy falls; 1: a device did not ACK
  task automatic csr_done(output bit nacked);
    do begin
      @(negedge clk);
    end while (to_csr.status.busy.next !== 1'b0);
    nacked = to_csr.status.missed_ack.next;
  endtask

  task automatic i2c_write(input logic [6:0] addr, input logic [7:0] bytes[$], input bit stop,
                           output bit nacked);
    csr_cmd(addr, 1'b0, 1'b0, 1'b0, 1'b1, stop);
    foreach (bytes[i]) begin
      csr_tx(bytes[i], i == bytes.size() - 1);
    end
    csr_done(nacked);
  endtask

  task automatic i2c_read(input logic [6:0] addr, input int n, output logic [7:0] bytes[$],
                          output bit nacked);
    logic [7:0] b;
    bit last, x;
    bytes  = {};
    nacked = 1'b0;
    for (int i = 0; i < n; i++) begin
      csr_cmd(addr, 1'b0, 1'b1, 1'b0, 1'b0, i == n - 1);
      csr_rx(b, last);
      check(last == (i == n - 1), $sformatf("read byte %0d: rx.last %b", i, last));
      bytes.push_back(b);
      csr_done(x);
      nacked |= x;
    end
  endtask

  //--------------------------------------
  // One test: what it must put on the bus
  //--------------------------------------
  task automatic bus_was(input string test, input string want);
    check(u_slave.log == want, $sformatf("%s: the bus\n    %s\n  want\n    %s", test, u_slave.log,
                                         want));
    u_slave.log = "";
  endtask

  function automatic string hex(input logic [7:0] b);
    return $sformatf("%02x", b);
  endfunction

  function automatic string bytes_str(input logic [7:0] b[$]);
    string s = "";
    foreach (b[i]) begin
      s = {s, (i == 0) ? "" : " ", hex(b[i])};
    end
    return s;
  endfunction

  task automatic got(input string test, input logic [7:0] b[$], input logic [7:0] want[$]);
    bit same = (b.size() == want.size());
    foreach (b[i]) begin
      if (same && b[i] !== want[i]) begin
        same = 1'b0;
      end
    end
    check(same, $sformatf("%s: read %s, want %s", test, bytes_str(b), bytes_str(want)));
  endtask

  initial begin : tests
    logic [7:0] b[$];
    logic [7:0] m[256];
    bit         nacked;

    from_csr = '0;
    finished = 1'b0;
    // the slave's memory: an EDID header first, then a pattern
    for (int i = 0; i < 256; i++) begin
      m[i] = (i == 0 || i == 7) ? 8'h00 : (i < 8) ? 8'hff : 8'(i) ^ 8'h5a;
      u_slave.mem[i] = m[i];
    end
    @(posedge arst_n);
    @(negedge clk);
    en = 1'b1;
    repeat (10) @(negedge clk);

    // 0. as edid.c: the offset, then 2 bytes
    trace_on("edid_read.csv");
    i2c_write(7'h50, '{8'h00}, 1'b0, nacked);
    check(!nacked, "test 0: missed_ack after the offset");
    i2c_read(7'h50, 2, b, nacked);
    trace_off();
    check(!nacked, "test 0: missed_ack after the read");
    got("test 0", b, '{m[0], m[1]});
    bus_was("test 0", "S a0 A 00 A Sr a1 A 00 A ff N P");

    // 1. write 3 bytes
    i2c_write(7'h50, '{8'h10, 8'h11, 8'h22, 8'h33}, 1'b1, nacked);
    check(!nacked, "test 1: missed_ack");
    bus_was("test 1", "S a0 A 10 A 11 A 22 A 33 A P");
    m[8'h10] = 8'h11;
    m[8'h11] = 8'h22;
    m[8'h12] = 8'h33;

    // 2. read them back
    i2c_write(7'h50, '{8'h10}, 1'b0, nacked);
    i2c_read(7'h50, 3, b, nacked);
    check(!nacked, "test 2: missed_ack");
    got("test 2", b, '{8'h11, 8'h22, 8'h33});
    bus_was("test 2", "S a0 A 10 A Sr a1 A 11 A 22 A 33 N P");

    // 3. a wrong address: nobody answers
    i2c_write(7'h23, '{8'h00}, 1'b1, nacked);
    check(nacked, "test 3: no missed_ack for a write to 0x23");
    bus_was("test 3 write", "S 46 N P");
    i2c_read(7'h23, 1, b, nacked);
    check(nacked, "test 3: no missed_ack for a read from 0x23");
    got("test 3", b, '{8'hff});
    bus_was("test 3 read", "S 47 N P");

    // 4a. a read, ended by a stop alone: NACK, STOP
    i2c_write(7'h50, '{8'h20}, 1'b0, nacked);
    csr_cmd(7'h50, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0);
    begin
      logic [7:0] x;
      bit         last;
      csr_rx(x, last);
      got("test 4a", '{x}, '{m[8'h20]});
    end
    csr_done(nacked);
    csr_cmd(7'h50, 1'b0, 1'b0, 1'b0, 1'b0, 1'b1);
    csr_done(nacked);
    check(!nacked, "test 4a: missed_ack");
    bus_was("test 4a", {"S a0 A 20 A Sr a1 A ", hex(m[8'h20]), " N P"});

    // 4b. a read, then a write to the same device: NACK, repeated START
    i2c_write(7'h50, '{8'h30}, 1'b0, nacked);
    csr_cmd(7'h50, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0);
    begin
      logic [7:0] x;
      bit         last;
      csr_rx(x, last);
      got("test 4b", '{x}, '{m[8'h30]});
    end
    csr_done(nacked);
    i2c_write(7'h50, '{8'h31, 8'h99}, 1'b1, nacked);
    check(!nacked, "test 4b: missed_ack");
    bus_was("test 4b", {"S a0 A 30 A Sr a1 A ", hex(m[8'h30]), " N Sr a0 A 31 A 99 A P"});
    m[8'h31] = 8'h99;

    // 4c. write (one byte), then write with start: a repeated START
    csr_cmd(7'h50, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0);
    csr_tx(8'h40, 1'b0);
    csr_done(nacked);
    csr_cmd(7'h50, 1'b1, 1'b0, 1'b1, 1'b0, 1'b1);
    csr_tx(8'h41, 1'b0);
    csr_done(nacked);
    check(!nacked, "test 4c: missed_ack");
    bus_was("test 4c", "S a0 A 40 A Sr a0 A 41 A P");

    // 4d. write, then write on: the same address, no new START
    csr_cmd(7'h50, 1'b0, 1'b0, 1'b1, 1'b0, 1'b0);
    csr_tx(8'h50, 1'b0);
    csr_done(nacked);
    csr_cmd(7'h50, 1'b0, 1'b0, 1'b1, 1'b0, 1'b1);
    csr_tx(8'h77, 1'b0);
    csr_done(nacked);
    check(!nacked, "test 4d: missed_ack");
    bus_was("test 4d", "S a0 A 50 A 77 A P");
    m[8'h50] = 8'h77;

    // 5. clock stretching: the slave holds SCL low after each ACK bit: 5 of
    // them (a0, 50, a1, then the master's ACK and NACK)
    u_slave.stretch_ns = int'(3 * T_LOW / 1ns);
    i2c_write(7'h50, '{8'h50}, 1'b0, nacked);
    trace_on("stretch.csv");
    i2c_read(7'h50, 2, b, nacked);
    trace_off();
    check(!nacked, "test 5: missed_ack");
    got("test 5", b, '{m[8'h50], m[8'h51]});
    bus_was("test 5", {"S a0 A 50 A Sr a1 A 77 A ", hex(m[8'h51]), " N P"});
    check(u_slave.n_stretch == 5, $sformatf("test 5: %0d stretches", u_slave.n_stretch));
    u_slave.stretch_ns = 0;

    // 6. another master holds the bus: our write waits for it
    other_on  = 1'b1;
    other_sda = 1'b0;  // its START
    #(T_LOW);
    other_scl = 1'b0;
    fork
      i2c_write(7'h50, '{8'h60}, 1'b1, nacked);
      begin
        #(4 * T_LOW);  // it holds the bus
        other_scl = 1'b1;
        #(T_LOW);
        other_sda = 1'b1;  // its STOP
        #(T_BUF);
        other_on = 1'b0;
      end
    join
    check(!nacked, "test 6: missed_ack");
    check(n_clash == 0, $sformatf("test 6: ours pulled a line low %0d times on a busy bus",
                                  n_clash));
    bus_was("test 6", "S P S a0 A 60 A P");

    // 7. a device holds SDA low (stuck mid-byte): after 25 ms ours clears
    // the bus (9 clocks, a STOP; the device lets go after 2), then writes
    begin
      realtime t0;
      #(T_BUF);
      t0 = $realtime;
      other_sda = 1'b0;
      fork
        i2c_write(7'h50, '{8'h70}, 1'b1, nacked);
        begin
          repeat (3) @(negedge scl);
          #100ns other_sda = 1'b1;
        end
      join
      check(!nacked, "test 7: missed_ack");
      check($realtime - t0 >= 25ms, "test 7: the bus clear came before 25 ms");
      bus_was("test 7", "S 3f N P S a0 A 70 A P");
    end

    // 8. a device holds SCL low: ours gives up after 25 ms, touches nothing
    other_on  = 1'b1;
    other_scl = 1'b0;
    i2c_write(7'h50, '{8'h71}, 1'b1, nacked);
    check(nacked, "test 8: no missed_ack with SCL held low");
    check(n_clash == 0, $sformatf("test 8: ours pulled a line low %0d times", n_clash));
    other_scl = 1'b1;
    #(T_BUF);
    other_on = 1'b0;
    bus_was("test 8", "");

    // 9. the slave holds SCL low for 30 ms after the address: ours gives
    // up the byte; the next write clears the bus first (the slave takes
    // the clear's clocks as a byte ff, and ACKs it)
    u_slave.stretch_ns = 30_000_000;
    fork
      i2c_write(7'h50, '{8'hf2}, 1'b1, nacked);
      begin
        wait (u_slave.n_stretch == 6);
        #1us u_slave.stretch_ns = 0;
      end
    join
    check(nacked, "test 9: no missed_ack with SCL held low in a byte");
    u_slave.clearing = 1'b1;
    i2c_write(7'h50, '{8'h73}, 1'b1, nacked);
    check(!nacked, "test 9: missed_ack after the bus clear");
    bus_was("test 9", "S a0 A ff A P S a0 A 73 A P");

    // the end: the bus free, both lines high, no timing error
    repeat (100) @(negedge clk);
    check((scl === 1'b1) && (sda === 1'b1) && (u_slave.st.name() == "IDLE"),
          "the bus is not free at the end");
    check(to_csr.info.khz.next == 16'(KHZ), "info.khz");
    errors = n_errors + u_slave.errors;
    $display("%0d kHz: %0d stretches, %0d errors", KHZ, u_slave.n_stretch, errors);
    finished = 1'b1;
  end
endmodule : i2c_master_check

//==========================================================================
// The bench: the two copies
//==========================================================================

module tb_i2c_master #(
    parameter bit TRACE = 1'b0
);
  logic clk = 1'b0;
  logic arst_n = 1'b0;
  int   errors_100, errors_400;
  bit   done_100, done_400;

  initial begin
    forever begin
      #4.6296ns clk = ~clk;  // 108 MHz
    end
  end

  initial begin
    #100ns arst_n = 1'b1;
  end

  i2c_master_check #(
      .KHZ   (100),
      .TRACE (TRACE)
  ) u_100 (
      .clk      (clk),
      .arst_n   (arst_n),
      .errors   (errors_100),
      .finished (done_100)
  );

  i2c_master_check #(
      .KHZ   (400),
      .TRACE (1'b0)
  ) u_400 (
      .clk      (clk),
      .arst_n   (arst_n),
      .errors   (errors_400),
      .finished (done_400)
  );

  initial begin
    fork
      wait (done_100 && done_400);
      begin
        #200ms;
        $display("ERROR: timeout");
      end
    join_any
    $display("%s: tb_i2c_master", (done_100 && done_400 && errors_100 == 0 && errors_400 == 0)
                                  ? "PASS" : "FAIL");
    $finish;
  end
endmodule : tb_i2c_master

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 11: I2C master
// -----------------------------------------------------------------------------
