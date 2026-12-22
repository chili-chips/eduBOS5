// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 6: the Copper, after the Amiga's. A list of register
//   writes, each at its line, run by the beam with no CPU.
//
//   The list: COP_N entries in block RAM (cb_pkg's cop_entry_t). The CPU
//   writes it; the Copper reads it, one entry at a time, in order.
//
//   The beam: the next line to show. In the picture it is the line shown;
//   from the blanking at its end (x = HA) it is the line after. So an
//   entry for line L runs in the blanking before L:
//     a palette entry  shows from line L on
//     a sprite's word  shows from line L + 1: the engine draws a line ahead
//
//   Each frame: in the blanking before line 0, back to entry 0. Then, per
//   entry, two clocks at least:
//     C_READ  the entry read from the RAM; again if the CPU writes that
//             very entry in this clock (write, else read: a block RAM
//             with no read-first logic)
//     C_WAIT  its line not reached: wait; reached: its write, then the
//             next entry
//   An entry with a line past the frame (1023) never runs: the end.
//
//   The writes go to the engine's bus port, between the CPU's: the CPU's
//   access has the clock, the Copper's waits for a free one (pend).
//==========================================================================

module copper
  import hdmi_pkg::*;
  import spr_pkg::*;
  import cb_pkg::*;
#(
    parameter video_mode_e MODE = MODE_1280X720_CEA  // eduSOC's HDMI
) (
    input  logic       clk,         // the pixel clock
    input  logic       srst_n,      // reset, synchronized to clk

    input  pos_t       x,           // the position the video paints
    input  pos_t       y,
    input  logic       on,          // 1: run, from the next frame

    // the list, from the CPU
    input  logic       list_we,
    input  cop_idx_t   list_waddr,
    input  cop_entry_t list_wdata,

    // the writes, to the engine's port
    input  logic       bus_busy,    // the CPU's access has this clock
    output logic       pend,        // a write waits
    output spr_addr_t  addr,
    output spr_data_t  wdata,
    output cop_idx_t   pc           // the entry read or waited on
);

  localparam vmode_t T  = vmode(MODE);
  localparam int     HA = int'(T.h.active);
  localparam int     VT = int'(T.v.total);

  //--------------------------------------
  // The list: the CPU writes, the Copper reads
  //--------------------------------------
  logic       [$bits(cop_entry_t)-1:0] list_mem                   [COP_N];  // cop_entry_t
  cop_entry_t                          entry;
  logic                                rd;  // C_READ
  logic                                rd_ok;  // the read is done

  always_ff @(posedge clk) begin
    if (list_we == 1'b1) begin
      list_mem[list_waddr] <= list_wdata;
    end
  end

  always_ff @(posedge clk) begin
    if (rd_ok == 1'b1) begin
      entry <= cop_entry_t'(list_mem[pc]);
    end
  end

  //--------------------------------------
  // The beam
  //--------------------------------------
  pos_t beam;  // the next line to show
  logic restart;  // the blanking before line 0

  always_comb begin
    if (x < pos_t'(HA)) begin
      beam = y;
    end
    else begin
      beam = (y == pos_t'(VT - 1)) ? '0 : y + 1'b1;
    end
  end

  assign restart = (x == pos_t'(HA)) & (y == pos_t'(VT - 1));

  //--------------------------------------
  // The list, an entry at a time
  //--------------------------------------
  typedef enum logic [1:0] {
    C_STOP = 2'd0,  // off, till the next frame
    C_READ = 2'd1,
    C_WAIT = 2'd2
  } cop_e;

  cop_e state;
  logic due;  // the entry's line has come, and its write can go

  assign rd    = (state == C_READ);
  assign rd_ok = rd & ~(list_we & (list_waddr == pc));
  assign due   = (pos_t'(entry.line) <= beam) & ~pend;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state <= C_STOP;
      pc    <= '0;
      pend  <= 1'b0;
      addr  <= '0;
      wdata <= '0;
    end
    else begin
      if (bus_busy == 1'b0) begin
        pend <= 1'b0;  // the write had its clock
      end
      if (restart == 1'b1) begin
        pc    <= '0;
        state <= (on == 1'b1) ? C_READ : C_STOP;
      end
      else begin
        unique case (state)
          C_READ: begin
            if (rd_ok == 1'b1) begin
              state <= C_WAIT;
            end
          end

          C_WAIT: begin
            if (due == 1'b1) begin
              pend  <= 1'b1;
              addr  <= spr_addr_t'(entry.dest);
              wdata <= entry.value;
              pc    <= pc + 1'b1;
              state <= (pc == cop_idx_t'(COP_N - 1)) ? C_STOP : C_READ;
            end
          end

          default: begin  // C_STOP
          end
        endcase
      end
    end
  end

endmodule : copper

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
