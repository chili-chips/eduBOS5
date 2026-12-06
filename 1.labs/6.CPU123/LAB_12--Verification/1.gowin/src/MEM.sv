///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Single-Write, Dual-Port Read memory that holds both Data and Instructions
// Use this as a wrapper for FPGA specific memory instances 
/////////////////////////////////////////////////////////////////////////////// 
//`include "edubos5_pkg.sv"     
/* synthesis syn_ramstyle = "block_ram" */
module MEM
   import edubos5_pkg::*;
(
   input logic        clk,
   input logic     strobe,
 //Instruction port: Read-Only 
   input  cpu_addr_t  i_addr,
   output cpu_data_t  i_rdat,

 //Data port: Write/Read 
   input  cpu_addr_t  d_addr,
   input  we_bs_t     d_we,
   input  cpu_data_t  d_wdat,
   output cpu_data_t  d_rdat
);

    (* ram_style = "block" *) cpu_data_t mem_ary [512];        
    (* ram_style = "block" *) cpu_data_t mem [512];     
      cpu_data_t i_pipe;                    // Memory is set in pipeline-output mode      
      cpu_data_t d_pipe;
      // mem init
      initial begin 
         `include "imem.INIT.vh"
         `include "dmem.INIT.vh"
      end
      // writing block
      always_ff @(posedge clk) begin                       
          for (int i=0; i< 4; i++) begin
             if (d_we[i] == HI) mem_ary[d_addr[10:2]][i*8 +: 8] <= d_wdat[i*8 +: 8];
          end
      end
      
      // reading block 
      always_ff @(posedge clk) begin
         i_pipe <= mem[i_addr[8:0]];
         i_rdat <= i_pipe;                    //pipelining memory output
         d_pipe <= mem_ary[d_addr[10:2]]; 
         d_rdat <= d_pipe;
      end

endmodule: MEM
/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/10/21 TI: initial creation   
 2024/03/05 TI: Inferring instead of instancing 
*/

