// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 4 bench: the MAC unit (mac_cfu) on its own, against a
// model. The bench is eduBOS5: it sends a custom-0 request, holds it until
// rdy, then drops it for a clock or more, as the core does between two
// instructions.
//
//   - random words, signed bytes from -128 to 127: mac4z starts a row,
//     mac4 adds to it; each answer against the model's sum
//   - every answer comes 2 clocks after the request: the clocks a mac4
//     costs the core
//   - any other funct3 or funct7: the accumulator as it is
//   - the request dropped the clock after rdy, then 0 to 2 clocks to the
//     next: the core needs 3 (FETCH, WAIT4REGS, EXECUTE 1), the unit none
//
// Race-free: the bench drives just after a rising edge, with nonblocking
// assignments, and samples rdy at the edge.
// SEED: the random words; WAVES=1: tb_mac_cfu.fst.
//==========================================================================

module tb_mac_cfu
  import edubos5_pkg::*;
#(
    parameter int SEED  = 1,
    parameter int REQS  = 2000,  // requests
    parameter bit WAVES = 1'b0
);

  localparam int LATENCY = 2;  // clocks from the request to rdy

  //--------------------------------------
  // Clock, reset
  //--------------------------------------
  logic clk = 1'b0;
  logic arst_n = 1'b0;

  initial begin
    forever begin
      #4.630ns clk = ~clk;  // 108 MHz
    end
  end

  initial begin
    repeat (4) @(posedge clk);
    arst_n <= 1'b1;
  end

  initial begin
    if (WAVES) begin
      $dumpfile("tb_mac_cfu.fst");
      $dumpvars(0, tb_mac_cfu);
    end
  end

  //--------------------------------------
  // The DUT
  //--------------------------------------
  cfu_req_t req = '0;
  cfu_rsp_t rsp;

  mac_cfu u_dut (
      .arst_n (arst_n),
      .clk    (clk),
      .req    (req),
      .rsp    (rsp)
  );

  //--------------------------------------
  // The model
  //--------------------------------------
  function automatic int dot4(logic [31:0] w, logic [31:0] x);
    int s = 0;
    for (int b = 0; b < 4; b++) begin
      s += int'($signed(w[8*b+:8])) * int'($signed(x[8*b+:8]));
    end
    return s;
  endfunction

  int acc;  // the model's accumulator
  int errors = 0;
  int checks = 0;

  // one request, held until rdy; then the clocks the answer took
  task automatic send(logic [6:0] f7, logic [2:0] f3, logic [31:0] w, logic [31:0] x,
                      output logic [31:0] dat, output int clocks);
    req <= '{vld: 1'b1, funct7: f7, funct3: f3, rs1: w, rs2: x};
    clocks = 0;
    do begin
      @(posedge clk);
      clocks++;
    end while (rsp.rdy !== 1'b1);
    dat = rsp.dat;
  endtask

  //--------------------------------------
  // The test
  //--------------------------------------
  initial begin
    logic [31:0] w, x, dat;
    logic [ 6:0] f7;
    logic [ 2:0] f3;
    int          clocks, want;
    process::self().srandom(SEED);
    wait (arst_n === 1'b1);
    @(posedge clk);
    acc = 0;
    for (int n = 0; n < REQS; n++) begin
      w  = $urandom;
      x  = $urandom;
      f7 = '0;
      f3 = (n == 0) || ($urandom_range(7) == 0) ? 3'd1 : 3'd0;  // a row of about 8 words
      if ($urandom_range(15) == 0) begin  // now and then, another op: no change
        f3 = 3'($urandom_range(2, 7));
        f7 = ($urandom_range(1) == 1) ? 7'($urandom_range(1, 127)) : 7'd0;
      end
      else if ($urandom_range(31) == 0) begin  // mac4 with funct7 not 0: no change
        f7 = 7'($urandom_range(1, 127));
      end
      if (f7 == '0 && f3 == 3'd1) begin
        want = dot4(w, x);
      end
      else if (f7 == '0 && f3 == 3'd0) begin
        want = acc + dot4(w, x);
      end
      else begin
        want = acc;
      end
      send(f7, f3, w, x, dat, clocks);
      acc = want;
      checks++;
      if ((dat !== want) || (clocks != LATENCY + 1)) begin
        errors++;
        if (errors <= 10) begin
          $display("tb_mac_cfu: request %0d, funct7 %0d funct3 %0d: %0d in %0d clocks, want %0d in %0d",
                   n, f7, f3, $signed(dat), clocks, want, LATENCY + 1);
        end
      end
      // the core drops the request the clock after rdy, as it retires
      req.vld <= 1'b0;
      repeat ($urandom_range(0, 2)) begin
        @(posedge clk);
      end
    end
    if (errors == 0) begin
      $display("tb_mac_cfu: %0d requests, every answer as the model's, %0d clocks each",
               checks, LATENCY);
      $display("PASS");
    end
    else begin
      $display("FAIL: %0d error(s) of %0d checks", errors, checks);
    end
    $finish;
  end

  initial begin
    #1ms;
    $display("FAIL: timeout");
    $finish;
  end

endmodule : tb_mac_cfu

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: soundmind: music by machine learning
// -----------------------------------------------------------------------------
