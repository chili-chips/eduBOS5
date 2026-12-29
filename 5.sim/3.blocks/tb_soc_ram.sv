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
//   3. the two ports on one word, one or both writing, in the same clock
//      or a clock apart; then port A reads the word back
// The rule of soc_ram (BEWARE): when both ports name one word and one
// writes, port A goes first and port B waits a clock (not ready, no
// write). A read already done answers in its ready clock.
// Checks:
//   - a write is ready in its clock, a read a clock later, after a wait
//   - each read word equals the model's; step 3 also the expected ones
//   - the ports never meet on a word when one writes, idle or not
// PASS or FAIL at the end.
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
  int waits = 0;  // clocks port B waited for port A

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
    soc_data_t want;  // a read: the model's word when it is read
    int        clks;  // clocks it has waited
  } req_t;

  req_t req[2];
  soc_data_t last_rd[2];  // each port's last read word

  // the word an address takes: its low AW bits
  function automatic logic [AW-1:0] word(input soc_addr_t addr);
    return addr[AW+SOC_ADDRL-1:SOC_ADDRL];
  endfunction

  // both ports on one word, one of them writing: port B must wait
  function automatic logic meet();
    return req[0].vld && req[1].vld && (word(req[0].addr) == word(req[1].addr)) &&
        ((req[0].we != '0) || (req[1].we != '0));
  endfunction

  // a new request on port p
  task automatic issue(input int p, input soc_addr_t a, input soc_we_t we, input soc_data_t wdat);
    req[p].vld  = 1'b1;
    req[p].addr = a;
    req[p].we   = we;
    req[p].wdat = wdat;
    req[p].want = model[word(a)];
    req[p].clks = 0;
  endtask

  // a random request on port p, or an idle clock
  task automatic issue_rand(input int p);
    soc_addr_t a;
    logic [31:0] r;
    r = rand32();
    if (r[2:0] == 3'd0) begin
      req[p].vld = 1'b0;
      return;
    end
    // in 8 words, or anywhere; random bits above DMEM's, in its page
    a = r[8] ? soc_addr_t'(r[11:9]) : soc_addr_t'(r[11+:AW]);
    a[27:AW+SOC_ADDRL] = r[31:AW+SOC_ADDRL+4];
    issue(p, a, r[3] ? soc_we_t'(r[7:4]) : '0, rand32());  // a write, else a read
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
  // check it, and a write goes into the model. wait_b: port B must wait
  task automatic finish(input int p, input logic wait_b, output logic done);
    logic      rdy;
    soc_data_t rdat;
    rdy  = (p == 0) ? port[0].rdy : port[1].rdy;
    rdat = (p == 0) ? port[0].rdat : port[1].rdat;
    done = 1'b1;
    if (!req[p].vld) begin
      return;
    end
    // port B waits: no write, no ready, its read not started yet
    if ((p == 1) && wait_b && ((req[1].we != '0) || (req[1].clks == 0))) begin
      waits++;
      check(!rdy, $sformatf("port 1: ready while port 0 is on word %0d", word(req[1].addr)));
      done = 1'b0;
      return;
    end
    if (!rdy) begin
      req[p].clks++;
      req[p].want = model[word(req[p].addr)];  // the word it reads now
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
      check(req[p].clks == 1, $sformatf("port %0d: a read took %0d clocks", p, req[p].clks));
      check(rdat === req[p].want,
            $sformatf("port %0d: read %h at word %0d, wants %h", p, rdat, word(req[p].addr),
                      req[p].want));
      last_rd[p] = rdat;
    end
  endtask

  //--------------------------------------
  // The clocks: a request on each port whose last one is done
  //--------------------------------------
  int   seed = 0;
  logic done[2];

  // step 3's plan: a request per port, after a few idle clocks
  typedef struct {
    int        idle;  // idle clocks before it
    logic      vld;
    soc_addr_t addr;
    soc_we_t   we;
    soc_data_t wdat;
  } plan_t;

  plan_t plan[2];

  task automatic set_plan(input int p, input int idle, input logic [AW-1:0] w, input soc_we_t we,
                          input soc_data_t wdat);
    plan[p].idle = idle;
    plan[p].vld  = 1'b1;
    plan[p].addr = soc_addr_t'(w);
    plan[p].we   = we;
    plan[p].wdat = wdat;
  endtask

  // one clock. mode 0: port A writes word n; 1: random; 2: the plan
  task automatic clock(input int mode, input int n);
    logic wait_b;
    @(posedge clk);
    #1ns;
    for (int p = 0; p < 2; p++) begin
      if (done[p]) begin
        req[p].vld = 1'b0;
        if ((mode == 0) && (p == 0)) begin
          issue(0, soc_addr_t'(n), '1, rand32());
        end
        else if (mode == 1) begin
          issue_rand(p);
        end
        else if ((mode == 2) && plan[p].vld) begin
          if (plan[p].idle > 0) begin
            plan[p].idle--;
          end
          else begin
            issue(p, plan[p].addr, plan[p].we, plan[p].wdat);
            plan[p].vld = 1'b0;
          end
        end
      end
      drive(p);
    end
    @(negedge clk);
    wait_b = meet();
    finish(0, wait_b, done[0]);
    finish(1, wait_b, done[1]);
  endtask

  // step 3: one request per port on one word, port B a clock ahead (lead
  // 1), behind (-1) or with port A (0); then port A reads the word back.
  // The words: V_OLD before, V_A or V_B as written; V_NONE: no read
  typedef enum int {
    V_OLD,
    V_A,
    V_B,
    V_NONE
  } val_t;

  task automatic pair(input string name, input logic wr_a, input logic wr_b, input int lead,
                      input logic waited, input val_t want_rd, input val_t want_end);
    logic [AW-1:0] w;
    int            w0;
    soc_data_t     v[3];  // OLD, A, B
    w    = AW'(rand32());
    v[0] = model[w];
    v[1] = rand32();
    v[2] = rand32();
    w0   = waits;
    set_plan(0, (lead > 0) ? 1 : 0, w, {SOC_BYTES{wr_a}}, v[1]);
    set_plan(1, (lead < 0) ? 1 : 0, w, {SOC_BYTES{wr_b}}, v[2]);
    repeat (6) clock(2, 0);
    if (want_rd != V_NONE) begin
      check(last_rd[wr_a ? 1 : 0] === v[want_rd],
            $sformatf("%s: the read got %h, wants %h", name, last_rd[wr_a ? 1 : 0], v[want_rd]));
    end
    check((waits > w0) == waited, $sformatf("%s: port 1 waited %0d clocks", name, waits - w0));
    set_plan(0, 0, w, '0, '0);
    repeat (3) clock(2, 0);
    check(last_rd[0] === v[want_end],
          $sformatf("%s: the word ends %h, wants %h", name, last_rd[0], v[want_end]));
  endtask

  initial begin
    if ($value$plusargs("SEED=%d", seed)) begin
      rng = 32'(seed) ^ 32'h1234_5678;
      if (rng == '0) begin
        rng = 32'h1;
      end
    end
    req[0].vld  = 1'b0;
    req[1].vld  = 1'b0;
    plan[0].vld = 1'b0;
    plan[1].vld = 1'b0;
    drive(0);
    drive(1);
    repeat (3) @(posedge clk);
    arst_n = 1'b1;

    // 1. every word, from port A; 2. both ports at random
    for (int n = 0; n < DMEM_WORDS; n++) begin
      clock(0, n);
    end
    for (int n = 0; n < N_RAND; n++) begin
      clock(1, n);
    end
    check(waits > 0, "step 2: port 1 never waited");
    repeat (4) clock(2, 0);  // the last requests end

    // 3. one word: name, A writes, B writes, B's lead, B waits, the read, the end
    pair("both write, together", 1, 1, 0, 1, V_NONE, V_B);
    pair("both write, B first", 1, 1, 1, 0, V_NONE, V_A);
    pair("both write, A first", 1, 1, -1, 0, V_NONE, V_B);
    pair("A writes, B reads, together", 1, 0, 0, 1, V_A, V_A);
    pair("A reads, B writes, together", 0, 1, 0, 1, V_OLD, V_B);
    pair("B reads, A writes a clock later", 1, 0, 1, 0, V_OLD, V_A);
    pair("A reads, B writes a clock later", 0, 1, -1, 1, V_OLD, V_B);
    pair("both read, together", 0, 0, 0, 0, V_OLD, V_OLD);

    $display("%s: tb_soc_ram, %0d checks, %0d failed", fails == 0 ? "PASS" : "FAIL", checks,
             fails);
    $finish;
  end

  initial begin
    done[0] = 1'b1;
    done[1] = 1'b1;
  end

  // the ports never meet on a word when one writes: the BEWARE collision
  always @(negedge clk) begin
    if (arst_n && (dut.write_a || dut.write_b)) begin
      check(dut.addr_a != dut.addr_b,
            $sformatf("both ports on word %0d, port %s writes", dut.addr_a,
                      dut.write_a ? "A" : "B"));
    end
  end

endmodule : tb_soc_ram

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
