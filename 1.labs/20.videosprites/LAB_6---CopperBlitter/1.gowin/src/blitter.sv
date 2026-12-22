// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 20, part 6: a small blitter, after the Amiga's. It draws a "bob"
//   into eduSOC's glyph RAM, one glyph (one screen cell) at a time, on the
//   RAM's second port: the screen's, free in the blanking.
//
//   One blit: glyph D, 16 rows, from the shape and the background (cb_pkg's
//   blt_job_t). Per row r:
//     the shape's row  sr = r - vofs; outside 0..15 it is 0
//     shape            ({A'[sr], A[sr]} >> shift), its low 8 bits: the
//                      shape moved right, A' its part from the left cell
//     D[r]             lf[{shape bit, B[r] bit}], bit by bit (minterm)
//
//   Four accesses a row, each when the port is free (free): read A, read
//   A', read B, write D. Read data comes the clock after; cap says whose
//   it is. One clock more after B, to keep it: B_HOLD.
//==========================================================================

module blitter
  import cb_pkg::*;
(
    input  logic       clk,     // the pixel clock
    input  logic       srst_n,  // reset, synchronized to clk

    input  blt_job_t   job,     // from the control registers
    input  logic       start,   // one clock: blit; ignored while busy
    output logic       busy,

    // the glyph RAM's second port
    output glyph_acc_t acc,
    input  logic       free,    // the port is ours this clock
    input  glyph_row_t rdata    // the clock after a read
);

  //--------------------------------------
  // The blit: the job, its row, the source row
  //--------------------------------------
  typedef enum logic [2:0] {
    B_IDLE  = 3'd0,
    B_RD_A  = 3'd1,
    B_RD_AP = 3'd2,
    B_RD_B  = 3'd3,
    B_HOLD  = 3'd4,
    B_WR    = 3'd5
  } blt_e;

  // whose read data comes now
  typedef enum logic [1:0] {
    CAP_NONE = 2'd0,
    CAP_A    = 2'd1,
    CAP_AP   = 2'd2,
    CAP_B    = 2'd3
  } cap_e;

  blt_e              state;
  blt_job_t          j;  // the job, kept for the blit
  row_t              row;  // D's row
  logic signed [5:0] sr;  // the shape's row: -15..31
  logic              sr_in;  // 0..15: the shape has this row
  row_t              srow;
  cap_e              cap;
  logic              go;  // the access has the port

  assign sr    = $signed({2'b00, row}) - $signed({j.vofs[4], j.vofs});
  assign sr_in = (sr[5:4] == 2'b00);
  assign srow  = row_t'(sr);
  assign go    = acc.req & free;
  assign busy  = (state != B_IDLE);

  //--------------------------------------
  // The rows read: A, A', B
  //--------------------------------------
  glyph_row_t        a_q;
  glyph_row_t        ap_q;
  glyph_row_t        b_q;
  logic       [15:0] pair;  // {A', A}, each 0 where it is not
  glyph_row_t        shape;

  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      a_q  <= '0;
      ap_q <= '0;
      b_q  <= '0;
    end
    else begin
      unique case (cap)
        CAP_A:   a_q <= rdata;
        CAP_AP:  ap_q <= rdata;
        CAP_B:   b_q <= rdata;
        default: ;
      endcase
    end
  end

  always_comb begin
    pair[7:0]  = ((j.a_on & sr_in) == 1'b1) ? a_q : '0;
    pair[15:8] = ((j.ap_on & sr_in) == 1'b1) ? ap_q : '0;
    shape      = glyph_row_t'(pair >> j.shift);
  end

  //--------------------------------------
  // The access of each state
  //--------------------------------------
  always_comb begin
    unique case (state)
      B_RD_A:  acc = '{req: 1'b1, we: 1'b0, addr: {j.a, srow}, wdata: '0};
      B_RD_AP: acc = '{req: 1'b1, we: 1'b0, addr: {j.ap, srow}, wdata: '0};
      B_RD_B:  acc = '{req: 1'b1, we: 1'b0, addr: {j.b, row}, wdata: '0};
      B_WR:    acc = '{req: 1'b1, we: 1'b1, addr: {j.d, row}, wdata: minterm(j.lf, shape, b_q)};
      default: acc = '0;
    endcase
  end

  //--------------------------------------
  // The steps
  //--------------------------------------
  always_ff @(negedge srst_n or posedge clk) begin
    if (srst_n == 1'b0) begin
      state <= B_IDLE;
      j     <= '0;
      row   <= '0;
      cap   <= CAP_NONE;
    end
    else begin
      cap <= CAP_NONE;
      unique case (state)
        B_IDLE: begin
          if (start == 1'b1) begin
            j     <= job;
            row   <= '0;
            state <= B_RD_A;
          end
        end

        B_RD_A: begin
          if (go == 1'b1) begin
            cap   <= CAP_A;
            state <= B_RD_AP;
          end
        end

        B_RD_AP: begin
          if (go == 1'b1) begin
            cap   <= CAP_AP;
            state <= B_RD_B;
          end
        end

        B_RD_B: begin
          if (go == 1'b1) begin
            cap   <= CAP_B;
            state <= B_HOLD;
          end
        end

        B_HOLD: begin  // b_q takes B's row now
          state <= B_WR;
        end

        B_WR: begin
          if (go == 1'b1) begin
            row   <= row + 1'b1;
            state <= (row == 4'd15) ? B_IDLE : B_RD_A;
          end
        end

        default: begin
          state <= B_IDLE;
        end
      endcase
    end
  end

endmodule : blitter

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: videosprites: hardware sprites on eduSOC
// -----------------------------------------------------------------------------
