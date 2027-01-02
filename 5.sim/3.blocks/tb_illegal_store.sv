// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The illegal store bench (run-illegal-store.sh): eduSOC's CPU (soc_cpu,
// eduBOS5 3-state) on its fabric (soc_fabric), with a memory behind the
// fabric's SDRAM port that answers after 1 to 4 clocks, at random.
//
// A store with an illegal funct3 (3 to 7) writes nothing. It must not
// make a bus cycle either: a read the core drops would still run on the
// fabric, and its rdy would answer the core's next request. The program:
//   1. an illegal store, then a store: the store must be written
//   2. an illegal store, then a load: the load must get its own word
//   3. a store of the loaded word, so the bench sees it
// Checks:
//   - the memory holds the words the program wrote, and the word under the
//     illegal stores is untouched
//   - the fabric saw the program's loads and stores only: no other read
// PASS or FAIL at the end.
//==========================================================================

module tb_illegal_store;
  import soc_pkg::*;

  localparam soc_data_t V     = 32'h1234_5678;  // the word the program stores
  localparam soc_data_t UNSET = 32'hA5A5_A5A5;  // a memory word not written

  // the program: at address 0, the memory behind the fabric at 0x4000_0000
  localparam int        N_PROG = 11;
  localparam soc_data_t PROG[N_PROG] = '{
      32'h4000_00B7,  // lui   x1, 0x40000         x1: the memory
      32'h1234_5137,  // lui   x2, 0x12345
      32'h6781_0113,  // addi  x2, x2, 0x678       x2: V
      32'h0020_B423,  // funct3 3: illegal, to 8(x1)
      32'h0020_A023,  // sw    x2, 0(x1)           1: must be written
      32'h0020_F423,  // funct3 7: illegal, to 8(x1)
      32'h0000_A183,  // lw    x3, 0(x1)           2: must load V
      32'h0030_A223,  // sw    x3, 4(x1)           3: V again
      32'h0020_E423,  // funct3 6: illegal, to 8(x1)
      32'h0030_A623,  // sw    x3, 12(x1)
      32'h0000_006F   // j     .                   the end
  };
  localparam int N_ACCESS = 4;  // loads and stores on the fabric

  logic arst_n = 1'b1;  // falls at 1 ns
  logic clk = 1'b0;
  always begin
    #4.630ns clk = ~clk;  // about 108 MHz
  end

  soc_if bus (.arst_n, .clk);  // the CPU to the fabric
  soc_if cpu_dmem (.arst_n, .clk);  // the CPU's DMEM port: not used here
  soc_if uart (.arst_n, .clk);  // the fabric's first master: idle
  soc_if dmem (.arst_n, .clk);
  soc_if csr (.arst_n, .clk);
  soc_if video (.arst_n, .clk);
  soc_if sdram (.arst_n, .clk);

  imem_wr_t  imem_wr = '0;
  logic      cpu_rst_n = 1'b0;
  logic      halted;
  soc_addr_t fetch_addr;

  soc_cpu #(
      .PLUS_ICACHE (1'b0)
  ) u_cpu (
      .bus        (bus),
      .dmem       (cpu_dmem),
      .imem_wr    (imem_wr),
      .cpu_rst_n  (cpu_rst_n),
      .irq_timer  (1'b0),
      .irq_ext    (1'b0),
      .halt       (1'b0),
      .halted     (halted),
      .fetch_addr (fetch_addr),
      .cfu_req    ()
  );

  soc_fabric u_fabric (
      .uart  (uart),
      .cpu   (bus),
      .dmem  (dmem),
      .csr   (csr),
      .video (video),
      .sdram (sdram)
  );

  // the idle master and the slaves the program does not reach
  assign uart.vld      = 1'b0;
  assign uart.addr     = '0;
  assign uart.we       = '0;
  assign uart.wdat     = '0;
  assign cpu_dmem.rdy  = cpu_dmem.vld;
  assign cpu_dmem.rdat = '0;
  assign dmem.rdy      = dmem.vld;
  assign dmem.rdat     = '0;
  assign csr.rdy       = csr.vld;
  assign csr.rdat      = '0;
  assign video.rdy     = video.vld;
  assign video.rdat    = '0;

  // the memory: answers a request after 1 to 4 clocks
  soc_data_t mem[4];
  int        wait_left = -1;  // clocks to the answer; -1: no request taken
  int        n_access = 0;
  int        mem_errors = 0;  // the memory's checks
  int        errors = 0;

  // plain always: the bench sets the words first (initial)
  always @(posedge clk) begin : _mem
    sdram.rdy <= 1'b0;
    if (sdram.vld && !sdram.rdy) begin
      if (wait_left < 0) begin
        wait_left <= $urandom_range(0, 3);
      end
      else if (wait_left == 0) begin
        wait_left <= -1;
        sdram.rdy <= 1'b1;
        n_access  <= n_access + 1;
        if (sdram.addr[31:4] != 28'h400_0000) begin
          $display("ERROR: an access outside the memory, word 0x%h", sdram.addr);
          mem_errors <= mem_errors + 1;
        end
        else if (sdram.we == '0) begin
          sdram.rdat <= mem[sdram.addr[3:2]];
          if (sdram.addr[3:2] != 2'd0) begin
            $display("ERROR: a read of word %0d: the program loads word 0 only", sdram.addr[3:2]);
            mem_errors <= mem_errors + 1;
          end
        end
        else begin
          for (int i = 0; i < 4; i++) begin
            if (sdram.we[i]) begin
              mem[sdram.addr[3:2]][8*i+:8] <= sdram.wdat[8*i+:8];
            end
          end
        end
      end
      else begin
        wait_left <= wait_left - 1;
      end
    end
  end : _mem

  task automatic check(input int w, input soc_data_t want);
    if (mem[w] !== want) begin
      $display("ERROR: memory word %0d = 0x%h, want 0x%h", w, mem[w], want);
      errors++;
    end
  endtask

  initial begin
    for (int i = 0; i < 4; i++) begin
      mem[i] = UNSET;
    end
    #1ns arst_n = 1'b0;
    #20ns arst_n = 1'b1;

    // the program into IMEM, as the UART loader writes it
    for (int i = 0; i < N_PROG; i++) begin
      @(posedge clk);
      imem_wr <= '{we: 1'b1, addr: soc_addr_t'(i), data: PROG[i]};
    end
    @(posedge clk);
    imem_wr <= '0;
    repeat (2) @(posedge clk);
    cpu_rst_n <= 1'b1;

    // the program at its last instruction, and a while more
    wait (fetch_addr == soc_addr_t'(N_PROG - 1));
    repeat (50) @(posedge clk);

    check(0, V);  // 1. the store after an illegal one
    check(1, V);  // 2., 3. the load after an illegal store
    check(2, UNSET);  // the illegal stores wrote nothing
    check(3, V);
    errors += mem_errors;
    if (n_access != N_ACCESS) begin
      $display("ERROR: %0d accesses on the fabric, want %0d", n_access, N_ACCESS);
      errors++;
    end
    if (errors == 0) begin
      $display("PASS: tb_illegal_store, %0d accesses", n_access);
    end
    else begin
      $display("FAIL: tb_illegal_store, %0d errors", errors);
    end
    $finish;
  end

  initial begin
    #100us;
    $display("FAIL: tb_illegal_store, timeout");
    $finish;
  end

endmodule : tb_illegal_store

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
