// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 10: eduSOC's I2S output (i2s_audio, csr.i2s) with its pins
//   on the audio clock.
//
//     clk, 108 MHz                                  clk_opl
//     csr.i2s --> 256 samples --.
//     synth_l, synth_r --------- + --> async_fifo --> lab 14's i2s_master
//                              tick
//
//   - The registers are i2s_audio's, so the firmware does not change:
//     enable, the CPU's samples, the status, the rate
//   - tick, a sample of the OPL3, takes the place of the frame's start: at
//     each one a word goes over. A word a sample, a sample a frame, both
//     from clk_opl: the FIFO can neither fill nor run empty
//   - BCLK = clk_opl / (2 x BCLK_HALF) = 1.591 MHz; 32 BCLKs a frame:
//     576 clocks, 288 steps of the OPL3
//==========================================================================

module i2s_exact
  import csr_pkg::*;
  import lab_14_pkg::*;
#(
    parameter int BCLK_HALF = 9,     // clk_opl clocks in half a BCLK period
    parameter int OUT_HZ    = 49716  // csr.i2s.rate
) (
    input  logic                 arst_n,      //i
    input  logic                 clk,         //i
    input  csr__out_t            from_csr,    //i
    output csr__i2s__in_t        to_csr,      //o
    input  logic                 tick,        //i the OPL3 made a sample
    input  logic signed   [15:0] synth_l,     //i the card's mix for this frame
    input  logic signed   [15:0] synth_r,     //i

    input  logic                 fm_arst_n,   //i on clk: the audio side is up
    input  logic                 opl_arst_n,  //i
    input  logic                 clk_opl,     //i

    output logic                 bclk,        //o the pins
    output logic                 lrclk,       //o
    output logic                 din,         //o
    output logic                 pa_en        //o
);

  //--------------------------------------
  // The CPU's samples: 256 x 32 bits, a block RAM with one port. A read,
  // once a frame, goes first; a write waits a clock for it
  //--------------------------------------
  logic [31:0] mem[256];
  logic [7:0] wr_ptr, rd_ptr;
  logic [ 8:0] level;
  logic [31:0] rd_data;
  logic wr_pend, we, re;
  logic have;  // rd_data is this frame's sample (else silence)
  logic enable, underrun;

  assign enable = from_csr.i2s.ctrl.enable.value;
  assign re     = tick & enable & (level != '0);
  assign we     = wr_pend & ~re & ~level[8];

  always_ff @(posedge clk) begin : _ram
    if (we == 1'b1) begin
      mem[wr_ptr] <= {from_csr.i2s.data.left.value, from_csr.i2s.data.right.value};
    end
    else if (re == 1'b1) begin
      rd_data <= mem[rd_ptr];
    end
  end : _ram

  always_ff @(negedge arst_n or posedge clk) begin : _cpu
    if (arst_n == 1'b0) begin
      wr_pend  <= 1'b0;
      wr_ptr   <= '0;
      rd_ptr   <= '0;
      level    <= '0;
      have     <= 1'b0;
      underrun <= 1'b0;
      pa_en    <= 1'b0;
    end
    else begin
      pa_en <= enable;
      if (tick == 1'b1) begin
        have <= re;
      end
      // a write to a full FIFO is dropped
      if (from_csr.i2s.data_trigger.write.value == 1'b1) begin
        wr_pend <= 1'b1;
      end
      else if ((we == 1'b1) || (level[8] == 1'b1)) begin
        wr_pend <= 1'b0;
      end
      wr_ptr <= wr_ptr + 8'(we);
      rd_ptr <= rd_ptr + 8'(re);
      level  <= level + 9'(we) - 9'(re);
      if ((tick == 1'b1) && (enable == 1'b1) && (level == '0)) begin
        underrun <= 1'b1;
      end
      else if (from_csr.i2s.status.count.swacc == 1'b1) begin
        underrun <= 1'b0;
      end
    end
  end : _cpu

  always_comb begin : _to_csr
    to_csr.status.count.next    = level;
    to_csr.status.full.next     = level[8];
    to_csr.status.underrun.next = underrun;
    to_csr.rate.hz.next         = OUT_HZ;
  end : _to_csr

  //--------------------------------------
  // The frame's word: the CPU's sample plus the card's mix, clipped
  //--------------------------------------
  function automatic logic [15:0] add_clip(
      input logic signed [15:0] x,
      input logic signed [15:0] y
  );
    logic signed [16:0] s;
    s = 17'(x) + 17'(y);
    if (s > 17'sd32767) begin
      return 16'h7FFF;
    end
    else if (s < -17'sd32767) begin
      return 16'h8001;
    end
    else begin
      return s[15:0];
    end
  endfunction

  logic [31:0] word;

  assign word = {
    add_clip(have ? rd_data[31:16] : '0, synth_l), add_clip(have ? rd_data[15:0] : '0, synth_r)
  };

  //--------------------------------------
  // Over to clk_opl, and out
  //--------------------------------------
  logic w_empty, w_full;
  logic [31:0] w;

  logic  w_rd;
  assign w_rd = ~w_full;

  async_fifo #(
      .DW (32),
      .AW (2)
  ) u_fifo (
      .wr_arst_n (fm_arst_n),
      .wr_clk    (clk),
      .wr        (tick),
      .din       (word),
      .full      (  /*LINT:OK*/),  // a word a frame in, one out
      .drained   (  /*LINT:OK*/),
      .rd_arst_n (opl_arst_n),
      .rd_clk    (clk_opl),
      .rd        (w_rd),
      .dout      (w),
      .empty     (w_empty)
  );

  logic    w_wr;
  sample_t w_sample;
  assign w_wr     = ~w_empty;
  assign w_sample = sample_t'(w);

  i2s_master #(
      .BCLK_HALF (BCLK_HALF),
      .AW        (2)
  ) u_i2s (
      .clk      (clk_opl),
      .srst_n   (opl_arst_n),
      .wr       (w_wr),
      .wr_data  (w_sample),
      .full     (w_full),
      .level    (  /*LINT:OK*/),
      .underrun (  /*LINT:OK*/),  // the bench checks it
      .bclk     (bclk),
      .lrck     (lrclk),
      .sdata    (din)
  );

endmodule : i2s_exact

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
