// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   A controller for the 8 MB SDRAM in the GW2AR-18 package (sdram_pkg),
//   one 32-bit word at a time, for eduSOC's bus and for lab 12.
//
//   An SDRAM is a grid of tiny capacitors: 4 banks, each 2048 rows of 256
//   words. To use a word, open its row (ACTIVATE: the row goes into the
//   bank's sense amplifiers), read or write the word (READ, WRITE), then
//   close the row (PRECHARGE: it goes back into its capacitors). Each step
//   must wait for the one before: the datasheet's tRCD, tRAS, tRP, tRC.
//
//   The capacitors leak. A REFRESH reads a row and writes it back; 4096
//   of them must come every 64 ms, one about every 15.6 us. The controller
//   counts the time and slips one in between two accesses.
//
//   One access, in SDRAM clocks (54 MHz, 18.5 ns):
//
//     clock     0           1          2          3            4
//     command   ACTIVATE    READ       NOP        PRECHARGE    the next
//               row, bank   column                all banks
//               |<--tRCD--->|                     |<---tRP---->|
//               |<---------------tRAS------------>|
//               |<---------------------tRC-------------------->|
//     DQ                                          the word (CL 2 after READ)
//
//   A WRITE goes at clock 1 with its word on DQ and its byte masks on
//   DQM; then tWR before the PRECHARGE. One row is open at a time, and it
//   is closed after every access ("closed page"): simple, and every access
//   takes 4 SDRAM clocks.
//
//   Smarter and faster (lab 12, part 2), each a parameter, all 0 by
//   default (the closed page above):
//     OPEN_PAGE        keep each bank's row open: the row buffer is a
//                      cache. A hit (the row open) is READ or WRITE alone;
//                      a miss (another row open) is PRECHARGE that bank,
//                      ACTIVATE, then the access; an empty bank, ACTIVATE
//                      and the access. All rows close before a REFRESH.
//     LAZY_REFRESH     refresh while the bus is idle; while busy, owe it,
//                      up to OWED_MAX, then refresh at once
//     BANK_INTERLEAVE  the bus address as row, bank, column: neighbour
//                      1 KB rows go round the 4 banks
//     BANK_XOR         with BANK_INTERLEAVE: the row's bits XORed into
//                      the bank, so areas a power of two apart (4 KB or
//                      more) sit in different banks
//
//   Power-up (both datasheets): 200 us of NOPs with the clock running,
//   PRECHARGE all banks, 2 REFRESH, LOAD MODE (one-word bursts, CAS
//   latency 2). Then idle.
//
//   The state machine: each state is the command it sent when it came in,
//   and it stays as long as that command needs (wait_cnt, SDRAM clocks):
//
//     S_POWER_UP -> S_PRECHARGE_ALL -> S_INIT_REFRESH_1 -> S_INIT_REFRESH_2
//       -> S_LOAD_MODE -> S_IDLE
//     S_IDLE -> S_REFRESH -> S_IDLE                        (refresh first)
//     S_IDLE -> S_ACTIVATE -> S_READ or S_WRITE -> S_PRECHARGE -> S_IDLE
//
//   After S_LOAD_MODE, S_REFRESH and S_PRECHARGE every bank is closed: the
//   next job may start at once, as from S_IDLE (next_job). OPEN_PAGE adds
//   S_PRECHARGE_BANK (a miss), and S_READ, S_WRITE go to next_job too:
//
//     S_IDLE -> S_READ or S_WRITE -> S_IDLE                   (a hit)
//     S_IDLE -> S_PRECHARGE_BANK -> S_ACTIVATE -> S_READ ...  (a miss)
//     S_IDLE -> S_PRECHARGE -> S_REFRESH                      (refresh)
//
//   One clock, clk (108 MHz), and ce, high every second clock (eduSOC's
//   strobe_54): the controller steps in the ce clocks only, at the SDRAM's
//   54 MHz. No second clock domain. The clock between two ce clocks is
//   free: it plans the next step (plan), all but the request, which the
//   ce clock adds; a short path to the pin flops (see "The decision").
//
//   The pins: each comes from a flop that drives that pin and nothing
//   else, so the tools can put it in the pin's I/O block (an IOB flop),
//   with the same short delay on every pin. Gowin's rule (UG289, 4.1): the
//   flop's output drives only the pin buffer. So no pin flop holds its
//   own value through a loop back from its output: each loads, in every ce
//   clock, a value made new from the state machine (pin_next). DQ: the
//   data out and the output enables from flops (one enable flop for each
//   of the 32 pins), the data in straight into a flop; these three load
//   in every clock, as one I/O block needs. No two pins share a flop,
//   even when they always carry the same value (the pin flops).
//
//   The SDRAM clock and its phase:
//
//     clk         _/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/‾\_/
//     ce          ___/‾‾‾\___/‾‾‾\___/‾‾‾\___/‾
//     sdram_clk   ___/‾‾‾\___/‾‾‾\___/‾‾‾\___/‾   high in the ce clocks
//     pins        =======X=======X=======X=====   change at the end of a ce clock
//                    ^       ^       ^            the SDRAM takes them
//
//   The pins hold for two clocks (18.5 ns). The SDRAM clock rises in the
//   middle: 9.3 ns after they change, 9.3 ns before they change again, so
//   setup and hold are 9 ns each (the SDRAM needs 2 and 1). It comes from
//   a flop too, sdram_clk <= ~ce (so it is ce, a clock later), and leaves
//   the chip with the same delay as the commands.
//
//   Read data: the SDRAM sends a word CL = 2 of its clocks after the READ,
//   valid from tAC (7 ns) after one rising edge until tOH (2 ns) after the
//   next. The input flops take DQ at every clk edge; the one at that next
//   rising edge holds the word: a full SDRAM clock (18.5 ns) after the edge
//   that sent it, about 6 ns to spare on either side with some 5 ns out to
//   the SDRAM and back. rdat is that input flop: the word is there in the
//   clock rdy is high.
//
//   The bus (eduSOC's soc_if): vld with addr, we and wdat, held until
//   rdy, a one-clock pulse. A write is done when its word is in the pin
//   flops: rdy one SDRAM clock after the WRITE. A read gets rdy with its
//   word, CL + 1 SDRAM clocks after the READ.
//==========================================================================

module sdram_ctrl
  import sdram_pkg::*;
#(
    parameter int CLK_MHZ         = 108,        // clk; the SDRAM runs at half of it
    parameter int INIT_US         = T_INIT_US,  // power-up wait, us (a bench may shorten it)
    parameter int REFI_NS         = T_REFI_NS,  // a REFRESH this often, ns (a bench may shorten it)

    // lab 12, part 2 (0: closed page, refresh first, bank on top)
    parameter bit OPEN_PAGE       = 1'b0,       // 1: keep each bank's row open
    parameter bit LAZY_REFRESH    = 1'b0,       // 1: refresh while the bus is idle
    parameter bit BANK_INTERLEAVE = 1'b0,       // 1: addr is row, bank, column
    parameter bit BANK_XOR        = 1'b0        // 1: and the bank XORs the row in
) (
    input logic arst_n,
    input logic clk,
    input logic ce,      // high every second clock: the SDRAM's pace

    // the bus: a request holds until rdy
    input  logic        vld,
    input  core_addr_t  addr,  // a word address (BANK_INTERLEAVE: row, bank, column)
    input  sdram_dqm_t  we,    // byte write enables; none: a read
    input  sdram_data_t wdat,
    output logic        rdy,   // one clock: the write is taken, or rdat
    output sdram_data_t rdat,  // the word read, while rdy

    // the pins
          sdram_if.MST                  pad,
    inout wire         [DATA_WIDTH-1:0] sdram_dq
);

  //--------------------------------------
  // The datasheet's timing, in SDRAM clocks (at 108 MHz: 18.5 ns)
  //--------------------------------------
  localparam int T_CK_PS = 2_000_000 / CLK_MHZ;  // 18518
  localparam int T_RCD = ns_to_clks(T_RCD_NS, T_CK_PS);  // 1 (18 ns)
  localparam int T_RAS = ns_to_clks(T_RAS_NS, T_CK_PS);  // 3 (42 ns)
  localparam int T_RP = ns_to_clks(T_RP_NS, T_CK_PS);  // 1 (18 ns)
  localparam int T_RC = ns_to_clks(T_RC_NS, T_CK_PS);  // 4 (60 ns)
  localparam int T_RFC = ns_to_clks(T_RFC_NS, T_CK_PS);  // 4 (60 ns)
  localparam int T_WR = T_WR_CLKS;  // 2
  localparam int T_MRD = T_MRD_CLKS;  // 2
  localparam int INIT_CLKS = INIT_US * CLK_MHZ / 2;  // 10800 (200 us)
  localparam int REFI_DUE = REFI_NS * 1000 / T_CK_PS;  // 843 (15.6 us), rounded down

  // LAZY_REFRESH: REFRESH commands owed, at most; then one goes at once.
  // ESMT allows at most 8 x 15.6 us from one REFRESH to the next: 7 late.
  // With OPEN_PAGE, the REFRESH also closes the rows, which may stay open
  // tRAS max (100 us) only: 6 late. And a row late by them must still come
  // round in 64 ms: the timer runs 4096 + OWED_MAX times in 64 ms (841
  // SDRAM clocks either way, rounded down; 0.2 % more REFRESH)
  localparam int OWED_MAX = OPEN_PAGE ? min2(
      REF_GAP_MAX - 1, T_RAS_MAX_NS / REFI_NS
  ) : REF_GAP_MAX - 1;  // 6 or 7
  localparam int REFI_CLKS = LAZY_REFRESH ? REFI_DUE * REF_ROWS / (REF_ROWS + OWED_MAX) : REFI_DUE;

  // how long each state stays, from its command to the next one
  localparam int WAIT_ACTIVATE = T_RCD;
  // closed page: the PRECHARGE tRAS after the ACTIVATE, tWR after the data;
  // open page: the next command when rdy is out (pre_cnt keeps tRAS, tWR)
  localparam int WAIT_READ = OPEN_PAGE ? CL + 1 : max2(T_RAS - T_RCD, 1);
  localparam int WAIT_WRITE = OPEN_PAGE ? 1 : max2(T_RAS - T_RCD, T_WR);
  localparam int WAIT_PRECHARGE = max2(T_RP, T_RC - max2(T_RAS, T_RCD + 1));  // tRP, tRC
  localparam int WAIT_REFRESH = T_RFC;
  localparam int WAIT_LOAD_MODE = T_MRD;
  localparam int WAIT_W = $clog2(max2(INIT_CLKS, 8));
  localparam int REFI_W = $clog2(REFI_CLKS);
  localparam int PRE_W = $clog2(max2(T_RAS, T_WR) + 1);
  localparam int BANKS = 2 ** BANK_WIDTH;

  if (T_CK_PS < T_CK_CL2_NS * 1000) begin : g_too_fast
    $error(
        "sdram_ctrl: CLK_MHZ = %0d: the SDRAM clock is over 100 MHz, too fast for CL 2", CLK_MHZ
    );
  end
  if (BANK_XOR && !BANK_INTERLEAVE) begin : g_xor_alone
    $error("sdram_ctrl: BANK_XOR needs BANK_INTERLEAVE");
  end
  if (REFI_CLKS < 4 * T_RC) begin : g_refi
    $error(
        "sdram_ctrl: REFI_NS = %0d: a REFRESH every %0d clocks leaves no time to work",
        REFI_NS,
        REFI_CLKS
    );
  end

  //--------------------------------------
  // The address: bank, row, column. BANK_INTERLEAVE takes the bank from
  // just above the column, so the next 1 KB row is in the next bank.
  //
  // BANK_XOR also XORs the row into the bank, 2 bits at a time: bank =
  // addr[9:8] ^ row[1:0] ^ row[3:2] ^ ... ^ row[10]. Two areas a power of
  // two apart, 4 KB or more, differ in one row bit, so in their bank too;
  // without it they share a bank and fight over its open row. The row and
  // column stay as they are: only the bank moves. The XOR goes into flops
  // with the request (OPEN_PAGE), off the path to the pins
  //--------------------------------------
  core_addr_t at;  // addr, as bank, row, column

  // the row, folded into a bank number: its bits XORed, 2 at a time
  function automatic sdram_ba_t row_fold(input sdram_row_t r);
    sdram_ba_t f = '0;
    for (int i = 0; i < ROW_WIDTH; i += BANK_WIDTH) begin
      f ^= sdram_ba_t'(r >> i);
    end
    return f;
  endfunction

  if (BANK_INTERLEAVE) begin : g_interleave
    logic       [ADDR_WIDTH-1:0] addr_bits;
    sdram_ba_t                   ba_bits;  // the bank as the bus has it
    sdram_row_t                  row_bits;

    assign addr_bits = addr;
    assign ba_bits   = addr_bits[COL_WIDTH+:BANK_WIDTH];
    assign row_bits  = addr_bits[COL_WIDTH+BANK_WIDTH+:ROW_WIDTH];
    assign at.ba     = BANK_XOR ? ba_bits ^ row_fold(row_bits) : ba_bits;
    assign at.row    = row_bits;
    assign at.col    = addr_bits[0+:COL_WIDTH];
  end : g_interleave
  else begin : g_bank_on_top
    assign at = addr;
  end : g_bank_on_top

  //--------------------------------------
  // The state machine
  //--------------------------------------
  typedef enum logic [3:0] {
    S_POWER_UP,        // NOPs, DQM high, while the SDRAM wakes up
    S_PRECHARGE_ALL,   // close every bank
    S_INIT_REFRESH_1,  // two REFRESH before the first use
    S_INIT_REFRESH_2,
    S_LOAD_MODE,       // the mode register: bursts of one word, CAS latency 2
    S_IDLE,            // no command under way; NOPs
    S_ACTIVATE,        // a row opened
    S_READ,            // a word read: it comes CL clocks later
    S_WRITE,           // a word written, with its byte masks
    S_PRECHARGE,       // every row closed
    S_REFRESH,         // a row refreshed (the SDRAM counts which)
    S_PRECHARGE_BANK   // OPEN_PAGE: the row of one bank closed, for another
  } state_t;

  state_t                  state;
  state_t                  state_n;
  state_t                  job;  // the request's command, if it is taken now
  logic       [WAIT_W-1:0] wait_cnt;  // SDRAM clocks to the next command, less one
  logic       [WAIT_W-1:0] wait_n;
  logic                    issue;  // the next command goes out at the end of this ce clock;
                                   // a flop, (wait_cnt == 0), for a short path to the pins
  logic                    refresh_due;  // a REFRESH is owed
  logic                    refresh_now;  // ... and goes before the next access
  logic       [ BANKS-1:0] bank_open;  // OPEN_PAGE: a row is open in the bank
  logic                    hit;  // OPEN_PAGE: the request's row is open
  logic                    row_open;  // OPEN_PAGE: a row is open in the request's bank
  logic                    pre_ok;  // a PRECHARGE may go now: tRAS, tWR are over
  logic                    rdy_next;  // rdy in the next clock
  logic       [      CL:0] rd_sent;  // rd_sent[k]: a READ went out k SDRAM clocks ago
  logic                    wr_sent;  // a WRITE went out at the last ce

  // the request the state machine works on: the bus itself, or with
  // OPEN_PAGE the bus a clock ago (g_open_page)
  logic                    req_vld;
  core_addr_t              req;  // as bank, row, column
  sdram_dqm_t              req_we;

  //--------------------------------------
  // What the pins get with each command. Every field has a value in every
  // clock: no pin flop keeps its own
  //--------------------------------------
  typedef struct packed {
    sdram_cmd_t cmd;    // [20:18]
    sdram_ba_t  ba;     // [17:16]
    sdram_row_t a;      // [15:5] the address pins A10..A0
    sdram_dqm_t dqm;    // [4:1]  1 masks a byte
    logic       drive;  // [0]    DQ out: the WRITE's word
  } pins_t;

  pins_t pin_next;  // what the pins get at the end of this ce clock

  // the pins for the command of state s, for request r (S_IDLE: a NOP)
  function automatic pins_t pins_of(input state_t s, input core_addr_t r, input sdram_dqm_t w);
    pins_t p;
    p.cmd   = CMD_NOP;
    p.ba    = r.ba;
    p.a     = '0;
    p.dqm   = '1;
    p.drive = 1'b0;
    unique case (s)
      S_PRECHARGE_ALL, S_PRECHARGE: begin
        p.cmd   = CMD_PRECHARGE;
        p.a[10] = 1'b1;  // all banks: no need to know which one is open
      end
      S_PRECHARGE_BANK: p.cmd = CMD_PRECHARGE;  // A10 = 0: bank r.ba only
      S_INIT_REFRESH_1, S_INIT_REFRESH_2, S_REFRESH: p.cmd = CMD_REFRESH;
      S_LOAD_MODE: begin
        p.cmd = CMD_LOAD_MODE;
        p.ba  = '0;
        p.a   = MODE_REG;
      end
      S_ACTIVATE: begin
        p.cmd = CMD_ACTIVATE;
        p.a   = r.row;
      end
      S_READ: begin
        p.cmd = CMD_READ;
        p.a   = ROW_WIDTH'(r.col);  // A10 = 0: no auto precharge
        p.dqm = '0;  // the SDRAM sends all 4 bytes
      end
      S_WRITE: begin
        p.cmd   = CMD_WRITE;
        p.a     = ROW_WIDTH'(r.col);
        p.dqm   = ~w;
        p.drive = 1'b1;
      end
      default: begin  // S_IDLE, S_POWER_UP: a NOP
      end
    endcase
    return p;
  endfunction

  //--------------------------------------
  // The decision: in each ce clock, the next state and what the pins get.
  // All of it but the request is known a clock early: the state, the
  // wait, the refresh and rdy change in ce clocks only. So the free clock
  // before each ce clock works it out (plan) for the two cases: no
  // request (idle), or a request that must wait (busy: a REFRESH goes
  // first, rdy is out for it, or a command is under way); and take: a
  // request is taken now. In the ce clock only the request's own bits are
  // left (req_vld, hit, row_open, req_we): a short path to the pin flops.
  // It needs ce in every second clock
  //--------------------------------------
  typedef struct packed {
    logic   take;    // [50]   a request now is taken
    state_t idle_s;  // [49:46] the next state with no request
    state_t busy_s;  // [45:42] ... with a request that must wait
    pins_t  idle_p;  // [41:21] and their pins
    pins_t  busy_p;  // [20:0]
  } plan_t;

  plan_t plan_n;
  plan_t plan;

  always_comb begin : _plan
    state_t refresh_job;  // a REFRESH, or first close every row (OPEN_PAGE)
    state_t after;  // the next state, if no job decides it
    logic   jobs;  // this state takes the next job: a refresh or a request

    if (bank_open == '0) begin
      refresh_job = S_REFRESH;
    end
    else if (pre_ok) begin
      refresh_job = S_PRECHARGE;
    end
    else begin
      refresh_job = S_IDLE;
    end

    jobs  = 1'b0;
    after = state;
    unique case (state)
      S_POWER_UP:       after = S_PRECHARGE_ALL;
      S_PRECHARGE_ALL:  after = S_INIT_REFRESH_1;
      S_INIT_REFRESH_1: after = S_INIT_REFRESH_2;
      S_INIT_REFRESH_2: after = S_LOAD_MODE;
      S_ACTIVATE:       after = (|req_we) ? S_WRITE : S_READ;
      S_READ, S_WRITE: begin
        after = S_PRECHARGE;  // closed page
        jobs  = OPEN_PAGE;
      end
      default:          jobs = 1'b1;  // S_LOAD_MODE, S_IDLE, the PRECHARGEs, S_REFRESH
    endcase

    // LAZY_REFRESH: refresh_now only at the limit; refresh first: as soon as due
    plan_n.take   = issue & jobs & ~refresh_now & ~rdy_next;
    plan_n.idle_s = issue ? (jobs ? (refresh_due ? refresh_job : S_IDLE) : after) : state;
    plan_n.busy_s = issue ? (jobs ? (refresh_now ? refresh_job : S_IDLE) : after) : state;
    plan_n.idle_p = pins_of(issue ? plan_n.idle_s : S_IDLE, req, req_we);
    plan_n.busy_p = pins_of(issue ? plan_n.busy_s : S_IDLE, req, req_we);
  end : _plan

  always_ff @(negedge arst_n or posedge clk) begin : _plan_q
    if (arst_n == 1'b0) begin
      plan <= '{
          take: 1'b0,
          idle_s: S_POWER_UP,
          busy_s: S_POWER_UP,
          idle_p: pins_of(S_IDLE, '0, '0),
          busy_p: pins_of(S_IDLE, '0, '0)
      };
    end
    else begin
      plan <= plan_n;  // used in the next clock, a ce clock
    end
  end : _plan_q

  // the request's command: a hit goes straight on (OPEN_PAGE); an empty
  // bank first opens the row; a miss first closes the other row there
  always_comb begin : _job
    if (hit) begin
      job = (|req_we) ? S_WRITE : S_READ;
    end
    else if (row_open == 1'b0) begin
      job = S_ACTIVATE;
    end
    else if (pre_ok) begin
      job = S_PRECHARGE_BANK;
    end
    else begin
      job = S_IDLE;
    end
  end : _job

  assign state_n  = req_vld ? (plan.take ? job : plan.busy_s)                       : plan.idle_s;
  assign pin_next = req_vld ? (plan.take ? pins_of(job, req, req_we) : plan.busy_p) : plan.idle_p;

  always_comb begin : _next_wait
    wait_n = wait_cnt - 1'b1;
    if (issue) begin
      unique case (state_n)
        S_PRECHARGE_ALL, S_PRECHARGE, S_PRECHARGE_BANK: wait_n = WAIT_W'(WAIT_PRECHARGE - 1);
        S_INIT_REFRESH_1, S_INIT_REFRESH_2, S_REFRESH: wait_n = WAIT_W'(WAIT_REFRESH - 1);
        S_LOAD_MODE: wait_n = WAIT_W'(WAIT_LOAD_MODE - 1);
        S_ACTIVATE: wait_n = WAIT_W'(WAIT_ACTIVATE - 1);
        S_READ: wait_n = WAIT_W'(WAIT_READ - 1);
        S_WRITE: wait_n = WAIT_W'(WAIT_WRITE - 1);
        default: wait_n = '0;  // S_IDLE: look again in the next SDRAM clock
      endcase
    end
  end : _next_wait

  always_ff @(negedge arst_n or posedge clk) begin : _state
    if (arst_n == 1'b0) begin
      state    <= S_POWER_UP;
      wait_cnt <= WAIT_W'(INIT_CLKS - 1);
      issue    <= 1'b0;
    end
    else if (ce) begin
      state    <= state_n;
      wait_cnt <= wait_n;
      issue    <= (wait_n == '0);
    end
  end : _state

  //--------------------------------------
  // OPEN_PAGE: the row buffer of each bank is a cache. Which row is open
  // in each bank (bank_open, open_row), and when a PRECHARGE may go
  // (pre_cnt: tRAS after an ACTIVATE, tWR after a WRITE, in any bank).
  //
  // The free clock: the state machine acts in the ce clocks only, so the
  // clock between two ce clocks is free. The request goes into flops in
  // every clock (req_vld, req, req_we), and so does its lookup: the row
  // compared with the open row of all 4 banks at once, then the bank's
  // answer picked (hit, row_open). In a ce clock all the state machine
  // reads comes from flops: the bus, the address mux and the compare are
  // a clock of their own, off the path to the pins. A request that comes
  // in a ce clock waits an SDRAM clock; one right after rdy (a non-ce
  // clock) waits nothing. With rdy, req is still the request answered
  // (accept); the next ce clock sees the bus after rdy
  //--------------------------------------
  if (OPEN_PAGE) begin : g_open_page
    sdram_row_t             open_row                                             [BANKS];
    logic       [BANKS-1:0] same_row;  // the bus request's row is open in bank b
    logic       [PRE_W-1:0] pre_cnt;  // SDRAM clocks before a PRECHARGE may go
    logic       [PRE_W-1:0] pre_dec;

    for (genvar b = 0; b < BANKS; b++) begin : g_compare
      assign same_row[b] = bank_open[b] & (open_row[b] == at.row);
    end : g_compare

    always_ff @(negedge arst_n or posedge clk) begin : _request
      if (arst_n == 1'b0) begin
        req_vld  <= 1'b0;
        req      <= '0;
        req_we   <= '0;
        hit      <= 1'b0;
        row_open <= 1'b0;
      end
      else begin
        req_vld  <= vld;
        req      <= at;
        req_we   <= we;
        hit      <= same_row[at.ba];
        row_open <= bank_open[at.ba];
      end
    end : _request

    assign pre_ok  = (pre_cnt == '0);
    assign pre_dec = pre_ok ? '0 : pre_cnt - 1'b1;

    always_ff @(negedge arst_n or posedge clk) begin : _rows
      if (arst_n == 1'b0) begin
        bank_open <= '0;
        open_row  <= '{default: '0};
      end
      else if (ce && issue) begin
        unique case (state_n)
          S_ACTIVATE: begin
            bank_open[req.ba] <= 1'b1;
            open_row[req.ba]  <= req.row;
          end
          S_PRECHARGE_BANK:             bank_open[req.ba] <= 1'b0;
          S_PRECHARGE_ALL, S_PRECHARGE: bank_open <= '0;
          default: begin
          end
        endcase
      end
    end : _rows

    always_ff @(negedge arst_n or posedge clk) begin : _pre_cnt
      if (arst_n == 1'b0) begin
        pre_cnt <= '0;
      end
      else if (ce) begin
        if (issue && (state_n == S_ACTIVATE) && (pre_dec < PRE_W'(T_RAS - 1))) begin
          pre_cnt <= PRE_W'(T_RAS - 1);
        end
        else if (issue && (state_n == S_WRITE) && (pre_dec < PRE_W'(T_WR - 1))) begin
          pre_cnt <= PRE_W'(T_WR - 1);
        end
        else begin
          pre_cnt <= pre_dec;
        end
      end
    end : _pre_cnt
  end : g_open_page
  else begin : g_closed_page
    assign req_vld   = vld;  // the request straight from the bus
    assign req       = at;
    assign req_we    = we;
    assign bank_open = '0;  // every access closes its row
    assign hit       = 1'b0;
    assign row_open  = 1'b0;
    assign pre_ok    = 1'b1;
  end : g_closed_page

  //--------------------------------------
  // The refresh timer: due every REFI_CLKS SDRAM clocks, whatever else
  // goes on; a REFRESH takes it back
  //--------------------------------------
  logic [REFI_W-1:0] refi_cnt;
  logic              refi_tick;  // one more REFRESH falls due: a flop
  logic              refreshing;

  assign refreshing = issue & (state_n inside {S_INIT_REFRESH_1, S_INIT_REFRESH_2, S_REFRESH});

  always_ff @(negedge arst_n or posedge clk) begin : _refresh_timer
    if (arst_n == 1'b0) begin
      refi_cnt  <= '0;
      refi_tick <= 1'b0;
    end
    else if (ce) begin
      refi_cnt  <= refi_tick ? '0 : refi_cnt + 1'b1;
      // one count early: refi_tick is 1 while refi_cnt is REFI_CLKS - 1
      refi_tick <= (refi_cnt == REFI_W'(REFI_CLKS - 2));
    end
  end : _refresh_timer

  if (LAZY_REFRESH) begin : g_lazy
    // the REFRESH commands owed: one more each tick, one less each REFRESH;
    // during the power-up wait it stops at OWED_MAX (paid off right after)
    localparam int OWED_W = $clog2(OWED_MAX + 1);
    logic [OWED_W-1:0] owed;

    always_ff @(negedge arst_n or posedge clk) begin : _owed
      if (arst_n == 1'b0) begin
        owed <= '0;
      end
      else if (ce) begin
        if (refi_tick && !refreshing && (owed != OWED_W'(OWED_MAX))) begin
          owed <= owed + 1'b1;
        end
        else if (!refi_tick && refreshing && (owed != '0)) begin
          owed <= owed - 1'b1;
        end
      end
    end : _owed

    assign refresh_due = (owed != '0);
    assign refresh_now = (owed == OWED_W'(OWED_MAX));
  end : g_lazy
  else begin : g_refresh_first
    always_ff @(negedge arst_n or posedge clk) begin : _due
      if (arst_n == 1'b0) begin
        refresh_due <= 1'b0;
      end
      else if (ce) begin
        if (refi_tick) begin
          refresh_due <= 1'b1;
        end
        else if (refreshing) begin
          refresh_due <= 1'b0;
        end
      end
    end : _due

    assign refresh_now = refresh_due;  // before any access
  end : g_refresh_first


  //--------------------------------------
  // The pin flops: they drive their pins only. Each pin has its own flop:
  // synthesis would merge flops that always hold the same value (the 32
  // DQ enables; the 4 DQM when all writes are whole words; the SDRAM
  // clock and a ce made by a toggle flop), and one flop cannot sit in
  // several I/O blocks. syn_preserve on the variable stops Gowin; keep on
  // the always_ff, a flop of its own for each such pin, stops Yosys
  //--------------------------------------
  (* syn_preserve = 1, keep *)sdram_cmd_t  cmd_q;
  (* syn_preserve = 1, keep *)sdram_ba_t   ba_q;
  (* syn_preserve = 1, keep *)sdram_row_t  a_q;
  (* syn_preserve = 1, keep *)sdram_data_t dq_out;
  (* syn_preserve = 1, keep *)logic        sdram_clk;
  sdram_data_t dq_in;
  logic        dq_drive;  // DQ out, in this clock

  // the command and address pins: loaded in every ce clock
  (* keep *) always_ff
    @(negedge arst_n or posedge clk) begin : _pins
      if (arst_n == 1'b0) begin
        cmd_q <= CMD_NOP;
        ba_q  <= '0;
        a_q   <= '0;
      end
      else if (ce) begin
        cmd_q <= pin_next.cmd;
        ba_q  <= pin_next.ba;
        a_q   <= pin_next.a;
      end
    end : _pins

  // the byte masks, one flop each
  for (genvar b = 0; b < DATA_WIDTH / 8; b++) begin : g_dqm
    (* syn_preserve = 1, keep *) logic dqm_q;

    (* keep *) always_ff @(negedge arst_n or posedge clk) begin : _dqm
      if (arst_n == 1'b0) begin
        dqm_q <= 1'b1;
      end
      else if (ce) begin
        dqm_q <= pin_next.dqm[b];
      end
    end : _dqm

    assign pad.dqm[b] = dqm_q;
  end : g_dqm

  // the SDRAM clock: high in the clock before each ce clock (see above)
  (* keep *) always_ff
    @(negedge arst_n or posedge clk) begin : _sdram_clk
      if (arst_n == 1'b0) begin
        sdram_clk <= 1'b0;
      end
      else begin
        sdram_clk <= ~ce;
      end
    end : _sdram_clk

  assign pad.clk   = sdram_clk;
  assign pad.cke   = 1'b1;  // the clock always on
  assign pad.cs_n  = 1'b0;  // the one chip always selected
  assign pad.ras_n = cmd_q[2];
  assign pad.cas_n = cmd_q[1];
  assign pad.wen_n = cmd_q[0];
  assign pad.ba    = ba_q;
  assign pad.addr  = a_q;

  // DQ: a pin's in, out and enable flops share its I/O block, so they
  // share their clock, clock enable and reset too (nextpnr asks it). The
  // in flop takes DQ in every clock (read data, above), so the out and
  // enable flops load in every clock as well, the same value in both
  // clocks of an SDRAM clock: wdat holds from the WRITE to its rdy; the
  // enable is the WRITE in the ce clock, then wr_sent, the same WRITE
  assign dq_drive  = ce ? pin_next.drive : wr_sent;

  always_ff @(negedge arst_n or posedge clk) begin : _dq_out
    if (arst_n == 1'b0) begin
      dq_out <= '0;
    end
    else begin
      dq_out <= wdat;
    end
  end : _dq_out

  for (genvar i = 0; i < DATA_WIDTH; i++) begin : g_dq
    (* syn_preserve = 1, keep *) logic hiz;  // 1 lets the pin go

    (* keep *) always_ff
      @(negedge arst_n or posedge clk) begin : _hiz
        if (arst_n == 1'b0) begin
          hiz <= 1'b1;
        end
        else begin
          hiz <= ~dq_drive;
        end
      end : _hiz

    fpga_iobuf u_dq (
        .i   (dq_out[i]),
        .o   (dq_in[i]),
        .hiz (hiz),
        .pad (sdram_dq[i])
    );
  end : g_dq

  // the input flops: DQ in every clock; the word read is here CL SDRAM
  // clocks after the READ, in the clock rdy is high
  always_ff @(negedge arst_n or posedge clk) begin : _dq_in
    if (arst_n == 1'b0) begin
      rdat <= '0;
    end
    else begin
      rdat <= dq_in;
    end
  end : _dq_in

  //--------------------------------------
  // The answers: rdy in the ce clock one SDRAM clock after a WRITE, or
  // CL after a READ (its word in rdat then)
  //--------------------------------------
  always_ff @(negedge arst_n or posedge clk) begin : _answer
    if (arst_n == 1'b0) begin
      rd_sent <= '0;
      wr_sent <= 1'b0;
      rdy     <= 1'b0;
    end
    else begin
      if (ce) begin
        rd_sent <= {rd_sent[CL-1:0], issue & (state_n == S_READ)};
        wr_sent <= issue & (state_n == S_WRITE);
      end
      rdy <= ~ce & rdy_next;  // high in the next clock: a ce clock
    end
  end : _answer

  assign rdy_next = wr_sent | rd_sent[CL];

endmodule : sdram_ctrl

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
