// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A model of the SDRAM in the GW2AR-18 package (8 MB, 4 banks x 2048 rows
// x 256 columns x 32 bits) that checks its user against the datasheets
// (ESMT M12L64322A (2S) rev. 1.0, Feb. 2016, -6; Micron MT48LC2M32B2,
// 64Mb x32 SDRAM rev. C 06/18, -6), the stricter value where they
// differ. Commands are taken at the rising clock edge, with CKE high and
// CS_n low.
//
// It does: ACTIVATE, READ, WRITE (with or without auto precharge, bursts
// of one word), PRECHARGE (one bank, or all with A10), REFRESH, LOAD MODE
// (the CAS latency, 2 or 3, from the mode register), byte masks (DQM).
// A READ's word goes out on DQ CL clocks later, as the chip sends it:
// unknown from tLZ after the edge CL-1 clocks after the READ, the word
// from tAC on, until tOH after the next edge, then unknown until tHZ.
//
// It checks, each a violation counted in errors (the first in first_error,
// the first MAX_SHOWN printed):
//   - power-up (ESMT "Power-up"; Micron "Initialization"): no command but
//     NOP for T_INIT_US after the first clock, DQM high meanwhile;
//     PRECHARGE all, then 2 REFRESH and LOAD MODE in either order, before
//     the first ACTIVATE
//   - the clock: no faster than tCK for the CAS latency
//   - setup tSS and hold tSH of the command, address and DQM pins around
//     each rising edge, and of DQ around a WRITE
//   - tRCD, tRAS, tRP, tRC, tRRD, tRFC, tWR between commands; no command
//     for tMRD after LOAD MODE (ESMT: any command); a READ or WRITE only
//     to an open row; ACTIVATE only to a closed bank; REFRESH and LOAD
//     MODE only with every bank closed; no row open longer than tRAS max
//   - auto precharge (A10 with READ or WRITE): the chip starts the
//     precharge itself after the word (a WRITE: tWR after it), but not
//     before tRAS min from the ACTIVATE (ESMT "Auto precharge": "internally
//     generates the timing to satisfy tRAS (min)"; Micron "Auto
//     precharge": "as if an explicit PRECHARGE ... at the earliest
//     possible time"). Not a violation: the bank is closed from then on,
//     and the next ACTIVATE there waits tRP after it
//   - DQ: no WRITE while the chip still drives a READ's word (tHZ after
//     its last edge): the two would fight on the bus
//   - DQM (ESMT, truth table note 7; Micron table 13, tDQZ): a READ's word
//     is masked by DQM 2 clocks before the edge it is taken at (read DQM
//     latency 2: the READ edge at CL 2); a WRITE's bytes by DQM at the
//     WRITE edge (latency 0)
//   - refresh: no gap of more than 8 x tREF / 4096 between two REFRESH
//     (ESMT, operating AC parameters, note 6: "a maximum of eight
//     consecutive AUTO REFRESH commands can be posted ... 8 x 15.6 us";
//     Micron sets no such limit, distributed or burst refresh within tREF
//     both meet it), 4096 REFRESH in every tREF
//     (each REFRESH within tREF of the one 4096 before it), and the data
//     fade: a row neither refreshed nor
//     opened for T_REF_US loses its words (they read as x, and faded
//     counts the row); its time runs from its first ACTIVATE, as a row
//     never opened holds no data. Which rows a REFRESH restores is the chip's secret;
//     here REFRESH n restores row n mod 2048 in two banks, 4096 of them
//     every row once
//   - a WRITE's DQ known (not x or z) in the bytes it writes
// A bench can shorten T_INIT_US and T_REF_US to test the timer quickly.
//
// For the bench: driving (the model drives DQ), mem[], and the counts.
//==========================================================================

module sdram_model #(
    parameter int T_INIT_US = 200,     // power-up: NOPs so long (ESMT 200 us, Micron 100 us)
    parameter int T_REF_US  = 64_000,  // a row keeps its data so long (tREF, 64 ms)
    parameter int MAX_SHOWN = 10       // violations printed
) (
    input  logic        clk,
    input  logic        cke,
    input  logic        cs_n,
    input  logic        ras_n,
    input  logic        cas_n,
    input  logic        we_n,
    input  logic [ 1:0] ba,
    input  logic [10:0] addr,
    input  logic [ 3:0] dqm,
    inout  wire  [31:0] dq
);
  // the datasheets' -6 timing, CL 2, the stricter of the two. ESMT:
  // "Operating AC parameter" and "AC characteristics" tables; Micron:
  // tables 12 and 13
  localparam realtime T_RCD = 18ns;  // ESMT 18, Micron 18
  localparam realtime T_RAS = 42ns;  // ESMT 42, Micron 42
  localparam realtime T_RAS_MAX = 100us;  // ESMT 100 us, Micron 120 us
  localparam realtime T_RP = 18ns;  // ESMT 18, Micron 18
  localparam realtime T_RC = 60ns;  // ESMT 60, Micron 60
  localparam realtime T_RFC = 60ns;  // ESMT tRC at auto refresh 60, Micron tRFC 60
  localparam realtime T_RRD = 12ns;  // ESMT 12, Micron 12
  localparam int T_WR_CLKS = 2;  // ESMT tRDL 2 clocks; Micron tDPL, tRDL 2 clocks
  localparam int T_MRD_CLKS = 2;  // ESMT 2 clocks (any command), Micron tMRD 2
  localparam realtime T_CK_CL2 = 10ns;  // the shortest clock for CL 2: ESMT 10, Micron 10
  localparam realtime T_CK_CL3 = 6ns;  // ESMT 6, Micron 6
  localparam realtime T_AC = 7.5ns;  // the word valid after the edge, CL 2: ESMT 7, Micron 7.5
  localparam realtime T_OH = 2ns;  // and held after the next one: ESMT 2, Micron 2
  localparam realtime T_LZ = 1ns;  // ESMT tSLZ 1, Micron 1
  localparam realtime T_HZ = 7.5ns;  // DQ let go, CL 2: ESMT tSHZ 7, Micron 7.5
  localparam realtime T_SS = 2ns;  // input setup: ESMT tSS 2, Micron tAS, tCMS, tDS 1.5
  localparam realtime T_SH = 1ns;  // input hold: ESMT tSH 1, Micron tAH, tCMH, tDH 1
  localparam int REF_ROWS = 4096;
  localparam realtime T_REF = T_REF_US * 1us;
  localparam realtime T_REF_GAP = 8 * T_REF / REF_ROWS;  // ESMT: at most 8 x 15.6 us

  logic    [31:0] mem          [2**21];  // {bank, row, column}
  realtime        t_restore    [4][2048];  // when each row last got its charge back

  // what the bench reads
  int             errors = 0;
  string          first_error = "";
  int             n_activate = 0;
  int             n_read = 0;
  int             n_write = 0;
  int             n_precharge = 0;
  int             n_refresh = 0;
  int             faded = 0;  // rows that lost their data
  realtime        max_ref_gap = 0;  // the longest time between two REFRESH
  logic           driving = 1'b0;  // the model drives DQ

  logic    [31:0] dq_drv;
  assign dq = driving ? dq_drv : 'z;

  task automatic violation(input string what);
    string s;
    s = $sformatf("%t sdram_model: %s", $realtime, what);
    if (errors == 0) begin
      first_error = s;
    end
    if (errors < MAX_SHOWN) begin
      $display("%s", s);
    end
    errors++;
  endtask

  //--------------------------------------
  // The state of the chip
  //--------------------------------------
  logic    [ 3:0] open_bank = '0;
  logic    [10:0] open_row        [4];
  realtime        t_act           [4];
  realtime        t_pre           [4];  // when each bank's last precharge began
  longint         wr_clk          [4];  // the clock of the last WRITE to each bank
  realtime        t_act_any = -1us;
  realtime        t_ref = -1us;
  longint         mrd_clk = -100;
  longint         n_clk = 0;  // rising edges so far
  realtime        t_first = -1ns;  // the first rising edge
  realtime        t_rise = -1us;  // the last one
  realtime        t_ck = 0;  // the clock period, from the last two
  realtime        t_in = 0;  // the last change of a command, address or DQM pin
  realtime        t_dq = 0;  // the last change of DQ
  realtime        t_write = -1us;  // the last WRITE edge
  bit             powered = 0;  // the power-up wait is over
  int             init_ref = 0;  // REFRESH since the power-up PRECHARGE
  bit             init_pre = 0;
  bit             mode_set = 0;
  int             cl = 2;
  int             ref_row = 0;  // the next REFRESH's rows
  bit             gap_told = 0;
  realtime        t_ref_ring      [REF_ROWS];  // the last 4096 REFRESH, by ref_row
  int             n_ref_ring = 0;
  logic    [ 3:0] ras_told = '0;  // tRAS max told, for this ACTIVATE

  initial begin
    for (int b = 0; b < 4; b++) begin
      t_act[b]  = -1us;
      t_pre[b]  = -1us;
      wr_clk[b] = -100;
      for (int r = 0; r < 2048; r++) begin
        t_restore[b][r] = -1us;  // no data yet
      end
    end
  end

  function automatic int idx(input logic [1:0] b, input logic [10:0] r, input logic [7:0] c);
    return {b, r, c};
  endfunction

  // the row gets its charge back; if it had been waiting too long, its
  // data is gone. A row never opened holds no data: nothing to lose
  task automatic restore(input int b, input int r, input string why);
    if ((t_restore[b][r] < 0) && (why != "ACTIVATE")) begin
      return;
    end
    if ((t_restore[b][r] >= 0) && ($realtime - t_restore[b][r] > T_REF)) begin
      faded++;
      violation($sformatf("%s bank %0d row %0d: not refreshed for %0.1f us (tREF %0.1f us)",
                          why, b, r, ($realtime - t_restore[b][r]) / 1us, T_REF / 1us));
      for (int c = 0; c < 256; c++) begin
        mem[idx(2'(b), 11'(r), 8'(c))] = 'x;
      end
    end
    t_restore[b][r] = $realtime;
  endtask

  //--------------------------------------
  // Setup and hold: the inputs must not move near a rising edge
  //--------------------------------------
  always @(cke or cs_n or ras_n or cas_n or we_n or ba or addr or dqm) begin
    t_in = $realtime;
    if ((t_rise >= 0) && ($realtime - t_rise < T_SH)) begin
      violation($sformatf("hold: a pin changed %0.2f ns after the clock (tSH %0.1f ns)",
                          ($realtime - t_rise) / 1ns, T_SH / 1ns));
    end
  end

  always @(dq) begin
    t_dq = $realtime;
    if (!driving && ($realtime - t_write < T_SH)) begin
      violation($sformatf("hold: DQ changed %0.2f ns after a WRITE (tSH %0.1f ns)",
                          ($realtime - t_write) / 1ns, T_SH / 1ns));
    end
  end

  //--------------------------------------
  // A READ's word on DQ: from the edge CL-1 clocks after the READ
  //--------------------------------------
  int drive_id = 0;  // the newest word out: an older one lets it be

  task automatic send_word(input logic [31:0] d, input logic [3:0] mask);
    int me;
    drive_id++;
    me = drive_id;
    #(T_LZ);
    if (me == drive_id) begin
      driving = 1'b1;
      dq_drv  = 'x;
    end
    #(T_AC - T_LZ);
    if (me == drive_id) begin
      for (int b = 0; b < 4; b++) begin
        dq_drv[b*8+:8] = mask[b] ? 8'hzz : d[b*8+:8];
      end
    end
    @(posedge clk);
    #(T_OH);
    if (me == drive_id) begin
      dq_drv = 'x;
    end
    #(T_HZ - T_OH);
    if (me == drive_id) begin
      driving = 1'b0;
    end
  endtask

  logic [31:0] rd_data[4];  // rd_data[k]: the word of the READ k edges ago
  logic [ 3:0] rd_valid = '0;
  logic [ 3:0] dqm_last = '1;  // DQM at the edge before

  //--------------------------------------
  // The commands
  //--------------------------------------
  always @(posedge clk) begin : _edge
    realtime     t;
    logic [ 7:0] col;
    logic [ 3:0] closing;
    t = $realtime;

    // the clock
    if (t_rise >= 0) begin
      if (t - t_rise < ((cl == 3) ? T_CK_CL3 : T_CK_CL2)) begin
        violation($sformatf("clock period %0.2f ns, CL %0d needs %0.1f ns", (t - t_rise) / 1ns,
                            cl, ((cl == 3) ? T_CK_CL3 : T_CK_CL2) / 1ns));
      end
    end
    else begin
      t_first = t;
    end
    if (t_rise >= 0) begin
      t_ck = t - t_rise;
    end
    t_rise = t;
    n_clk++;
    if (!powered && (t - t_first >= T_INIT_US * 1us)) begin
      powered = 1;
    end

    // setup
    if (t - t_in < T_SS) begin
      violation($sformatf("setup: a pin changed %0.2f ns before the clock (tSS %0.1f ns)",
                          (t - t_in) / 1ns, T_SS / 1ns));
    end
    if ($isunknown({cke, cs_n, ras_n, cas_n, we_n})) begin
      violation("CKE, CS_n, RAS_n, CAS_n or WE_n unknown at a clock edge");
    end

    // the words of earlier READs: each goes out masked by DQM 2 edges
    // before the one it is taken at, the edge before this one
    for (int k = 3; k > 0; k--) begin
      rd_data[k] = rd_data[k-1];
    end
    rd_valid = {rd_valid[2:0], 1'b0};
    if (rd_valid[cl-1]) begin
      fork
        automatic logic [31:0] word = rd_data[cl-1];  // taken now, at the fork
        automatic logic [3:0] mask = dqm_last;
        send_word(word, mask);
      join_none
    end
    dqm_last = dqm;

    // refresh: not too long without one
    if (mode_set && !gap_told && (t - t_ref > T_REF_GAP)) begin
      gap_told = 1;
      violation($sformatf("no REFRESH for %0.1f us (at most %0.1f us)", (t - t_ref) / 1us,
                          T_REF_GAP / 1us));
    end

    // tRAS max: no row open too long
    for (int b = 0; b < 4; b++) begin
      if (open_bank[b] && !ras_told[b] && (t - t_act[b] > T_RAS_MAX)) begin
        ras_told[b] = 1'b1;
        violation($sformatf("tRAS max: a row open in bank %0d for %0.1f us (at most %0.1f us)",
                            b, (t - t_act[b]) / 1us, T_RAS_MAX / 1us));
      end
    end

    if ((cke === 1'b1) && (cs_n === 1'b0) && !(ras_n && cas_n && we_n)) begin
      col = addr[7:0];
      if (!powered) begin
        violation($sformatf("a command %0.1f us after power-up: wait %0d us first",
                            (t - t_first) / 1us, T_INIT_US));
      end
      if (n_clk - mrd_clk < T_MRD_CLKS) begin
        violation($sformatf("tMRD: a command %0d clock(s) after LOAD MODE", n_clk - mrd_clk));
      end
      unique case ({ras_n, cas_n, we_n})
        3'b011: begin  // ACTIVATE
          n_activate++;
          if (!(init_pre && (init_ref >= 2) && mode_set)) begin
            violation("ACTIVATE before PRECHARGE, 2 REFRESH and LOAD MODE");
          end
          if (open_bank[ba]) begin
            violation($sformatf("ACTIVATE bank %0d: a row is open there", ba));
          end
          if (t - t_pre[ba] < T_RP) begin
            violation($sformatf("tRP: ACTIVATE %0.1f ns after the precharge of bank %0d",
                                (t - t_pre[ba]) / 1ns, ba));
          end
          if (t - t_act[ba] < T_RC) begin
            violation($sformatf("tRC: ACTIVATE %0.1f ns after the last one in bank %0d",
                                (t - t_act[ba]) / 1ns, ba));
          end
          if (t - t_act_any < T_RRD) begin
            violation($sformatf("tRRD: ACTIVATE %0.1f ns after one in another bank",
                                (t - t_act_any) / 1ns));
          end
          if (t - t_ref < T_RFC) begin
            violation($sformatf("tRFC: ACTIVATE %0.1f ns after a REFRESH", (t - t_ref) / 1ns));
          end
          restore(ba, addr, "ACTIVATE");
          ras_told[ba]  = 1'b0;
          open_bank[ba] = 1'b1;
          open_row[ba]  = addr;
          t_act[ba]     = t;
          t_act_any     = t;
        end

        3'b101, 3'b100: begin  // READ, WRITE
          if (!open_bank[ba]) begin
            violation($sformatf("%s bank %0d: no row open", we_n ? "READ" : "WRITE", ba));
          end
          else begin
            if (t - t_act[ba] < T_RCD) begin
              violation($sformatf("tRCD: %s %0.1f ns after ACTIVATE", we_n ? "READ" : "WRITE",
                                  (t - t_act[ba]) / 1ns));
            end
            if (we_n) begin  // READ
              n_read++;
              rd_data[0]  = mem[idx(ba, open_row[ba], col)];
              rd_valid[0] = 1'b1;
            end
            else begin  // WRITE
              n_write++;
              t_write = t;
              if (driving) begin
                violation("WRITE while the SDRAM still drives a READ's word on DQ (tHZ)");
              end
              wr_clk[ba] = n_clk;
              if (t - t_dq < T_SS) begin
                violation($sformatf("setup: DQ changed %0.2f ns before a WRITE",
                                    (t - t_dq) / 1ns));
              end
              for (int b = 0; b < 4; b++) begin
                if (dqm[b] == 1'b0) begin
                  if ($isunknown(dq[b*8+:8])) begin
                    violation($sformatf("WRITE: DQ byte %0d unknown (%h)", b, dq[b*8+:8]));
                  end
                  mem[idx(ba, open_row[ba], col)][b*8+:8] = dq[b*8+:8];
                end
              end
            end
            if (addr[10]) begin  // auto precharge: after the word, or tWR after
              // it, and not before tRAS min: the chip waits for that itself
              open_bank[ba] = 1'b0;
              t_pre[ba]     = t + (we_n ? 1 : T_WR_CLKS) * t_ck;
              if (t_pre[ba] < t_act[ba] + T_RAS) begin
                t_pre[ba] = t_act[ba] + T_RAS;
              end
            end
          end
        end

        3'b010: begin  // PRECHARGE: bank ba, or all with A10
          n_precharge++;
          closing = addr[10] ? 4'hf : (4'b0001 << ba);
          for (int b = 0; b < 4; b++) begin
            if (closing[b]) begin
              if (open_bank[b]) begin
                if (t - t_act[b] < T_RAS) begin
                  violation($sformatf("tRAS: PRECHARGE %0.1f ns after ACTIVATE in bank %0d",
                                      (t - t_act[b]) / 1ns, b));
                end
                if (n_clk - wr_clk[b] < T_WR_CLKS) begin
                  violation($sformatf("tWR: PRECHARGE %0d clock(s) after a WRITE in bank %0d",
                                      n_clk - wr_clk[b], b));
                end
                t_pre[b] = t;
              end
              open_bank[b] = 1'b0;
            end
          end
          if (addr[10] && !init_pre) begin
            init_pre = 1;
            init_ref = 0;
          end
        end

        3'b001: begin  // REFRESH
          n_refresh++;
          if (|open_bank) begin
            violation("REFRESH with a row open");
          end
          for (int b = 0; b < 4; b++) begin
            if (t - t_pre[b] < T_RP) begin
              violation($sformatf("tRP: REFRESH %0.1f ns after a precharge", (t - t_pre[b]) / 1ns));
            end
          end
          if (t - t_ref < T_RFC) begin
            violation($sformatf("tRFC: REFRESH %0.1f ns after a REFRESH", (t - t_ref) / 1ns));
          end
          if (mode_set && (t - t_ref > max_ref_gap)) begin
            max_ref_gap = t - t_ref;
          end
          // 4096 in every tREF: this one within tREF of the one 4096 before
          if ((n_ref_ring >= REF_ROWS) && (t - t_ref_ring[ref_row] > T_REF)) begin
            violation($sformatf("tREF: 4096 REFRESH in %0.1f us (at most %0.1f us)",
                                (t - t_ref_ring[ref_row]) / 1us, T_REF / 1us));
          end
          t_ref_ring[ref_row] = t;
          n_ref_ring++;
          t_ref    = t;
          gap_told = 0;
          init_ref++;
          restore({ref_row[11], 1'b0}, ref_row[10:0], "REFRESH");
          restore({ref_row[11], 1'b1}, ref_row[10:0], "REFRESH");
          ref_row = (ref_row + 1) % REF_ROWS;
        end

        3'b000: begin  // LOAD MODE
          if (|open_bank) begin
            violation("LOAD MODE with a row open");
          end
          if (!init_pre) begin  // the 2 REFRESH may come before or after it
            violation("LOAD MODE before the power-up PRECHARGE");
          end
          if (t - t_ref < T_RFC) begin
            violation($sformatf("tRFC: LOAD MODE %0.1f ns after a REFRESH", (t - t_ref) / 1ns));
          end
          if (addr[2:0] != 3'd0) begin
            violation($sformatf("LOAD MODE: burst length code %0d; the model does one word",
                                addr[2:0]));
          end
          if ((addr[6:4] != 3'd2) && (addr[6:4] != 3'd3)) begin
            violation($sformatf("LOAD MODE: CAS latency %0d; 2 or 3", addr[6:4]));
          end
          else begin
            cl = addr[6:4];
          end
          if ((addr[10:7] != 4'd0) || (ba != 2'd0)) begin
            violation("LOAD MODE: A10..A7 and BA must be 0");
          end
          mode_set = 1;
          mrd_clk  = n_clk;
        end

        default: begin  // BURST STOP: nothing to stop in one-word bursts
        end
      endcase
    end
    else if (!mode_set && !powered && (dqm !== 4'hf)) begin
      violation("power-up: DQM must stay high");
    end
  end : _edge

endmodule : sdram_model

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
