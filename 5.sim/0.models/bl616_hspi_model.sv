// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The BL616's end of the HSPI link (hspi.sv), as its own firmware would
// drive it: the master, SPI mode 0, MSB first, SCLK at 1 / (2 x HALF).
//   write(b)  DIR = 0, CSN low, the bytes out on DAT
//   read(n)   DIR = 1, CSN low, n bytes in from DAT
//==========================================================================

module bl616_hspi_model #(
    parameter realtime HALF = 100ns  // half an SCLK period: 5 MHz
) (
    output logic sclk,
    output logic csn,
    output logic dir,
    inout  wire  dat
);
  logic dat_o = 1'b0, dat_oe = 1'b0;

  assign dat = dat_oe ? dat_o : 1'bz;

  initial begin
    sclk = 1'b0;
    csn  = 1'b1;
    dir  = 1'b0;
  end

  task automatic write(input byte b[]);
    dir    = 1'b0;
    #(HALF);
    csn    = 1'b0;
    dat_oe = 1'b1;
    foreach (b[i]) begin
      for (int k = 7; k >= 0; k--) begin
        dat_o = b[i][k];
        #(HALF);
        sclk = 1'b1;
        #(HALF);
        sclk = 1'b0;
      end
    end
    #(HALF);
    csn    = 1'b1;
    dat_oe = 1'b0;
    #(HALF * 4);
  endtask

  task automatic read(input int n, output byte b[]);
    b   = new[n];
    dir = 1'b1;
    #(HALF);
    csn = 1'b0;
    #(HALF * 2);  // the FPGA puts its first bit out
    foreach (b[i]) begin
      for (int k = 7; k >= 0; k--) begin
        sclk = 1'b1;
        b[i][k] = (dat === 1'b1);
        #(HALF);
        sclk = 1'b0;
        #(HALF);
      end
    end
    csn = 1'b1;
    #(HALF);
    dir = 1'b0;
    #(HALF * 4);
  endtask
endmodule : bl616_hspi_model

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
