///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Single-Write, Dual-Port Read memory that holds both Data and Instructions
// Use this as a wrapper for FPGA specific memory instances 
///////////////////////////////////////////////////////////////////////////////      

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
   input  logic       d_we,
   input  cpu_data_t  d_wdat,
   output cpu_data_t  d_rdat
);

   localparam INSTR_NUM = 2;
   localparam ADDR_LENGTH = $bits(cpu_data_t);
   cpu_data_t i_pipe;                                      //Memory is set in pipeline-output mode

   `ifdef SIM_ONLY
      cpu_data_t [ADDR_LENGTH-INSTR_NUM:0] mem_ary;    
   `else
      cpu_addr_t d_addr_offset;                            //set data-memory segment address 
      always_comb begin : dmem_offset
         d_addr_offset = cpu_addr_t'(d_addr + INSTR_NUM);  //offset by number of instructions loaded
      end : dmem_offset
   `endif
  

      always_ff @(posedge clk) begin
         i_rdat <= i_pipe;                                 //pipelining memory output
      end
   `ifdef SIM_ONLY 
      always_ff @(posedge clk) begin                       
       //Instruction: Read-Only 
         unique case (i_addr) 
            0      : i_pipe <= 32'h003e8137;               //LUI
            1      : i_pipe <= 32'h000fa097;               //AUIPC
            default: i_pipe <= '0;
         endcase

       //Data: Write/Read 
         if (d_we == HI) begin
            mem_ary[d_addr] <= d_wdat;
         end

         d_rdat <= mem_ary[d_addr];

      end

   `else
      Gowin_MEM u_mem(             //this is both DATA and INSTRUCTION memory
         .douta(d_rdat)          , //output [31:0] douta
         .doutb(i_pipe)          , //output [31:0] doutb

         .clka(clk)              , //input clka
         .ocea(LO)               , //input ocea, invalid in bypass
         .cea(strobe)            , //input cea
         .reseta(LO)             , //input reseta
         .wrea(d_we)             , //input wrea

         .clkb(clk)              , //input clkb
         .oceb(LO)               , //input oceb, invalid in bypass
         .ceb(HI)                , //input ceb, output always used
         .resetb(LO)             , //input resetb
         .wreb(LO)               , //input wreb

         .ada(d_addr)            , //input [10:0] ada
         .dina(d_wdat)           , //input [31:0] dina
         .adb(i_addr)            , //input [10:0] adb
         .dinb(cpu_data_t'(LO))    //input [31:0] dinb
         );                        //Memory module in bypass mode, pipeline
      `endif
endmodule: MEM

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/10/21 TI: initial creation    
*/

