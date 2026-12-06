// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The CSR block on the bus: the PeakRDL-generated register file (csr.sv,
//   from 5.build/csr_build/csr.rdl) behind soc_if. The fabric gives it vld
//   for one clock an access; it answers with rd_ack or wr_ack. A write
//   answers at once, a read two clocks later: its readback mux is retimed,
//   two flop stages (5.build/MakefileCSR).
//
//   The register file decodes the low CSR_MIN_ADDR_WIDTH address bits
//   only. An address above them in the CSR page (a page kept for a later
//   peripheral, csr.rdl) does not reach it, or it would alias a register
//   below: it reads 0, a write there is dropped, a clock later.
//==========================================================================

module soc_csr
  import soc_pkg::*;
  import csr_pkg::*;
(
    soc_if.SLV        bus,
    input  csr__in_t  hwif_in,  // hardware to firmware: status
    output csr__out_t hwif_out  // firmware to hardware: control
);

  logic [31:0] wr_biten;
  logic rd_ack, wr_ack;
  soc_data_t rd_data;
  logic      csr_rst;  // PeakRDL resets on high
  logic      is_wr;
  logic      in_csr;  // the address is one the register file decodes
  logic      req;  // to the register file
  logic      oor_ack;  // the answer to an address above it

  for (genvar i = 0; i < SOC_BYTES; i++) begin : g_biten
    assign wr_biten[i*8+:8] = {8{bus.we[i]}};
  end

  assign csr_rst = ~bus.arst_n;
  assign is_wr   = |bus.we;
  assign in_csr  = ~|bus.addr[27:CSR_MIN_ADDR_WIDTH];
  assign req     = bus.vld & in_csr;

  always_ff @(negedge bus.arst_n or posedge bus.clk) begin : _oor
    if (bus.arst_n == 1'b0) begin
      oor_ack <= 1'b0;
    end
    else begin
      oor_ack <= bus.vld & ~in_csr;
    end
  end : _oor

  assign bus.rdy  = rd_ack | wr_ack | oor_ack;
  assign bus.rdat = oor_ack ? '0 : rd_data;

  // the byte address inside the register file
  logic [CSR_MIN_ADDR_WIDTH-1:0] cpuif_addr;
  assign                         cpuif_addr = {bus.addr[CSR_MIN_ADDR_WIDTH-1:SOC_ADDRL], 2'b00};

  csr u_csr (
      .clk (bus.clk),
      .rst (csr_rst),

      .s_cpuif_req          (req),
      .s_cpuif_req_is_wr    (is_wr),
      .s_cpuif_addr         (cpuif_addr),
      .s_cpuif_wr_data      (bus.wdat),
      .s_cpuif_wr_biten     (wr_biten),
      .s_cpuif_req_stall_wr (  /*LINT:OK*/),  // a write within 2 clocks of a read: the fabric's
                                              // next access comes 4 clocks later at least
      .s_cpuif_req_stall_rd (  /*LINT:OK*/),  // never stalls
      .s_cpuif_rd_ack       (rd_ack),
      .s_cpuif_rd_err       (  /*LINT:OK*/),  // soc_if has no error path
      .s_cpuif_rd_data      (rd_data),
      .s_cpuif_wr_ack       (wr_ack),
      .s_cpuif_wr_err       (  /*LINT:OK*/),  // soc_if has no error path

      .hwif_in  (hwif_in),
      .hwif_out (hwif_out)
  );

endmodule : soc_csr

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
