// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 19, part 10: is the audio clock there, and is it the right one?
//
//     clk_opl --> / 16 --> 2 flops on clk --> edges counted, 16 ms
//                                             = its frequency in kHz
//     right for 16 ms --> fm_arst_n --> the reset synchronizer --> opl_arst_n
//
//   The clock comes from a chip outside the FPGA, the MS5351M, which the
//   BL616 programs. It can be missing, wrong, or change while we run. So
//   it is measured, against the 27 MHz crystal's 108 MHz, all the time.
//   Until it is right, and whenever it stops being right, the audio side
//   is held in reset. Then the CPU's OPL3 writes are dropped, and never
//   wait for a clock that does not come.
//
//   The resets: fm_arst_n for the 108 MHz side of the crossings,
//   opl_arst_n for all of clk_opl's flops. Both go on together, at once,
//   clock or no clock. opl_arst_n goes off in step with clk_opl.
//==========================================================================

module opl_clk_mon #(
    parameter int KHZ     = 28636,  // the clock we want
    parameter int TOL_KHZ = 143,    // and how far off it may be: 0.5 %
    parameter int MEAS_MS = 16      // a measurement: 1, 2, 4, 8 or 16 ms
) (
    input  logic        arst_n,     //i
    input  logic        clk,        //i 108 MHz
    input  logic        tick_1us,   //i
    input  logic        clk_opl,    //i

    output logic [15:0] khz,        //o clk_opl, measured; it stops counting at 65 MHz
    output logic        ok,         //o clk_opl is there and right
    output logic        fm_arst_n,  //o on clk: ok, as a reset
    output logic        opl_arst_n  //o the same, for clk_opl's flops
);

  // An edge of clk_opl / 16 is 16 clocks: n edges in 16 ms are n kHz. In a
  // shorter window an edge counts for more (the benches: 1 ms, 16 kHz)
  localparam int WINDOW_US = 1000 * MEAS_MS;
  localparam int STEP_KHZ  = 16 / MEAS_MS;
  localparam int UW        = $clog2(WINDOW_US);

  // STEP_KHZ must be exact: MEAS_MS divides 16
  if ((MEAS_MS < 1) || (16 % MEAS_MS != 0)) begin : g_bad_meas
    $error("opl_clk_mon: MEAS_MS = %0d; 1, 2, 4, 8 or 16", MEAS_MS);
  end

  //--------------------------------------
  // On clk_opl: the divider, with a reset of its own. It must run while
  // the rest of the domain is held
  //--------------------------------------
  logic div_rst_pipe, div_rst_n;
  logic [3:0] div;

  always_ff @(negedge arst_n or posedge clk_opl) begin : _div_rst
    if (arst_n == 1'b0) begin
      div_rst_pipe <= 1'b0;
      div_rst_n    <= 1'b0;
    end
    else begin
      div_rst_pipe <= 1'b1;
      div_rst_n    <= div_rst_pipe;
    end
  end : _div_rst

  always_ff @(negedge div_rst_n or posedge clk_opl) begin : _div
    if (div_rst_n == 1'b0) begin
      div <= '0;
    end
    else begin
      div <= div + 4'd1;
    end
  end : _div

  //--------------------------------------
  // On clk: its rising edges, counted
  //--------------------------------------
  logic [   2:0] div_s;  // two flops to synchronize, one to see the edge
  logic [UW-1:0] us;
  logic [  15:0] n;
  logic          right;

  assign right = (n >= 16'(KHZ - TOL_KHZ)) & (n <= 16'(KHZ + TOL_KHZ));

  always_ff @(negedge arst_n or posedge clk) begin : _count
    if (arst_n == 1'b0) begin
      div_s     <= '0;
      us        <= '0;
      n         <= '0;
      khz       <= '0;
      ok        <= 1'b0;
      fm_arst_n <= 1'b0;
    end
    else begin
      div_s <= {div_s[1:0], div[3]};
      if ((div_s[2:1] == 2'b01) && (n < 16'(65536 - STEP_KHZ))) begin
        n <= n + 16'(STEP_KHZ);
      end
      if (tick_1us == 1'b1) begin
        us <= us + UW'(1);
        if (us == UW'(WINDOW_US - 1)) begin
          us        <= '0;
          n         <= '0;
          khz       <= n;
          ok        <= right;
          fm_arst_n <= right;
        end
      end
    end
  end : _count

  //--------------------------------------
  // The audio side's reset: on at once, off in step with clk_opl
  //--------------------------------------
  logic opl_rst_pipe;

  always_ff @(negedge fm_arst_n or posedge clk_opl) begin : _opl_rst
    if (fm_arst_n == 1'b0) begin
      opl_rst_pipe <= 1'b0;
      opl_arst_n   <= 1'b0;
    end
    else begin
      opl_rst_pipe <= 1'b1;
      opl_arst_n   <= opl_rst_pipe;
    end
  end : _opl_rst

endmodule : opl_clk_mon

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 19: Soundblaster
// -----------------------------------------------------------------------------
