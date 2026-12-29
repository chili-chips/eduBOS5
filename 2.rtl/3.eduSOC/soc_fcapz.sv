// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   On-chip debug (lab 5): fCAPZ (2.rtl/1.lib/fpgacapZero) on the FPGA's
//   JTAG port, inside eduSOC with FCAPZ = 1 (eduSOC_fcapz_top).
//
//   fCAPZ's ELA and EIO share one GW_JTAG chain (ER1). The EIO sits at
//   register 0x8000 of it, as in fCAPZ's GW1NR-9 example.
//     ELA  a logic analyzer: 64 bits x 2048 samples on clk, the probes
//          registered first (INPUT_PIPE). Probe map:
//          6.build/eduSOC.fcapz.prob; the trigger sees bits 31:0
//     EIO  virtual I/O: in = {s2, s1, led1, led0, halted},
//          out = {s2, s1, halt}
//
//   Clocks: the samples on clk, fCAPZ's JTAG side on clk_dbg, clk / 4
//   (27 MHz). fCAPZ's Gowin TAP brings TCK and the TAP's outputs into
//   clk_dbg through two flops. It acts on TCK's falling edge, so TCK must
//   stay below clk_dbg / 10 (2.7 MHz).
//
//   Crossings: the register bus, the ELA's readout and the EIO run on
//   clk_dbg. The ELA crosses to clk with toggle synchronizers (arm, reset;
//   the settings are taken at the arm) and a handshake (the capture's
//   metadata). The samples go through its dual-clock RAM. The EIO's
//   inputs cross in fCAPZ (two flops), its outputs here.
//
//   Reset: the SoC's (srst_n). The CPU's reset (the UART loader) leaves
//   the debugger as it is, so a capture can see the CPU start.
//
//   The jtag_* ports are the FPGA's dedicated JTAG pins: GW_JTAG takes
//   them, with no IO_LOC.
//==========================================================================

module soc_fcapz
  import soc_pkg::*;
(
    input  logic       clk,       // eduSOC's: 108 MHz
    input  logic       srst_n,
    input  soc_probe_t probe,
    output soc_dbg_t   ctrl,      // to eduSOC, on clk

    input  logic       jtag_tck,  // the JTAG pins 6, 5, 7, 8
    input  logic       jtag_tms,
    input  logic       jtag_tdi,
    output logic       jtag_tdo
);

  localparam int ELA_W     = 64;                // soc_probe_t
  localparam int ELA_DEPTH = 2048;
  localparam int EIO_IN_W  = 5;
  localparam int EIO_OUT_W = $bits(soc_dbg_t);  // {s2, s1, halt}

  logic                 clk_dbg;  // fCAPZ's JTAG side
  logic [    ELA_W-1:0] ela_probe;
  logic [ EIO_IN_W-1:0] eio_in;
  logic [EIO_OUT_W-1:0] eio_out;  // on clk_dbg
  logic [EIO_OUT_W-1:0] eio_out_s1, eio_out_s2;  // on clk: two flops
  logic dbg_rst;  // fCAPZ's reset, high: the SoC's, a clock longer

  fpga_clkdiv #(
      .DIV_MODE ("4")
  ) u_clk_dbg (
      .clk_in  (clk),
      .clk_out (clk_dbg)
  );

  // fCAPZ takes it in the ELA as a synchronous reset on clk, and into
  // clk_dbg through its own synchronizer: a flop of its own, not srst_n's
  // inversion that the CSR also uses
  always_ff @(negedge srst_n or posedge clk) begin : _dbg_rst
    if (srst_n == 1'b0) begin
      dbg_rst <= 1'b1;
    end
    else begin
      dbg_rst <= 1'b0;
    end
  end : _dbg_rst

  // the EIO's outputs into clk; each bit is a level of its own
  always_ff @(negedge srst_n or posedge clk) begin : _eio_sync
    if (srst_n == 1'b0) begin
      eio_out_s1 <= '0;
      eio_out_s2 <= '0;
    end
    else begin
      eio_out_s1 <= eio_out;
      eio_out_s2 <= eio_out_s1;
    end
  end : _eio_sync

  assign ctrl      = soc_dbg_t'(eio_out_s2);

  // the probes as eduSOC gives them: the map of eduSOC.fcapz.prob
  assign ela_probe = probe;

  // the EIO's inputs from a flop of clk: fCAPZ synchronizes them into
  // clk_dbg, which must see a register, not logic that can glitch
  // (halted is decoded from the core's state)
  always_ff @(negedge srst_n or posedge clk) begin : _eio_in
    if (srst_n == 1'b0) begin
      eio_in <= '0;
    end
    else begin
      eio_in <= {probe.s2, probe.s1, probe.led1, probe.led0, probe.halted};
    end
  end : _eio_in

  fcapz_ela_gowin #(
      .SAMPLE_W   (ELA_W),
      .DEPTH      (ELA_DEPTH),
      .INPUT_PIPE (1),
      .EIO_EN     (1),
      .EIO_IN_W   (EIO_IN_W),
      .EIO_OUT_W  (EIO_OUT_W)
  ) u_fcapz (
      .clk           (clk_dbg),
      .jtag_activity (  /*LINT:OK*/),  // TCK seen: not used
      .sample_clk    (clk),
      .sample_rst    (dbg_rst),
      .probe_in      (ela_probe),
      .eio_probe_in  (eio_in),
      .eio_probe_out (eio_out),
      .tms_pad_i     (jtag_tms),
      .tck_pad_i     (jtag_tck),
      .tdi_pad_i     (jtag_tdi),
      .tdo_pad_o     (jtag_tdo)
  );

endmodule : soc_fcapz

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
