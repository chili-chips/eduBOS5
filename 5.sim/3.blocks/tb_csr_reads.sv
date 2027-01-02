// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The CSR read bench: reads that take something away. A read of csr.uart.rx
// or csr.hspi.rx pops its FIFO, a read of csr.uart.rx or csr.hspi.status
// clears a loss flag. Both act a clock after the read (uart.sv, hspi.sv).
// The bench is the CPU on soc_fabric, so the reads come as fast as the
// fabric allows; soc_csr, uart.sv and hspi.sv are the real ones, the FIFOs
// 4 bytes deep. The PC sends on uart_rx at 115200 baud, the BL616 on the
// HSPI lines (5 MHz). The bytes count up, so a byte read twice or skipped
// shows.
//   1. a read of each empty FIFO: data 0, no X
//   2. random: bytes at random times, reads as fast as they come
//   3. a byte arrives at the clock of a read, or a few clocks off it:
//      the FIFO empty (the byte must stay), the FIFO full (the byte is
//      lost, and that is reported once)
//   4. HSPI: a byte lost at the clock of a status read, or near it; then
//      a read of tx with the tx FIFO empty (tx_uflow)
// Checks:
//   - each byte is read once, in order; a gap only after a loss reported
//   - a read of an empty FIFO gives data 0; no read returns X
//   - step 3 and 4: exactly one read reports each loss
//   - each corner of step 3 and 4 happened (by the DUT's own signals)
// PASS or FAIL at the end.
//==========================================================================

module tb_csr_reads #(
    parameter int N_RAND = 40  // random bytes in step 2, each link
);
  import soc_pkg::*;
  import csr_pkg::*;

  localparam realtime     BIT     = 1s / 115200;  // the UART's bit
  localparam realtime     HALF    = 100ns;  // half an SCLK period: 5 MHz
  localparam int          DEPTH   = 4;  // both rx FIFOs, as built here
  localparam logic  [7:0] C_SOP   = 8'h12;  // never sent: it starts a bus session (uart.sv)

  // the registers: CSR page, csr.rdl offsets
  localparam logic [31:0] UART_RX = 32'h2000_0100;
  localparam logic [31:0] HSPI_RX = 32'h2000_0A08;
  localparam logic [31:0] HSPI_ST = 32'h2000_0A0C;

  // the reset falls at 1 ns, not low from time 0: with random start values
  // (SEED) an asynchronous reset needs an edge before the first clock
  logic arst_n = 1'b1;
  logic clk = 1'b0;
  int   cyc = 0;  // the clock number
  int   tick_cnt = 0;
  logic tick_1us;

  initial #1ns arst_n = 1'b0;
  always #4.630ns clk = ~clk;  // about 108 MHz

  always @(posedge clk) begin
    cyc      <= cyc + 1;
    tick_cnt <= (tick_cnt == 107) ? 0 : tick_cnt + 1;
  end
  assign tick_1us = (tick_cnt == 107);

  //--------------------------------------
  // The DUT: the fabric, the CSR, the UART and the HSPI link
  //--------------------------------------
  soc_if bus_cpu (
      .arst_n (arst_n),
      .clk    (clk)
  );
  soc_if bus_uart (
      .arst_n (arst_n),
      .clk    (clk)
  );
  soc_if bus_dmem (
      .arst_n (arst_n),
      .clk    (clk)
  );
  soc_if bus_csr (
      .arst_n (arst_n),
      .clk    (clk)
  );
  soc_if bus_video (
      .arst_n (arst_n),
      .clk    (clk)
  );
  soc_if bus_sdram (
      .arst_n (arst_n),
      .clk    (clk)
  );

  soc_fabric u_fabric (
      .uart  (bus_uart),
      .cpu   (bus_cpu),
      .dmem  (bus_dmem),
      .csr   (bus_csr),
      .video (bus_video),
      .sdram (bus_sdram)
  );

  // the other slaves are not read here: they answer at once
  assign bus_dmem.rdy   = bus_dmem.vld;
  assign bus_dmem.rdat  = '0;
  assign bus_video.rdy  = bus_video.vld;
  assign bus_video.rdat = '0;
  assign bus_sdram.rdy  = bus_sdram.vld;
  assign bus_sdram.rdat = '0;

  csr__in_t       to_csr;
  csr__out_t      from_csr;
  csr__uart__in_t uart_in;
  csr__hspi__in_t hspi_in;

  always_comb begin
    to_csr      = '0;
    to_csr.uart = uart_in;
    to_csr.hspi = hspi_in;
  end

  soc_csr u_csr (
      .bus      (bus_csr),
      .hwif_in  (to_csr),
      .hwif_out (from_csr)
  );

  logic     uart_rx = 1'b1;
  logic     uart_tx;
  logic     cpu_rst_n;
  imem_wr_t imem_wr;

  uart #(
      .RX_AWIDTH (2)
  ) u_uart (
      .arst_n         (arst_n),
      .clk            (clk),
      .tick_1us       (tick_1us),
      .uart_rx        (uart_rx),
      .uart_tx        (uart_tx),
      .from_csr       (from_csr),
      .to_csr         (uart_in),
      .imem_cpu_rst_n (cpu_rst_n),
      .imem_wr        (imem_wr),
      .bus            (bus_uart)
  );

  logic sclk = 1'b0, csn = 1'b1, dir = 1'b0;
  logic dat_o = 1'b0, dat_oe = 1'b0;
  wire  dat;

  assign dat = dat_oe ? dat_o : 1'bz;

  hspi #(
      .FIFO_AW (2)
  ) u_hspi (
      .arst_n   (arst_n),
      .clk      (clk),
      .from_csr (from_csr),
      .to_csr   (hspi_in),
      .sclk     (sclk),
      .csn      (csn),
      .dir      (dir),
      .dat      (dat)
  );

  //--------------------------------------
  // Checks, random numbers
  //--------------------------------------
  int fails = 0, checks = 0;

  task automatic check(input logic ok, input string what);
    checks++;
    if (ok !== 1'b1) begin
      fails++;
      if (fails <= 10) begin
        $display("%t FAIL: %s", $realtime, what);
      end
    end
  endtask

  // the random numbers: xorshift32, the same in every simulator
  logic [31:0] rng = 32'h1234_5678;
  function automatic logic [31:0] rand32();
    rng ^= rng << 13;
    rng ^= rng >> 17;
    rng ^= rng << 5;
    return rng;
  endfunction
  function automatic int rand_range(input int lo, input int hi);
    return lo + int'(rand32() % 32'(hi - lo + 1));
  endfunction

  //--------------------------------------
  // The senders: the bytes count up (the UART's skip SOP)
  //--------------------------------------
  localparam int UART = 0, HSPI = 1;

  int sent[2];  // the next byte to send

  function automatic int after(input int l, input int b);
    return ((l == UART) && (b + 1 == int'(C_SOP))) ? b + 2 : b + 1;
  endfunction

  task automatic uart_send();
    logic [7:0] b;
    b       = 8'(sent[UART]);
    sent[UART] = after(UART, sent[UART]);
    uart_rx = 1'b0;
    #(BIT);
    for (int i = 0; i < 8; i++) begin
      uart_rx = b[i];
      #(BIT);
    end
    uart_rx = 1'b1;
    #(BIT);
  endtask

  task automatic hspi_send();
    logic [7:0] b;
    b          = 8'(sent[HSPI]);
    sent[HSPI] = after(HSPI, sent[HSPI]);
    dir        = 1'b0;
    #(HALF);
    csn    = 1'b0;
    dat_oe = 1'b1;
    for (int k = 7; k >= 0; k--) begin
      dat_o = b[k];
      #(HALF);
      sclk = 1'b1;
      #(HALF);
      sclk = 1'b0;
    end
    #(HALF);
    csn    = 1'b1;
    dat_oe = 1'b0;
    #(HALF * 4);
  endtask

  // the BL616 reads one byte (the tx FIFO is empty here)
  task automatic hspi_take();
    dir = 1'b1;
    #(HALF);
    csn = 1'b0;
    #(HALF * 2);
    for (int k = 7; k >= 0; k--) begin
      sclk = 1'b1;
      #(HALF);
      sclk = 1'b0;
      #(HALF);
    end
    csn = 1'b1;
    #(HALF);
    dir = 1'b0;
    #(HALF * 4);
  endtask

  //--------------------------------------
  // The reader: the CPU on the fabric. A request set at the falling edge
  // of clock k is taken at its end: the CSR sees it in clock k+1
  //--------------------------------------
  int        next_rd[2];  // the byte the next read may give
  int        credit[2];  // losses reported and not yet seen as a gap
  int        gaps[2], reports[2];
  soc_data_t rd;

  task automatic csr_read(input logic [31:0] a, output soc_data_t d);
    bus_cpu.vld  = 1'b1;
    bus_cpu.addr = soc_addr_t'(a >> SOC_ADDRL);
    bus_cpu.we   = '0;
    bus_cpu.wdat = '0;
    do begin
      @(negedge clk);
    end while (bus_cpu.rdy !== 1'b1);
    d = bus_cpu.rdat;
    @(negedge clk);
    bus_cpu.vld = 1'b0;
    check(!$isunknown(d), $sformatf("a read of %h gives %h", a, d));
  endtask

  // a byte read (or none) on link l: once, in order, a gap only after a loss
  task automatic got(input int l, input logic valid, input logic [7:0] b);
    string n;
    n = (l == UART) ? "uart" : "hspi";
    if (valid !== 1'b1) begin
      check(b === 8'h00, $sformatf("%s: an empty read gives %h, wants 00", n, b));
      return;
    end
    check(int'(b) >= next_rd[l], $sformatf("%s: %h read again (the next is %h)", n, b,
                                           8'(next_rd[l])));
    if (int'(b) > next_rd[l]) begin
      gaps[l]++;
      check(credit[l] > 0, $sformatf("%s: %h to the byte before %h lost, unreported", n,
                                     8'(next_rd[l]), b));
      if (credit[l] > 0) begin
        credit[l]--;
      end
    end
    if (int'(b) >= next_rd[l]) begin
      next_rd[l] = after(l, int'(b));
    end
  endtask

  task automatic lost(input int l);
    reports[l]++;
    credit[l]++;
  endtask

  task automatic read_uart();
    csr_read(UART_RX, rd);
    if (rd[30] == 1'b1) begin
      lost(UART);
    end
    got(UART, rd[31], rd[7:0]);
  endtask

  task automatic read_hspi();
    csr_read(HSPI_RX, rd);
    got(HSPI, rd[31], rd[7:0]);
  endtask

  task automatic read_status();
    csr_read(HSPI_ST, rd);
    if (rd[2] == 1'b1) begin
      lost(HSPI);
    end
  endtask

  // read link l until it gives nothing twice, its status too
  task automatic drain(input int l);
    int   empty = 0;
    logic valid;
    while (empty < 2) begin
      if (l == UART) begin
        read_uart();
        valid = rd[31];
      end
      else begin
        read_hspi();
        valid = rd[31];
        read_status();
      end
      empty = (valid === 1'b1) ? 0 : empty + 1;
    end
    // all bytes sent are in: the last ones may be lost too
    if (next_rd[l] < sent[l]) begin
      got(l, 1'b1, 8'(sent[l]));
      next_rd[l] = sent[l];
    end
  endtask

  // to the falling edge of clock k
  task automatic to_clock(input int k);
    check(cyc < k, $sformatf("clock %0d is gone (now %0d)", k, cyc));
    while (cyc < k) begin
      @(negedge clk);
    end
  endtask

  // to a falling edge at the start of a 1 us tick period
  task automatic to_tick();
    do begin
      @(negedge clk);
    end while (tick_cnt != 0);
  endtask

  //--------------------------------------
  // Corners: each must happen (step 3, 4)
  //--------------------------------------
  int   cov[6];
  logic rd_uart_d, rd_st_d;  // a read a clock ago

  always @(negedge clk) begin
    if (arst_n) begin
      // UART: a byte in at the read, FIFO empty; a byte lost at the read, a clock after
      if (from_csr.uart.rx.data.swacc && u_uart.rx_fifo_wr && u_uart.rx_fifo_empty) begin
        cov[0]++;
      end
      if (from_csr.uart.rx.data.swacc && u_uart.rx_fifo_wr && u_uart.rx_fifo_full) begin
        cov[1]++;
      end
      if (rd_uart_d && u_uart.rx_fifo_wr && u_uart.rx_fifo_full) begin
        cov[2]++;
      end
      // HSPI: the same, the loss at a read of status
      if (from_csr.hspi.rx.data.swacc && u_hspi.byte_in && u_hspi.rx_empty) begin
        cov[3]++;
      end
      if (from_csr.hspi.status.tx_full.swacc && u_hspi.byte_in && u_hspi.rx_full) begin
        cov[4]++;
      end
      if (rd_st_d && u_hspi.byte_in && u_hspi.rx_full) begin
        cov[5]++;
      end
    end
    rd_uart_d = from_csr.uart.rx.data.swacc;
    rd_st_d   = from_csr.hspi.status.tx_full.swacc;
  end

  //--------------------------------------
  // The steps
  //--------------------------------------
  int seed = 0;
  int lat[2];  // clocks from a byte's start to its write into the FIFO

  // a byte's write clock, with an empty FIFO: where valid rises
  task automatic measure(input int l);
    int c0, c1;
    if (l == UART) begin
      to_tick();
    end
    else begin
      @(negedge clk);
    end
    c0 = cyc;
    fork
      if (l == UART) begin
        uart_send();
      end
      else begin
        hspi_send();
      end
      begin
        // valid rises at the end of the write clock: seen a falling edge later
        do begin
          @(negedge clk);
        end while (((l == UART) ? uart_in.rx.valid.next : hspi_in.rx.valid.next) !== 1'b1);
        c1 = cyc - 1;
      end
    join
    lat[l] = c1 - c0;
    drain(l);
  endtask

  // step 3: a byte whose write clock is d clocks from a read of rx (UART)
  // or rx (HSPI), the FIFO full or empty. Lost once full, a clock earlier
  // than a read pops: it must be reported once, in this run
  task automatic aim(input int l, input int d, input logic full);
    int c0, r0, g0;
    if (full) begin
      repeat (DEPTH) begin
        if (l == UART) begin
          uart_send();
        end
        else begin
          hspi_send();
        end
      end
    end
    r0 = reports[l];
    g0 = gaps[l];
    if (l == UART) begin
      to_tick();
    end
    else begin
      @(negedge clk);
    end
    c0 = cyc;
    fork
      if (l == UART) begin
        uart_send();
      end
      else begin
        hspi_send();
      end
      begin
        to_clock(c0 + lat[l] + d - 1);
        if (l == UART) begin
          read_uart();
        end
        else begin
          read_hspi();
        end
      end
    join
    drain(l);
    check(reports[l] - r0 == gaps[l] - g0,
          $sformatf("%s, read %0d clocks off a byte, FIFO %s: %0d losses reported, %0d gaps",
                    (l == UART) ? "uart" : "hspi", d, full ? "full" : "empty", reports[l] - r0,
                    gaps[l] - g0));
  endtask

  // step 4: HSPI, a byte lost d clocks from a read of status, then a
  // second read of status. One of the two reports it, never both
  task automatic aim_status(input int d);
    int c0, r0;
    repeat (DEPTH) hspi_send();
    r0 = reports[HSPI];
    @(negedge clk);
    c0 = cyc;
    fork
      hspi_send();
      begin
        to_clock(c0 + lat[HSPI] + d - 1);
        read_status();
      end
    join
    read_status();
    check(reports[HSPI] - r0 == 1,
          $sformatf("hspi, a loss %0d clocks off a read of status: reported %0d times", d,
                    reports[HSPI] - r0));
    drain(HSPI);
  endtask

  initial begin
    if ($value$plusargs("SEED=%d", seed)) begin
      rng = 32'(seed) ^ 32'h1234_5678;
      if (rng == '0) begin
        rng = 32'h1;
      end
    end
    bus_cpu.vld  = 1'b0;
    bus_cpu.addr = '0;
    bus_cpu.we   = '0;
    bus_cpu.wdat = '0;
    // set to 0 here, not by their type: sv2v makes an int a 4-state reg
    for (int l = 0; l < 2; l++) begin
      sent[l]    = 1;
      next_rd[l] = 1;
      credit[l]  = 0;
      gaps[l]    = 0;
      reports[l] = 0;
    end
    for (int i = 0; i < 6; i++) begin
      cov[i] = 0;
    end
    repeat (3) @(posedge clk);
    arst_n = 1'b1;
    repeat (3) @(negedge clk);

    // 1. the empty FIFOs: their RAM was never written
    read_uart();
    read_hspi();
    read_status();

    // 2. random: bytes at random times, reads at once and in between
    fork
      repeat (N_RAND) begin
        #(rand_range(0, 2000) * 1ns);
        uart_send();
      end
      repeat (N_RAND) begin
        #(rand_range(0, 2000) * 1ns);
        hspi_send();
      end
      begin
        while ((sent[UART] < N_RAND) || (sent[HSPI] < N_RAND)) begin
          repeat (rand_range(0, 6)) @(negedge clk);
          if (rand32() % 2 == 0) begin
            read_uart();
          end
          else begin
            read_hspi();
          end
        end
      end
    join
    drain(UART);
    drain(HSPI);
    check(gaps[UART] + gaps[HSPI] == 0, "step 2: a byte lost");

    // 3. a byte at a read, the FIFO empty, then full
    measure(UART);
    measure(HSPI);
    for (int d = -3; d <= 3; d++) begin
      aim(UART, d, 1'b0);
      aim(UART, d, 1'b1);
      aim(HSPI, d, 1'b0);
      aim(HSPI, d, 1'b1);
    end

    // 4. HSPI: a loss at a read of status; an empty tx FIFO read
    for (int d = -3; d <= 3; d++) begin
      aim_status(d);
    end
    read_status();
    check(rd[3] == 1'b0, "hspi: tx_uflow set before a read of tx");
    hspi_take();
    read_status();
    check(rd[3] == 1'b1, "hspi: tx_uflow not set by a read of the empty tx FIFO");
    read_status();
    check(rd[3] == 1'b0, "hspi: tx_uflow not cleared by a read of status");

    // 5. UART noise: a 1-clock glitch and a 1 ms break give no byte; the
    // next byte comes in whole
    @(negedge clk);
    uart_rx = 1'b0;
    @(negedge clk);
    uart_rx = 1'b1;
    #(BIT * 11);
    read_uart();
    check(rd[31] == 1'b0, "uart: a 1-clock glitch gave a byte");
    uart_rx = 1'b0;
    #(1ms);
    uart_rx = 1'b1;
    #(BIT * 2);
    read_uart();
    check(rd[31:30] == 2'b00, $sformatf("uart: a break gave a byte or a loss (%h)", rd));
    uart_send();
    read_uart();
    check(rd[31] == 1'b1, "uart: no byte after the glitch and the break");
    drain(UART);

    for (int i = 0; i < 6; i++) begin
      check(cov[i] > 0, $sformatf("corner %0d never happened", i));
    end
    $display("%s: tb_csr_reads, %0d checks, %0d failed (uart %0d lost, hspi %0d lost)",
             fails == 0 ? "PASS" : "FAIL", checks, fails, gaps[UART], gaps[HSPI]);
    $finish;
  end

endmodule : tb_csr_reads

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
