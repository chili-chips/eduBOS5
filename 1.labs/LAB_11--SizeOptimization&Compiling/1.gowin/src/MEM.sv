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


   `ifdef SIM_ONLY
      cpu_data_t i_pipe;                                      //Memory is set in pipeline-output mode
      cpu_data_t [20:0] mem_ary;    
      cpu_data_t d_pipe;
      always_ff @(posedge clk) begin                       
       //Instruction: Read-Only 
         unique case (i_addr) 
            //Add 
            0      : i_pipe <= 32'h00100093;               //ADDI
            1      : i_pipe <= 32'h00008113;               //SW
            2      : i_pipe <= 32'h00010193;               //LW
            3      : i_pipe <= 32'h00100213;
            4      : i_pipe <= 32'h401101b3;
            5      : i_pipe <= 32'h001090b3;
            6      : i_pipe <= 32'h0000c293;
            7      : i_pipe <= 32'h0000e313;
            8      : i_pipe <= 32'h0010f393;
            9      : i_pipe <= 32'h0020d433;   //99034892 0x05E7270C
            10     : i_pipe <= 32'h4020d4b3;
            11     : i_pipe <= 32'hfff00193;
            12     : i_pipe <= 32'h0041a533;
            13     : i_pipe <= 32'h00322533;
            14     : i_pipe <= 32'h00323533;
            15     : i_pipe <= 32'h0041b533;
            16     : i_pipe <= 32'h00944133;
            17     : i_pipe <= 32'h00946133;
            //Jump and branch
            18     : i_pipe <= 32'h00100093;
            19     : i_pipe <= 32'h00100113;
            20     : i_pipe <= 32'h00c001ef;
            21     : i_pipe <= 32'h00100293;
            22     : i_pipe <= 32'h00208463;
            23     : i_pipe <= 32'h00018267;
            24     : i_pipe <= 32'h00101463;
            25     : i_pipe <= 32'h00000013;
            26     : i_pipe <= 32'h00104463;
            27     : i_pipe <= 32'h00000013;
            28     : i_pipe <= 32'h00106463;
            29     : i_pipe <= 32'h00000013;
            30     : i_pipe <= 32'h0000d463;
            31     : i_pipe <= 32'h00000013;
            32     : i_pipe <= 32'h0000f463;
            33     : i_pipe <= 32'h00000013;
            34     : i_pipe <= 32'h00020367;
            default: i_pipe <= '0;
         endcase
       //Data: Write/Read MASK FOR WRITING TO IMPLEMENT
         unique case (d_we)
            BYTE1    :mem_ary[d_addr[12:2]][7:0]   <= d_wdat[7:0];
            BYTE2    :mem_ary[d_addr[12:2]][15:8]  <= d_wdat[15:8];
            BYTE3    :mem_ary[d_addr[12:2]][23:16] <= d_wdat[23:16];
            BYTE4    :mem_ary[d_addr[12:2]][31:24] <= d_wdat[31:24];
            HALFWORD1:mem_ary[d_addr[12:2]][15:0]  <= d_wdat[15:0];
            HALFWORD2:mem_ary[d_addr[12:2]][31:16] <= d_wdat[31:16];
            WORD     :mem_ary[d_addr[12:2]]        <= d_wdat;
            default:  ;
         endcase
         d_pipe <= mem_ary[d_addr[12:2]]; //da li ovo cita binarno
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
         .ce(strobe),                   //input clock enable, active high
         .reset(1'b0),                  //input reset, resets output reg, active high
         .wre(d_we),                    //input write enable, active high
         .ad(d_addr[12:2]),             //input [10:0] address
         .din(d_wdat)                   //input [7:0] data input
   );
   
   `endif
endmodule: MEM

 // addi x1 , x0,   1  /* x1  = 1 */
   // addi x2 , x1,   0  /* x2  = 1 */
   // addi x3 , x2,   0  /* x3  = 1 */
   // x4, x0,  1    /* x4  = 1*/
   //  sub  x3 , x2,  x1  /* x3  = 0 */
   //  sll  x1 , x1,  x1  /* x1  = 2 */
   //  xori x5 , x1,  0   /* x5  = 2 */
   //  ori  x6 , x1,  0   /* x6  = 2 */
   //  andi x7 , x1,  1   /* x7  = 0 */
   //  srl  x8 , x1,  x2  /* x8  = 1 */
   //  sra  x9 , x1,  x2  /* x9  = 1 */
   //  addi x3 , x0 , -1  /* x3  = -1*/
   //  /* slt test */
   //  slt  x10, x3 , x4  /* x10 = 1*/
   //  slt  x10, x4  , x3  /* x10 = 0*/
   //  sltu  x10, x4 , x3  /* x10 = 1*/
   //  sltu  x10, x3 , x4  /* x10 = 0*/
   //  /* xor tested */
   //  xor   x2 , x8, x9   /* x2 = 0*/ 
   //  /* or tested */
   //  or   x2, x8, x9    /*  x2 = 1*/

// addi x1, x0, 1      /* x1  = 1*/
   // addi x2, x0, 1      /* x2  = 1*/
   // jal  x3, label1     /* x3  = 3*4*/
   // /* jump back here with jalr*/
   // addi x5, x0, 1      /* x5  = 1*/
   // beq  x1, x2, label2 /* branch to label 2*/
   // label1:
   // jalr x4, 0(x3)
   // label2:
   // bne  x0, x1, label3 /* bne tested*/     
   // addi x0, x0, 0      /* nop*/
   // label3:
   // blt  x0, x1, label4 /* blt tested*/     
   // addi x0, x0, 0      /* nop*/
   // label4:
   // bltu x0, x1, label5 /* bltu tested*/
   // addi x0, x0, 0      /* nop*/
   // label5:
   // bge x1, x0, label6  /* bge tested*/
   // addi x0, x0, 0      /* nop*/
   // label6:
   // bgeu x1, x0, label7 /* bgeu tested*/
   // addi x0, x0, 0      /* nop*/
   // label7:
   // jalr x6, 0(x4)      /* back to branching*/

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/10/21 TI: initial creation    
*/

