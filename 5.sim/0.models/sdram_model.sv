// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// A small behavioural model of the SDRAM in the GW2AR-18 package (8 MB,
// 4 banks x 2K rows x 256 columns x 32 bits), enough for the SoC bench:
// ACTIVATE, READ and WRITE with auto-precharge, byte masks (DQM), CAS
// latency CL. Commands are taken on the rising clock edge. Read data go out
// after the edge CL-1 clocks after READ and hold until the edge after it,
// so the controller must take them at the edge CL clocks after READ.
// MODE REGISTER, REFRESH and PRECHARGE are accepted and do nothing; the
// timing (tRCD, tRP, tRC, refresh) is not checked.
//==========================================================================

module sdram_model #(
    parameter int CL = 2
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
  logic [31:0] mem      [2**21];
  logic [10:0] row      [4];
  logic [31:0] rd_data  [CL+1];
  logic [CL:0] rd_valid;
  logic [31:0] dq_out;
  logic        dq_oe;

  assign dq = dq_oe ? dq_out : 'z;

  initial begin
    rd_valid = '0;
    dq_oe    = 1'b0;
  end

  always @(posedge clk) begin
    rd_valid <= {rd_valid[CL-1:0], 1'b0};
    for (int i = 1; i <= CL; i++) begin
      rd_data[i] <= rd_data[i-1];
    end
    // the data of the READ CL-1 edges ago go out now, until the next edge
    dq_oe  <= rd_valid[CL-2];
    dq_out <= rd_data[CL-2];

    if ((cke == 1'b1) && (cs_n == 1'b0)) begin
      unique case ({ras_n, cas_n, we_n})
        3'b011: row[ba] <= addr;  // ACTIVATE
        3'b101: begin  // READ
          rd_valid[0] <= 1'b1;
          rd_data[0]  <= mem[{ba, row[ba], addr[7:0]}];
        end
        3'b100: begin  // WRITE
          for (int b = 0; b < 4; b++) begin
            if (dqm[b] == 1'b0) begin
              mem[{ba, row[ba], addr[7:0]}][b*8+:8] <= dq[b*8+:8];
            end
          end
        end
        default: begin  // MODE REGISTER, REFRESH, PRECHARGE, NOP
        end
      endcase
    end
  end
endmodule : sdram_model

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
