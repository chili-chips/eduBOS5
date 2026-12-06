///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Description: 
//  LEDs linked to control signals from the instruction decoder
///////////////////////////////////////////////////////////////////////////////      

module lab_4 
   import edubos5_pkg::*;
(   
   input  logic       clk_27,   // 27MHz crystal oscilator
   input  logic       arst_n,   // reset button
   output logic [6:1] led_n     // system LEDs
);

   logic              clk;      // internal slow clock, cca 10Hz 
   cpu_pc_t           pc;       // program counter for up to 4GByte
                                //  code space in 4-byte words
   logic [2:0]        rom_addr; // -\ ROM I/O
   cpu_data_t         rom_dout; // -/
                       
   instr_t            instr;
   instr_decode_t     instr_decode; 
   
   `ifdef SIM_ONLY
     // use full clock for sim
      assign clk      = clk_27;
      assign rom_addr = pc[4:2];
   `else 
      assign clk      = pc[21];
      assign rom_addr = pc[24:22];
   `endif


   ROM u_mem(
     .dout_o (rom_dout), //o[31:0]
     .ad_i   (rom_addr)  //i[3:0]
   ); 

   // cycle through all ROM locations. Also used to divide
   // the clock to so make result is visible on LEDs
   always_ff @(posedge clk_27 or negedge arst_n) begin
      if (arst_n == LO) begin                          
         pc <= '0;
      end
      else begin
         pc <= cpu_pc_t'(pc + cpu_pc_t'(1));
      end
   end
   
   always_ff @ (negedge arst_n or posedge clk) begin
      if (arst_n == LO) begin
         instr.opcode      <= ALUREG; //add to Reg#0 -> NOP
         instr.grp.reg2reg <= '0;
      end
      else begin
         instr <= instr_t'(rom_dout); //load instruction from ROM
      end
   end
  
   always_comb begin
      instr_decode = '0;

      unique case (instr.opcode) 
         ALUREG : instr_decode.ALUREG = HI;
         ALUIMM : instr_decode.ALUIMM = HI;
         BRNCH  : instr_decode.BRNCH  = HI;
         JALR   : instr_decode.JALR   = HI;
         JAL    : instr_decode.JAL    = HI;
         AUIPC  : instr_decode.AUIPC  = HI;
         LUI    : instr_decode.LUI    = HI;
         LOAD   : instr_decode.LOAD   = HI;
         STORE  : instr_decode.STORE  = HI;
         SYSTEM : instr_decode.SYSTEM = HI;

         default: instr_decode.SYSTEM = HI;
      endcase
   end
     
   // assembly of immediates
   cpu_data_t imm_ILOAD, imm_ULOAD, imm_STORE, imm_BRNCH, imm_JUMP;

   always_comb begin: _immediates
      imm_ILOAD = {{20{instr.grp.imm.imm11_0[11]}},   //[31:12] upper part is sign-expanded
                       instr.grp.imm.imm11_0};        //[11:0]  LOWER part is from instruction

      imm_ULOAD =     {instr.grp.uimm.imm31_12,       //[31:12] UPPER part is from instruction
                       12'd0};                        //[11:0]  lower part is dummy

      imm_STORE = {{20{instr.grp.store.imm11_5[11]}}, //[31:12] upper part is sign-expanded
                       instr.grp.store.imm11_5,       //-\ 
                       instr.grp.store.imm4_0};       //-/ [11:0]

      imm_BRNCH = {{20{instr.grp.brnch.imm12}},       //[31:12] sign-expanded
                       instr.grp.brnch.imm11,         //-\ 
                       instr.grp.brnch.imm10_5,       // | [11:1]
                       instr.grp.brnch.imm4_1,        //-/ 
                       1'b0};                         //[0]

      imm_JUMP  = {{12{instr.grp.jump.imm20}},        //[31:20] sign-expanded
                       instr.grp.jump.imm19_12,       //-\
                       instr.grp.jump.imm11,          // | [19:1]
                       instr.grp.jump.imm10_1,        //-/
                       1'b0};                         //[0]
   
   //drive to our LEDs, drive to our address input
      if (instr_decode.SYSTEM == HI) begin
         led_n = '1;
      end
      else begin
         led_n[6] = ~clk;
         led_n[5] = ~instr_decode.ALUREG;
         led_n[4] = ~instr_decode.ALUIMM;
         led_n[3] = ~instr_decode.LOAD;
         led_n[2] = ~instr_decode.STORE;
         led_n[1] = ~instr_decode.JAL;
      end
   end: _immediates

endmodule: lab_4

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/08/15 TI: initial creation    
 2022/09/02 TI: sim only edit
*/
