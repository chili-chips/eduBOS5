// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The DMEM bench (2.rtl/3.eduSOC/soc_ram.sv): both ports at once, against
// a model of the memory. Port A plays the CPU, port B the fabric.
//   1. port A writes every word, so each byte is known
//   2. random requests on both ports: reads, writes of any byte mix,
//      idle clocks; addresses in a few words, so the ports meet often,
//      and with random bits above DMEM's, which it must ignore
// One rule from the block RAM: the two ports never touch one word in the
// same clock when one of them writes (soc_ram.sv, BEWARE); a port with no
// request reads too, and never the word the other port writes.
// Checks: a write is ready in its clock, a read a clock later; each read
// word equals the model's. PASS or FAIL at the end.
//==========================================================================

module tb_soc_ram #(
    parameter int N_RAND = 20000  // random requests in step 2, both ports
);
  import soc_pkg::*;

  localparam int AW = $clog2(DMEM_WORDS);

  // the reset falls at 1 ns, not low from time 0: with random start values
  // (SEED) an asynchronous reset needs an edge before the first clock
  logic arst_n = 1'b1;
  logic clk;

  soc_if port[2] (
      .arst_n (arst_n),
      .clk    (clk)
  );

  soc_ram dut (
      .cpu    (port[0]),
      .fabric (port[1])
  );

  initial #1ns arst_n = 1'b0;
  initial begin
    clk = 1'b0;
    forever #4.630ns clk = ~clk;  // about 108 MHz
  end

  int fails = 0, checks = 0;

  // the random numbers: xorshift32, the same in every simulator
  logic [31:0] rng = 32'h1234_5678;
  function automatic logic [31:0] rand32();
    rng ^= rng << 13;
    rng ^= rng >> 17;
    rng ^= rng << 5;
    return rng;
  endfunction

  task automatic check(input logic ok, input string what);
    checks++;
    if (ok !== 1'b1) begin
      fails++;
      if (fails <= 10) begin
        $display("%t FAIL: %s", $realtime, what);
      end
    end
  endtask

  //--------------------------------------
  // The model, and each port's request
  //--------------------------------------
  soc_data_t model[DMEM_WORDS];

  typedef struct {
    logic      vld;
    soc_addr_t addr;
    soc_we_t   we;
    soc_data_t wdat;
    soc_data_t want;  // a read: the model's word when it was asked
    int        clks;  // clocks it has waited
  } req_t;

  req_t req[2];

  // the word an address takes: its low AW bits
  function automatic logic [AW-1:0] word(input soc_addr_t addr);
    return addr[AW+SOC_ADDRL-1:SOC_ADDRL];
  endfunction

  // the two ports would touch one word, one of them writing
  function automatic logic clash(input int p, input soc_addr_t addr, input soc_we_t we);
    req_t o;
    o = req[1-p];
    return o.vld && (word(o.addr) == word(addr)) && ((we != '0) || (o.we != '0));
  endfunction

  // a new request on port p; mode 0: a write of a whole word, in order
  task automatic issue(input int p, input int mode, input int n);
    soc_addr_t a;
    soc_we_t   we;
    logic [31:0] r;
    if (mode == 0) begin
      a  = soc_addr_t'(n);
      we = '1;
    end
    else begin
      r = rand32();
      if (r[2:0] == 3'd0) begin  // an idle clock
        req[p].vld = 1'b0;
        return;
      end
      we = r[3] ? soc_we_t'(r[7:4]) : '0;  // a write, else a read
      // in 8 words, or anywhere; random bits above DMEM's, in its page
      a  = r[8] ? soc_addr_t'(r[11:9]) : soc_addr_t'(r[11+:AW]);
      a[27:AW+SOC_ADDRL] = r[31:AW+SOC_ADDRL+4];
      while (clash(p, a, we)) begin
        a[AW+SOC_ADDRL-1:SOC_ADDRL] = word(a) + 1'b1;
      end
    end
    req[p].vld  = 1'b1;
    req[p].addr = a;
    req[p].we   = we;
    req[p].wdat = rand32();
    req[p].want = model[word(a)];
    req[p].clks = 0;
  endtask

  // drive port p from its request
  task automatic drive(input int p);
    if (p == 0) begin
      port[0].vld  = req[0].vld;
      port[0].addr = req[0].addr;
      port[0].we   = req[0].we;
      port[0].wdat = req[0].wdat;
    end
    else begin
      port[1].vld  = req[1].vld;
      port[1].addr = req[1].addr;
      port[1].we   = req[1].we;
      port[1].wdat = req[1].wdat;
    end
  endtask

  // before the clock edge: is port p's request done at that edge? Then
  // check it, and a write goes into the model
  task automatic finish(input int p, output logic done);
    logic      rdy;
    soc_data_t rdat;
    rdy  = (p == 0) ? port[0].rdy : port[1].rdy;
    rdat = (p == 0) ? port[0].rdat : port[1].rdat;
    done = 1'b1;
    if (!req[p].vld) begin
      return;
    end
    if (!rdy) begin
      req[p].clks++;
      check((req[p].we == '0) && (req[p].clks == 1),
            $sformatf("port %0d: not ready, %0d clocks (we %b)", p, req[p].clks, req[p].we));
      done = (req[p].clks > 1);  // a stuck request: give up on it
      return;
    end
    if (req[p].we != '0) begin
      check(req[p].clks == 0, $sformatf("port %0d: a write took %0d clocks", p, req[p].clks));
      for (int i = 0; i < SOC_BYTES; i++) begin
        if (req[p].we[i]) begin
          model[word(req[p].addr)][i*8+:8] = req[p].wdat[i*8+:8];
        end
      end
    end
    else begin
      check(rdat === req[p].want,
            $sformatf("port %0d: read %h at word %0d, wants %h", p, rdat, word(req[p].addr),
                      req[p].want));
    end
  endtask

  int seed = 0;
  logic done[2];

  initial begin
    if ($value$plusargs("SEED=%d", seed)) begin
      rng = 32'(seed) ^ 32'h1234_5678;
      if (rng == '0) begin
        rng = 32'h1;
      end
    end
    req[0].vld = 1'b0;
    req[1].vld = 1'b0;
    drive(0);
    drive(1);
    repeat (3) @(posedge clk);
    arst_n = 1'b1;

    // 1. every word, from port A; 2. both ports at random
    for (int n = 0; n < DMEM_WORDS + N_RAND; n++) begin
      @(posedge clk);
      #1ns;
      for (int p = 0; p < 2; p++) begin
        if (done[p]) begin
          req[p].vld = 1'b0;  // a clash is with the other port's open request only
        end
      end
      for (int p = 0; p < 2; p++) begin
        if (done[p]) begin
          if (n < DMEM_WORDS) begin
            if (p == 0) begin
              issue(0, 0, n);
            end
          end
          else begin
            issue(p, 1, n);
          end
        end
        drive(p);
      end
      @(negedge clk);
      finish(0, done[0]);
      finish(1, done[1]);
    end

    $display("%s: tb_soc_ram, %0d checks, %0d failed", fails == 0 ? "PASS" : "FAIL", checks,
             fails);
    $finish;
  end

  initial begin
    done[0] = 1'b1;
    done[1] = 1'b1;
  end

  // a port with no request still reads: never the word the other writes.
  // Port A idle keeps its last address, as the CPU's moves on its own
  always @(negedge clk) begin
    if (arst_n && dut.write_a && !port[1].vld) begin
      check(dut.addr_b != dut.addr_a,
            $sformatf("idle port B reads word %0d, which port A writes", dut.addr_a));
    end
    if (arst_n && dut.write_b && !port[0].vld) begin
      check(dut.addr_a != dut.addr_b,
            $sformatf("idle port A reads word %0d, which port B writes", dut.addr_b));
    end
  end

endmodule : tb_soc_ram

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
