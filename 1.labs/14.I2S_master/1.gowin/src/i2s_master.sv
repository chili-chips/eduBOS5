// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   An I2S master: 16-bit stereo samples in, three pins out, for an I2S DAC
//   or amplifier such as the MAX98357A. One clock, no second clock domain:
//   BCLK is a pin driven by a flop, from a counter.
//
//     wr, wr_data --> FIFO --> frame shift register --> sdata
//                     2**AW     32 bits, MSB first      bclk, lrck
//
//   - BCLK: a period of 2 x BCLK_HALF clocks, low then high, from a counter
//   - a frame: 32 BCLK periods, slot 0 to 31; one sample, left and right
//   - LRCK: low for slots 0 to 15 (left), high for 16 to 31 (right): one
//     period per sample, so the sample rate is clk / (64 x BCLK_HALF)
//   - sdata: a word starts one BCLK after its LRCK edge, MSB first: the left
//     word in slots 1 to 16, the right one in 17 to 31 and 0 of the next
//     frame. This one-BCLK delay is what makes it I2S
//   - lrck and sdata change on BCLK's falling edge; the DAC takes them on
//     the rising one, half a BCLK later: half a period of setup and of hold
//   - the FIFO: at slot 1 the frame takes the next sample. An empty FIFO
//     sends a silent frame (zeros) and pulses underrun: you would hear a
//     click
//   - the start: BCLK and the frames wait for the first sample. Until the
//     FIFO holds one, the pins stay low; then the first frame carries it.
//     Only a FIFO that runs empty later is an underrun
//
//   The three pins come straight from flops, so they leave the chip
//   together, in the I/O blocks.
//==========================================================================

module i2s_master
  import lab_14_pkg::*;
#(
    parameter int BCLK_HALF = 35,  // clocks in half a BCLK period, 2 or more
    parameter int AW        = 5    // the FIFO holds 2**AW samples
) (
    input  logic           clk,
    input  logic           srst_n,

    // the FIFO's write side: a sample a clock at most
    input  logic           wr,        // take wr_data (dropped when full)
    input  sample_t        wr_data,
    output logic           full,
    output logic    [AW:0] level,     // samples waiting
    output logic           underrun,  // one clock: a frame went out silent

    // the pins
    output logic           bclk,
    output logic           lrck,
    output logic           sdata
);

  localparam int PERIOD = 2 * BCLK_HALF;   // clocks in a BCLK period
  localparam int HW     = $clog2(PERIOD);

  //--------------------------------------
  // The sample FIFO: a RAM, two pointers and a count. A LUT RAM, read
  // without a clock: mem[rd_ptr] is the oldest sample. A plain vector, not
  // sample_t: Gowin makes flops of a struct array. Up to 64 words deep: LUT
  // RAM in both tools; Gowin alone would take a block RAM
  //--------------------------------------
  (* ram_style = "distributed" *)
  logic [$bits(sample_t)-1:0] mem[2**AW]  /* synthesis syn_ramstyle = "distributed_ram" */;
  logic [AW-1:0] wr_ptr;
  logic [AW-1:0] rd_ptr;
  logic put;  // a sample goes in
  logic take;  // a frame takes one

  assign full = level[AW];  // level == 2**AW
  assign put  = wr & ~full;

  always_ff @(posedge clk) begin : _ram
    if (put == 1'b1) begin
      mem[wr_ptr] <= wr_data;
    end
  end : _ram

  always_ff @(negedge srst_n or posedge clk) begin : _fifo
    if (srst_n == 1'b0) begin
      wr_ptr <= '0;
      rd_ptr <= '0;
      level  <= '0;
    end
    else begin
      if (put == 1'b1) begin
        wr_ptr <= wr_ptr + 1'b1;
      end
      if (take == 1'b1) begin
        rd_ptr <= rd_ptr + 1'b1;
      end
      level <= level + (AW + 1)'(put) - (AW + 1)'(take);
    end
  end : _fifo

  //--------------------------------------
  // BCLK: cnt counts the clocks of a BCLK period, 0 to PERIOD - 1; the pin
  // is high for the second half. fall: cnt wraps, BCLK goes low at this
  // clock's edge, the moment to change lrck and sdata. The pin's flop takes
  // its value from cnt alone: it drives the pin and nothing else
  //--------------------------------------
  logic [HW-1:0] cnt;
  logic [HW-1:0] cnt_next;
  logic          fall;

  logic          run;  // the first sample came: BCLK runs, for good

  assign fall     = run & (cnt == HW'(PERIOD - 1));
  assign cnt_next = fall ? '0 : cnt + 1'b1;

  always_ff @(negedge srst_n or posedge clk) begin : _bclk
    if (srst_n == 1'b0) begin
      run  <= 1'b0;
      cnt  <= '0;
      bclk <= 1'b0;
    end
    else begin
      run <= run | (level != '0);
      if (run == 1'b1) begin
        cnt  <= cnt_next;
        bclk <= (cnt_next >= HW'(BCLK_HALF));
      end
    end
  end : _bclk

  //--------------------------------------
  // The frame: at each falling edge, the next slot. Slot 1 loads a sample
  // from the FIFO (or silence) and sends its MSB; the other slots send the
  // next bit of the shift register
  //--------------------------------------
  logic    [ 4:0] slot;  // the BCLK period of the frame, 0 to 31
  logic    [ 4:0] next;  // the slot that starts at this falling edge
  logic    [31:0] sh;  // the bits still to send, the next one at the top
  sample_t        frame;  // the sample slot 1 loads

  assign next  = slot + 5'd1;
  assign take  = fall & (next == 5'd1) & (level != '0);
  assign frame = (level != '0) ? sample_t'(mem[rd_ptr]) : '0;

  always_ff @(negedge srst_n or posedge clk) begin : _frame
    if (srst_n == 1'b0) begin
      slot     <= '0;
      sh       <= '0;
      lrck     <= 1'b0;
      sdata    <= 1'b0;
      underrun <= 1'b0;
    end
    else begin
      underrun <= 1'b0;
      if (fall == 1'b1) begin
        slot <= next;
        lrck <= next[4];  // slots 16 to 31: the right word's time
        if (next == 5'd1) begin
          {sdata, sh} <= {frame, 1'b0};
          underrun    <= (level == '0);
        end
        else begin
          {sdata, sh} <= {sh, 1'b0};
        end
      end
    end
  end : _frame

endmodule : i2s_master

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 14: I2S master
// -----------------------------------------------------------------------------
