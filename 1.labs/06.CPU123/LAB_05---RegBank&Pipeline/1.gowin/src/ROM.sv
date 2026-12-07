///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Description: 
//  Example of a simple RISC5 program in a combo (without pipeline) 
//   Read-Only Memory (ROM)
///////////////////////////////////////////////////////////////////////////////      

module ROM( 
   input  logic [2:0]  ad_i,
   output logic [31:0] dout_o /* synthesis syn_romstyle = "block_rom" */
);
   import edubos5_pkg::*;

   always_comb begin
      unique case (ad_i) 
        //                  misc   rs2   rs1   func3 rd    opcode
         3'd0:    dout_o = {7'd0,  5'd0, 5'd0, 3'd0, 5'd1, ALUREG}; // add  x1, x0, x0 

         3'd1:    dout_o = {12'd1,       5'd1, 3'd0, 5'd1, ALUIMM}; // addi x1, x1, 1 
         3'd2:    dout_o = {12'd1,       5'd1, 3'd0, 5'd1, ALUIMM}; // addi x1, x1, 1
         3'd3:    dout_o = {12'd1,       5'd1, 3'd0, 5'd1, ALUIMM}; // addi x1, x1, 1
         3'd4:    dout_o = {12'd1,       5'd1, 3'd0, 5'd1, ALUIMM}; // addi x1, x1, 1

         3'd5:    dout_o = {12'd0,       5'd1, 3'd2, 5'd2, LOAD  }; // lw x2,0(x1)
         3'd6:    dout_o = {7'd0,  5'd1, 5'd2, 3'd2, 5'd0, STORE }; // sw x2,0(x1), rd=imm

         3'd7:    dout_o = {12'd1,       5'd0, 3'd0, 5'd0, SYSTEM}; // ebreak

         default: dout_o = '0;
      endcase
   end
endmodule: ROM

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/08/30 TI: initial creation    
*/
