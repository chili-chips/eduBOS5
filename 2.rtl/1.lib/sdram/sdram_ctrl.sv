// SPDX-FileCopyrightText: 2023 nand2mario (sdram-tang-nano-20k)
// SPDX-FileCopyrightText: 2023 Chili.CHIPS
//
// SPDX-License-Identifier: Apache-2.0

//==========================================================================
// Description:
//   Simple Controller for Tang20K SIP (Embedded) SDRAM chip.
//   This design is adapted from 'nand2mario'
//    https://github.com/nand2mario/sdram-tang-nano-20k/blob/main/src/sdram.v
//    Also see: https://www.fpga4fun.com/SDRAM2.html
//   Modified by Chili.CHIPS: SystemVerilog, 32-bit soc_if words, run on the
//   strobe_54 enable of the 108 MHz clock, auto-precharge, refresh from tick_1us.
//
//   Compared to the Gowin proprietary controller, ours is smaller and slower.
//   While theirs goes to 150MHz (SDRAM itself can do 166.7MHz, -sg6a part),
//   ours runs at 54MHz with current RAS/CAS defaults: on the 108MHz system
//   clock, in the clocks of the strobe_54 enable ('ce'). Such low clock
//   rate reduces latency. Also note that the Gowin controller is encrypted,
//   which makes it unsuitable for simulation with opensource tools.
//
//   SDRAM chiplet within FPGA package (SIP) has 64Mbit (8MBytes) capacity,
//   and is organized in 4 Banks x 2K Rows x 256 Columns x 32 bits. While
//   we don't know its exact part number, LiteX is using Elite M12L64322A.
//   Micron MT48LC2M32B2 is also suitable for model.
//
//   Default SDRAM settings are for the 54MHz rate, and offer (in 54MHz cycles):
//     - Write: Latency 2 cycles. Posted, it completes in 3 cycles.
//              Next access can start on the 4th cycle
//     - Read : Latency 4 cycles. Non-posted: Master must wait for the read
//              data to come back. Next access can start on the 5th cycle
//     - There is no overlap between Reads and Writes. There are no Bursts, but
//       only atomic 32-bit word accesses. Pipelined accesses are not supported
//       either -- The current transaction must complete for the next one to start
//     - All Reads/Writes use SDRAM Auto-Precharge. The currently accessed Bank+Row
//       is therefore always Precharged(Closed) at the end of transaction. We
//       don't leave it open for subsequent accesses. Otherwise, we'd need to
//       track active Row for each Bank, to close-then-reopened the Bank only
//       when the Row gets changed. This essentially sacrifices efficiency
//       for simplicity
//     - SDRAM needs periodic refreshes, or it will lose data. We use AutoRefresh
//       feature to make SDRAM internally generate row address. This AutoRefresh
//       is triggered by internal 'refresh' signal once every 15.625usec, so that
//       we get 4096 refreshes in 64ms. We do it every 15usec
//
// For the SDRAM requirements, see the M12L64322A data sheet (Elite).
//==========================================================================

module sdram_ctrl
  import sdram_pkg::*;
(
    //---SDRAM interface
    sdram_if.MST                         pad,
    inout  wire         [DATA_WIDTH-1:0] sdram_dq,

    //---Core interface
    input  logic                         arst_n,
    input  logic                         clk,
    input  logic                         ce,            // strobe_54: the controller and
                                                        //   the SDRAM clock run at its rate

    input  logic                         tick_1us,      // independent, precise 1us time tick
    output logic                         tick_cca15us,  // a pulse about every 15 us

    // COMMAND inputs: Expected to stay valid until 'rdy=1' comes back
    input  logic                         vld,           // 1 for access request
    input  core_addr_t                   addr,          // address in 4-byte words, max 8MB
    input  sdram_dqm_t                   we,            // active-hi, per-byte write enable
    input  sdram_data_t                  wdat,          // write data

    // RESPONSE outputs:
    output logic                         rdy,           // pulse1 (one clk) when current command
                                                        //   is accepted, or when 'rdat' comes back
    output sdram_data_t                  rdat           // read data
);

  //--------------------------------------
  // SDRAM captures all its inputs with positive edge of its CLK.
  // The controller's outputs change at the end of a 'ce' clock and stay
  // for two clocks. For eye-centered data timing, the SDRAM clock rises
  // in the middle of these two clocks, i.e. at the start of the next 'ce'
  // clock: it is high in the 'ce' clocks. It comes from a flop that drives
  // only the pin, like the other SDRAM outputs, so the clock and the
  // commands leave the chip the same way.
  always_ff @(negedge arst_n or posedge clk) begin
    if (arst_n == 1'b0) begin
      pad.clk <= 1'b0;
    end
    else begin
      pad.clk <= ~ce;  // ce alternates: high in the next clock
    end
  end

  assign pad.cke  = 1'b1;  //-\ not used,
  assign pad.cs_n = 1'b0;  //-/  always enable

  //--------------------------------------
  // DQ direction control: 1 for Read (output=HiZ); 0 for Write. One flop
  // per DQ pin, each driving its pin's enable only, so that every one can
  // sit in its pin's I/O block (an IOB flop): one flop for all 32 could
  // not, and would reach the pins through the fabric. The 32 are alike, so
  // synthesis would merge them into one: syn_preserve (Gowin) and keep
  // (Yosys) stop it
  (* syn_preserve = 1, keep *)sdram_data_t dq_hiz;
  sdram_data_t dq_out;
  sdram_data_t dq_in;

  fpga_iobuf u_pad_dq[DATA_WIDTH-1:0] (
      .pad (sdram_dq),  // IO pad for off-chip signals

      .i   (dq_out),  // i: Core value that goes to OUT pad
      .o   (dq_in),   // o: Value to core received from INP pad
      .hiz (dq_hiz)   // i: 1 to tristate OUT pad, turning it into INP
  );

  // capture returned data on the very chip boundary, every clock. The one
  // a read takes is captured at the SDRAM clock's rising edge (the start of
  // a 'ce' clock), a full SDRAM clock after the edge that sent it, and it
  // is on 'rdat' in that 'ce' clock, when 'rdy' is high
  always_ff @(posedge clk) begin
    rdat <= dq_in;
  end

  //--------------------------------------
  sdram_cmd_t sdram_cmd;

  fpga_obuf u_pad_cmd[2:0] (
      .i (sdram_cmd),  //   i: Core value that goes to OUT pad
      .o ({
        pad.ras_n,  //[2]o: Value to core received from INP pad
        pad.cas_n,  //[1]
        pad.wen_n
      })  //[0]
  );

  //--------------------------------------
  // SDRAM FSM
  //--------------------------------------
  typedef enum logic [2:0] {
    INIT    = 3'd0,
    CONFIG  = 3'd1,
    IDLE    = 3'd2,
    WRITE   = 3'd3,
    READ    = 3'd4,
    REFRESH = 3'd5
  } state_t;

  state_t state;
  t_width_t wait_cnt, next_cnt;
  logic  wait_is_15;
  assign wait_is_15 = &wait_cnt;

  logic refr_15us;  // 15usec refresh request


  // The FSM keeps its 54MHz timing: it runs in 'ce' clocks only, so each
  // of its outputs holds for two clocks. 'rdy' holds too (rdy_q), and goes
  // out in the second one, the 'ce' clock, so the master sees one pulse.
  logic rdy_q;
  logic rdy_o_q;  // rdy_q & ce, from a flop: no path from 'ce' to the masters
  always_ff @(negedge arst_n or posedge clk) begin
    if (arst_n == 1'b0) begin
      rdy_o_q <= 1'b0;
    end
    else begin
      rdy_o_q <= rdy_q & ~ce;  // the next clock is the 'ce' one
    end
  end
  assign rdy = rdy_o_q;

  //saturate upon reaching max
  always_comb begin
    if (wait_is_15 == 1'b1) begin
      next_cnt = wait_cnt;
    end
    else begin
      next_cnt = wait_cnt + t_width_t'(1);
    end
  end


  always_ff @(negedge arst_n or posedge clk) begin
    if (arst_n == 1'b0) begin
      state     <= INIT;

      sdram_cmd <= CMD_NOP;
      pad.ba    <= '0;
      pad.addr  <= '0;
      pad.dqm   <= '1;
      dq_out    <= '0;
      dq_hiz    <= '1;  // turn off DQ output

      wait_cnt  <= '0;
      rdy_q     <= 1'b0;
    end
    else if (ce) begin
      unique case (state)

        //-------------------------------------------------------
        // wait at least 100us upon power-up: We wait 16 x 15usec = 240us
        INIT:
        if (tick_cca15us == 1'b1) begin
          if (wait_is_15 == 1'b1) begin
            wait_cnt <= '0;
            state    <= CONFIG;
          end
          else begin
            wait_cnt <= next_cnt;
          end
        end

        //-------------------------------------------------------
        // CONFIG sequence
        //                ___     ___     ___     ___     __      ___     __      ___
        //  clk      \___/   \___/   \___/   \.../   \___/ ...___/   \___/ ...___/   \_
        //  wait_cnt    0|      1|      2| ...  5|      6| ...  9|     10| ... 11|
        //               |       |       |       |       |       |       |       |
        //  cmd          |PC_All |Refresh|  NOP  |Refresh|  NOP  |  MRD  | NOP   | _next_
        //               '-T_RP--'----  T_RC  ---'----  T_RC  ---'------T_MRD----'
        //
        CONFIG: begin
          wait_cnt <= next_cnt;

          unique case (wait_cnt)
            0: begin
              pad.addr[10] <= 1'b1;  // Precharge-All-Banks
              sdram_cmd    <= CMD_PRECHARGE;
            end

            T_RP:        sdram_cmd <= CMD_REFRESH;  // 1st AutoRefresh
            T_RP + T_RC: sdram_cmd <= CMD_REFRESH;  // 2nd AutoRefresh

            T_RP + T_RC * 2: begin  // set Mode_Reg
              sdram_cmd      <= CMD_LOAD_MODE;
              pad.addr[10:0] <= MODE_REG;
            end

            // -1 because IDLE needs one clock to dispatch next command
            T_RP + T_RC * 2 + T_MRD - 1: begin
              sdram_cmd <= CMD_NOP;
              state     <= IDLE;
            end

            default: sdram_cmd <= CMD_NOP;
          endcase
        end

        //-------------------------------------------------------
        // Wait for READ/WRITE, or REFRESH (lowest priority),
        //  then dispatch with next command already enqueued
        //
        IDLE: begin
          wait_cnt <= 4'd1;
          rdy_q    <= 1'b0;

          if ({vld, rdy_q} == 2'b10) begin
            // Activate Bank+Row for new VLD. For just in case, we
            // also enforce RDY to be inactive. That's to prevent
            // prior VLD from triggering another transfer. Strictly
            // speaking, such condition is not needed
            sdram_cmd <= CMD_ACTIVATE;
            pad.ba    <= addr.ba;
            pad.addr  <= addr.row;
            state     <= |we ? WRITE : READ;
          end
          else if (refr_15us == 1'b1) begin
            // AutoRefresh: No need for Precharge-All, b/c
            // all our R/W are done with Auto-Precharge
            sdram_cmd <= CMD_REFRESH;
            state     <= REFRESH;
          end
          else begin
            sdram_cmd <= CMD_NOP;
          end
        end  // case: IDLE

        //-------------------------------------------------------
        // WRITE. Posted transaction: Latency=2. Duration=3. Next=4th
        //
        //         | IDLE  |          WRITE        | IDLE
        //         |___    |___     ___     ___    |___     ___
        //  clk    / 0 \___/ 1 \___/ 2 \___/ 3 \___/ 4 \___/ 5 \___/
        //  wait_cnt       |      1|      2|      3|      4|      5|
        //                 |       |                       |
        //                 '-T_RCD-'-------T_WR+T_RP-------'
        //          _______ _______________         ________
        //  vld.WR /       \_______________\_______/________
        //  cmd            |Activ- | Write |  NOP  |  NOP  | _Next_
        //  wdat                ate| Wdat  |
        //                         |_______|
        //  rdy    ________________/  rdy  \______________________
        //
        WRITE: begin
          wait_cnt <= next_cnt;

          unique case (wait_cnt)
            T_RCD: begin
              sdram_cmd               <= CMD_WRITE;
              pad.addr[10]            <= 1'b1;  // set AutoPrecharge
              pad.addr[9 : COL_WIDTH] <= '0;  // unused
              pad.addr[COL_WIDTH-1:0] <= addr.col;

              pad.dqm                 <= ~we;  // WE is active-high, whereas DQM is Mask
              dq_out                  <= wdat;
              dq_hiz                  <= '0;  // DQ output on
              rdy_q                   <= 1'b1;  // command captured: Release bus hold
            end

            T_RCD + 4'd1: begin
              sdram_cmd <= CMD_NOP;
              dq_hiz    <= '1;
              rdy_q     <= 1'b0;
            end

            // -1 because IDLE needs one clock to dispatch next command
            T_RCD + T_WR + T_RP - 1: begin
              state <= IDLE;
            end

            default: begin
            end
          endcase  // unique case (wait_cnt)
        end

        //-------------------------------------------------------
        // READ. Non-posted transaction. Latency=4. Duration=4. Next=5th
        //
        //         | IDLE  |          READ                 | IDLE  |
        //         |___    |___     ___     ___     ___    |___    |
        //  clk    / 0 \___/ 1 \___/ 2 \___/ 3 \___/ 4 \___/ 5 \___/
        //  wait_cnt       |      2|      3|      4|      5|       |
        //                 |       |               |
        //                 '-T_RCD-'------T_CL-----'
        //          _______ _______________________________ _______
        //  vld.RD /       \_______________________________\_______
        //  cmd            |Activ- | Read  |  NOP  |  NOP  |  NOP  | _Next_
        //                 |   ate |       |       |       |
        //                                         |_______|
        //  rdy    ________________________________/  rdy  \_______
        //
        //              ___    |___    |___    |___    |___     ___
        //  IO_clk \_0_/   \_1_/   \_2_/   \_3_/   \_4_/   \_5_/   \
      //                     |       |       |   ____|_
      //  DQ     ____________________________|__/    | \__________
      //                                     |  \____|_/
      //                                SDRAM|8ns.max|2ns.min
      //                                     '18.5ns-'
      //  DQ+FPGA IO(5ns)+tSU(2ns)                  _|____
      //         __________________________________/ |    \________
      //                                           \_|____/
      //                                             |_______
      //  rdat   ____________________________________/       \____
      //                                             \_______/
          READ: begin
          wait_cnt <= next_cnt;

          unique case (wait_cnt)
            T_RCD: begin
              sdram_cmd               <= CMD_READ;
              pad.addr[10]            <= 1'b1;  // set AutoPrecharge
              pad.addr[9 : COL_WIDTH] <= '0;  // unused
              pad.addr[COL_WIDTH-1:0] <= addr.col;

              pad.dqm                 <= '0;  // all bytes are used for read
            end

            T_RCD + T_CL: begin
              sdram_cmd <= CMD_NOP;
              rdy_q     <= 1'b1;
            end

            T_RCD + T_CL + 1: begin
              rdy_q <= 1'b0;
              state <= IDLE;
            end

            default: sdram_cmd <= CMD_NOP;
          endcase  // unique case (wait_cnt)
        end

        //-------------------------------------------------------
        // REFRESH: Duration=3. Next=4th
        //
        //          | IDLE  |        REFRESH        | IDLE
        //          |___    |___     ___     ___    |___     ___
        // clk      / 0 \___/ 1 \___/ 2 \___/ 3 \___/ 4 \___/ 5 \___
        // wait_cnt                1|      2|      3|      4|      5|
        //                          |       |       |_______|
        // vld      ________________________________/_______
        //           _______
        // refr_15us/       \_______________________________
        // cmd              |Refresh|  NOP  |  NOP  |  NOP  | _Next_
        //                  '------------- T_RC ------------'
        //  rdy     ___low___________________________________
        //
        REFRESH: begin
          wait_cnt  <= next_cnt;
          sdram_cmd <= CMD_NOP;

          // -1 because IDLE needs one clock to dispatch next command
          if (wait_cnt == (T_RC - 1)) begin
            state <= IDLE;
          end
        end

        //-------------------------------------------------------
        // safety clause
        default: begin
        end
      endcase  // unique case (state)
    end
  end  // always_ff @ (negedge arst_n or posedge clk)


  //-----------------------------------------------------
  // Refresh timebase generator:
  //  - tick_1us is a pulse1 that occurs with 1us periodicity
  //
  //  - refr_15us has periodicity of 15us, which is slightly
  //    faster than the 15.625usec needed for SDRAM Refresh.
  //    Since Refresh has lower priority than Read and Write
  //    accesses (has to wait for them to complete), this
  //    pulse is not always pulse1 -- It may get extended a
  //    few cycles, until Refresh operation is over.
  //    It's also used for the Initial 100us delay
  //-----------------------------------------------------
  logic [3:0] cnt_15us;  // counts fifteen 1us ticks
  assign      refr_15us    = (cnt_15us == 4'd15);
  assign      tick_cca15us = (cnt_15us == 4'd14) & tick_1us;

  always_ff @(negedge arst_n or posedge clk) begin
    if (arst_n == 1'b0) begin
      cnt_15us <= '0;
    end
    else if (ce) begin  // tick_1us comes in a 'ce' clock
      // generate 15 usec tick:
      //  - keep going while in INIT state (where used for >100us delay)
      //  - keep Refresh request until consumed in REFRESH or CONFIG state
      if (({state, refr_15us} == {INIT, 1'b1}) || (state inside {REFRESH, CONFIG})) begin
        cnt_15us <= '0;
      end
      else if ({tick_1us, refr_15us} == 2'b10) begin
        cnt_15us <= cnt_15us + 4'd1;
      end
    end  // else: !if(arst_n == 1'b0)
  end  // always_ff @ (negedge arst_n or posedge clk)

endmodule : sdram_ctrl

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
