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
module MEM
   import edubos5_pkg::*;
(
   input logic        clk,
  // input logic     strobe, sorry strobe, saving logic
 //Instruction port: Read-Only 
   input  cpu_addr_t  i_addr,
   output cpu_data_t  i_rdat,

 //Data port: Write/Read 
   input  cpu_addr_t  d_addr,
   input  logic [3:0]     d_we,
   input  cpu_data_t  d_wdat,
   output cpu_data_t  d_rdat
);


   `ifdef SIM_ONLY
      cpu_data_t i_pipe;                                      //Memory is set in pipeline-output mode
      cpu_data_t [20:0] mem_ary;    
      cpu_data_t d_pipe;
      always_ff @(posedge clk) begin                       
       //Instruction: Read-Only 
         unique case (i_addr) 
            0      : i_pipe <= 32'h3e800093;               //ADDI
            1      : i_pipe <= 32'h00102e23;               //SW
            2      : i_pipe <= 32'h02101023;               //LW
            3      : i_pipe <= 32'h02100223;
            4      : i_pipe <= 32'h02002103;
            5      : i_pipe <= 32'h02402103;
            6      : i_pipe <= 32'h01c02103;
            7      : i_pipe <= 32'h01c01183;
            8      : i_pipe <= 32'h01c00203;


            9      : i_pipe <= 32'h05e720b7;   //99034892 0x05E7270C
            10     : i_pipe <= 32'h70c08093;
            11     : i_pipe <= 32'h02100423;
            12     : i_pipe <= 32'h021004a3;
            13     : i_pipe <= 32'h02100523;
            14     : i_pipe <= 32'h021005a3;
            15     : i_pipe <= 32'h02800283;
            16     : i_pipe <= 32'h02900303;
            17     : i_pipe <= 32'h02a00383;
            18     : i_pipe <= 32'h02b00403;
            19     : i_pipe <= 32'h02801483;
            20     : i_pipe <= 32'h02a01503;
            21     : i_pipe <= 32'h02101723;
            22     : i_pipe <= 32'h02c02583;

            23     : i_pipe <= 32'h021019a3;
            24     : i_pipe <= 32'h03301603;
            25     : i_pipe <= 32'h02102aa3;
            26     : i_pipe <= 32'h03502683;
            27     : i_pipe <= 32'h02102b23;
            28     : i_pipe <= 32'h03602703;
            29     : i_pipe <= 32'h02102ba3;
            30     : i_pipe <= 32'h03702783;
            default: i_pipe <= '0;
         endcase
       //Data: Write/Read MASK FOR WRITING TO IMPLEMENT
         unique case (d_we)
            4'b0001    :mem_ary[d_addr[12:2]][7:0]   <= d_wdat[7:0];
            4'b0010    :mem_ary[d_addr[12:2]][15:8]  <= d_wdat[15:8];
            4'b0100    :mem_ary[d_addr[12:2]][23:16] <= d_wdat[23:16];
            4'b1000    :mem_ary[d_addr[12:2]][31:24] <= d_wdat[31:24];
            4'b0011    :mem_ary[d_addr[12:2]][15:0]  <= d_wdat[15:0];
            4'b0110    :mem_ary[d_addr[12:2]][23:8]  <= d_wdat[23:8];
            4'b1100    :mem_ary[d_addr[12:2]][31:16] <= d_wdat[31:16];
            4'b1110    :mem_ary[d_addr[12:2]][31:8]  <= d_wdat[31:8];
            4'b0111    :mem_ary[d_addr[12:2]][23:0]  <= d_wdat[23:0];
            4'b1111    :mem_ary[d_addr[12:2]]        <= d_wdat;
            default:  ;
         endcase
         d_pipe <= mem_ary[d_addr[12:2]]; 
         d_rdat <= d_pipe;
      end
      always_ff @(posedge clk) begin
         i_rdat <= i_pipe;                                 //pipelining memory output
      end

   `else
   //-----------------------------------------------------------------------
   //Instruction memory, single port, pipeline mode, read-only, 512x32, 16kb
   //-----------------------------------------------------------------------
      Gowin_SP_imem imem_u(
         .dout(i_rdat),                 //output [31:0] instruction
         .clk(clk),                     //input clk
         .oce(1'b1),                    //input output clock enable, active high
         .ce(1'b1),                     //input clock enable, active high
         .reset(1'b0),                  //input reset, resets output reg, active high
         .wre(1'b0),                    //input write enable, active high
         .ad(9'(i_addr)),               //input [8:0] address
         .din(32'b0)                    //input [31:0] din
      );
   //----------------------------------------------------------------
   //Data memory, single port, 2048x32, pipeline mode, 64kb, 8kB, SRAM
   //----------------------------------------------------------------
      Gowin_SP_dmem dmem_u [3:0](
         .dout(d_rdat),                 //output [7:0] dout
         .clk(clk),                     //input clk
         .oce(1'b1),                    //input output clock enable, active high
         .ce(1'b1/*strobe*/),                   //input clock enable, active high
         .reset(1'b0),                  //input reset, resets output reg, active high
         .wre(d_we),                    //input write enable, active high
         .ad(d_addr[12:2]),             //input [10:0] address
         .din(d_wdat)                   //input [7:0] data input
   );
   
   `endif
endmodule: MEM

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/10/21 TI: initial creation    
*/

