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
//   takes 4 SDRAM clocks. Keeping a row open for the next word in it would
//   save 3 of them (lab 12, Try it yourself).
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
//   next job may start at once, as from S_IDLE.
//
//   One clock, clk (108 MHz), and ce, high every second clock (eduSOC's
//   strobe_54): the controller steps in the ce clocks only, at the SDRAM's
//   54 MHz. No second clock domain.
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
    parameter int CLK_MHZ = 108,        // clk; the SDRAM runs at half of it
    parameter int INIT_US = T_INIT_US,  // power-up wait, us (a bench may shorten it)
    parameter int REFI_NS = T_REFI_NS   // a REFRESH this often, ns (a bench may shorten it)
) (
    input  logic                         arst_n,
    input  logic                         clk,
    input  logic                         ce,       // high every second clock: the SDRAM's pace

    // the bus: a request holds until rdy
    input  logic                         vld,
    input  core_addr_t                   addr,     // a word address
    input  sdram_dqm_t                   we,       // byte write enables; none: a read
    input  sdram_data_t                  wdat,
    output logic                         rdy,      // one clock: the write is taken, or rdat
    output sdram_data_t                  rdat,     // the word read, while rdy

    // the pins
    sdram_if.MST                         pad,
    inout  wire         [DATA_WIDTH-1:0] sdram_dq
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
  localparam int REFI_CLKS = REFI_NS * 1000 / T_CK_PS;  // 843 (15.6 us), rounded down

  // how long each state stays, from its command to the next one
  localparam int WAIT_ACTIVATE = T_RCD;
  localparam int WAIT_READ = max2(T_RAS - T_RCD, 1);  // PRECHARGE: tRAS after ACTIVATE
  localparam int WAIT_WRITE = max2(T_RAS - T_RCD, T_WR);  // ... and tWR after the data
  localparam int WAIT_PRECHARGE = max2(T_RP, T_RC - T_RCD - WAIT_READ);  // tRP, tRC
  localparam int WAIT_REFRESH = T_RFC;
  localparam int WAIT_LOAD_MODE = T_MRD;
  localparam int WAIT_W = $clog2(max2(INIT_CLKS, 8));
  localparam int REFI_W = $clog2(REFI_CLKS);

  if (T_CK_PS < T_CK_CL2_NS * 1000) begin : g_too_fast
    $error(
        "sdram_ctrl: CLK_MHZ = %0d: the SDRAM clock is over 100 MHz, too fast for CL 2", CLK_MHZ
    );
  end
  if (REFI_CLKS < 4 * T_RC) begin : g_refi
    $error(
        "sdram_ctrl: REFI_NS = %0d: a REFRESH every %0d clocks leaves no time to work",
        REFI_NS,
        REFI_CLKS
    );
  end

  //--------------------------------------
  // The state machine
  //--------------------------------------
  typedef enum logic [3:0] {
    S_POWER_UP,        // NOPs, DQM high, while the SDRAM wakes up
    S_PRECHARGE_ALL,   // close every bank
    S_INIT_REFRESH_1,  // two REFRESH before the first use
    S_INIT_REFRESH_2,
    S_LOAD_MODE,       // the mode register: bursts of one word, CAS latency 2
    S_IDLE,            // every bank closed; NOPs
    S_ACTIVATE,        // a row opened
    S_READ,            // a word read: it comes CL clocks later
    S_WRITE,           // a word written, with its byte masks
    S_PRECHARGE,       // the row closed
    S_REFRESH          // a row refreshed (the SDRAM counts which)
  } state_t;

  state_t              state;
  state_t              state_n;
  logic   [WAIT_W-1:0] wait_cnt;  // SDRAM clocks to the next command, less one
  logic   [WAIT_W-1:0] wait_n;
  logic                issue;  // the next command goes out at the end of this ce clock;
                               // a flop, (wait_cnt == 0), for a short path to the pins
  logic                accept;  // a new request waits
  logic                refresh_due;

  assign accept = vld & ~rdy;  // with rdy, vld is the request being answered

  always_comb begin : _next_state
    state_n = state;
    if (issue) begin
      unique case (state)
        S_POWER_UP:       state_n = S_PRECHARGE_ALL;
        S_PRECHARGE_ALL:  state_n = S_INIT_REFRESH_1;
        S_INIT_REFRESH_1: state_n = S_INIT_REFRESH_2;
        S_INIT_REFRESH_2: state_n = S_LOAD_MODE;
        S_ACTIVATE:       state_n = (|we) ? S_WRITE : S_READ;
        S_READ, S_WRITE:  state_n = S_PRECHARGE;
        default: begin  // S_LOAD_MODE, S_IDLE, S_PRECHARGE, S_REFRESH: all closed
          if (refresh_due) begin
            state_n = S_REFRESH;
          end
          else if (accept) begin
            state_n = S_ACTIVATE;
          end
          else begin
            state_n = S_IDLE;
          end
        end
      endcase
    end
  end : _next_state

  always_comb begin : _next_wait
    wait_n = wait_cnt - 1'b1;
    if (issue) begin
      unique case (state_n)
        S_PRECHARGE_ALL, S_PRECHARGE: wait_n = WAIT_W'(WAIT_PRECHARGE - 1);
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
  // The refresh timer: due every REFI_CLKS SDRAM clocks, whatever else
  // goes on; a REFRESH takes it back
  //--------------------------------------
  logic [REFI_W-1:0] refi_cnt;
  logic              refreshing;

  assign refreshing = issue & (state_n inside {S_INIT_REFRESH_1, S_INIT_REFRESH_2, S_REFRESH});

  always_ff @(negedge arst_n or posedge clk) begin : _refresh_timer
    if (arst_n == 1'b0) begin
      refi_cnt    <= '0;
      refresh_due <= 1'b0;
    end
    else if (ce) begin
      if (refi_cnt == REFI_W'(REFI_CLKS - 1)) begin
        refi_cnt    <= '0;
        refresh_due <= 1'b1;
      end
      else begin
        refi_cnt <= refi_cnt + 1'b1;
        if (refreshing) begin
          refresh_due <= 1'b0;
        end
      end
    end
  end : _refresh_timer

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

  pins_t pin_next;

  always_comb begin : _pin_next
    pin_next.cmd   = CMD_NOP;
    pin_next.ba    = addr.ba;
    pin_next.a     = '0;
    pin_next.dqm   = '1;
    pin_next.drive = 1'b0;
    if (issue) begin
      unique case (state_n)
        S_PRECHARGE_ALL, S_PRECHARGE: begin
          pin_next.cmd   = CMD_PRECHARGE;
          pin_next.a[10] = 1'b1;  // all banks: no need to know which one is open
        end
        S_INIT_REFRESH_1, S_INIT_REFRESH_2, S_REFRESH: pin_next.cmd = CMD_REFRESH;
        S_LOAD_MODE: begin
          pin_next.cmd = CMD_LOAD_MODE;
          pin_next.ba  = '0;
          pin_next.a   = MODE_REG;
        end
        S_ACTIVATE: begin
          pin_next.cmd = CMD_ACTIVATE;
          pin_next.a   = addr.row;
        end
        S_READ: begin
          pin_next.cmd = CMD_READ;
          pin_next.a   = ROW_WIDTH'(addr.col);  // A10 = 0: no auto precharge
          pin_next.dqm = '0;  // the SDRAM sends all 4 bytes
        end
        S_WRITE: begin
          pin_next.cmd   = CMD_WRITE;
          pin_next.a     = ROW_WIDTH'(addr.col);
          pin_next.dqm   = ~we;
          pin_next.drive = 1'b1;
        end
        default: begin  // S_IDLE: a NOP
        end
      endcase
    end
  end : _pin_next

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
  logic        wr_sent;  // a WRITE went out at the last ce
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
  logic [CL:0] rd_sent;  // rd_sent[k]: a READ went out k SDRAM clocks ago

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
      rdy <= ~ce & (wr_sent | rd_sent[CL]);  // high in the next clock: a ce clock
    end
  end : _answer

endmodule : sdram_ctrl

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
