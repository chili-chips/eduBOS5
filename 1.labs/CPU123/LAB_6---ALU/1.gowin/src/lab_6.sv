///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Description: Introduction on the basic ALU - Arithmetic/Logic Unit
///////////////////////////////////////////////////////////////////////////////      

module lab_6
   import edubos5_pkg::*;
(   
   input  logic       clk_27,   // 27MHz crystal oscilator
   input  logic       arst_n,   // reset button
   output logic [6:1] led_n     // system LEDs
);                               
                                 
   logic              clk;      // final internal clock

   cpu_data_t         rs1, rs2, 
                      rf_wdat;
   logic              rf_we;    // write enable for the register file
   
   cpu_data_t         rf[32];   // 32 GP registers within RISC5
   cpu_pc_t           pc;       

//-------------------------------------------------
// clock handling for ease of sim and lab debug
//-------------------------------------------------
  `ifdef SIM_ONLY
      assign clk = clk_27;

   `else 
      logic [22:0] clk_div;

      always_ff @(posedge clk_27) begin
         clk_div <= 23'(clk_div + 23'(1));
      end
      assign clk  = clk_div[22];
   `endif

//-------------------------------------------------
// instruction storage
//-------------------------------------------------
   logic [7:0]  rom_addr; // -\ ROM I/O
   cpu_data_t   rom_dout; // -/

   assign       rom_addr = pc[9:2];

   ROM u_instr_rom(
      .dout_o (rom_dout),   
      .ad_i   (rom_addr) 
   ); 

//-------------------------------------------------
// instruction decoder
//-------------------------------------------------
   instr_t        instr;
   instr_decode_t instr_decode; 

   always_comb begin: _instr_decode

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
   end: _instr_decode

//-------------------------------------------------
// assembly of immediates
//-------------------------------------------------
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
   end: _immediates

//-------------------------------------------------
// Execution FSM
//-------------------------------------------------
   typedef enum logic [1:0] { 
      FETCH_INSTR = 2'd0, 
      FETCH_REGS  = 2'd1, 
      EXECUTE     = 2'd2
   } state_t;

   state_t state;

   always_ff @(negedge arst_n or posedge clk) begin: _fsm
      if (arst_n == LO) begin 
         pc                <= '0;
         state             <= FETCH_INSTR;
         instr.opcode      <= ALUREG; //add to Reg#0 -> NOP
         instr.grp.reg2reg <= '0;
      end
      else begin
         if (rf_we == HI) begin 
            rf[instr.grp.reg2reg.rd] <= rf_wdat; // one write port
         end

         unique case (state)
            FETCH_INSTR: begin
               instr <= instr_t'(rom_dout);
               state <= FETCH_REGS;
            end

            FETCH_REGS: begin
               rs1   <= rf[instr.grp.reg2reg.rs1]; //-\ 2 read
               rs2   <= rf[instr.grp.reg2reg.rs2]; //-/ ports
               state <= EXECUTE;
            end

            EXECUTE: begin
               pc    <= cpu_pc_t'(pc + cpu_pc_t'(1));
               state <= FETCH_INSTR;
            end

            default: 
               state <= FETCH_INSTR;
         endcase
      end
   end: _fsm

//-------------------------------------------------
// The ALU: The essence of CPU compute ability
//-------------------------------------------------
   logic [4:0] shamt;                     //SHift AMounT from immediate or rs2
   cpu_data_t  aluin_1, aluin_2, alu_out; // 32-bit IO from the ALU

   always_comb begin: _alu
      rf_we      = (state == EXECUTE)
                 & (instr.grp.reg2reg.rd != '0) //RF[0] is not writable!
                 & (instr_decode.ALUREG | instr_decode.ALUIMM);

      aluin_1    = rs1;

      if (instr_decode.ALUREG) begin
         shamt   = rs2[4:0];
         aluin_2 = rs2;
      end
      else begin
         shamt   = instr.grp.imm.imm11_0[4:0];
         aluin_2 = imm_ILOAD;
      end
      
      //instructions themselves
      unique case (instr.grp.reg2reg.func3) 

       //math: Add; Substract
         ADD_SUB : begin
            if (instr_decode.ALUIMM | (instr.grp.reg2reg.func7 == SEL_FIRST)) begin
               alu_out = cpu_data_t'(aluin_1 + aluin_2); //casting to 32 bits
            end
            else begin
               alu_out = cpu_data_t'(aluin_1 - aluin_2);
            end
         end
         
       //comparisons: Signed Less Than; Unsigned Less Than
         SLT     : alu_out = cpu_data_t'($signed(aluin_1) < $signed(aluin_2));
         SLTU    : alu_out = cpu_data_t'(aluin_1 < aluin_2);

       //shifts: Logical Left; Logical Right/Arithmetic
         SLL     : alu_out = aluin_1 << shamt;

         SRL_SRA : begin
            if (instr.grp.reg2reg.func7 == SEL_FIRST) begin
               alu_out = $signed(aluin_1) >> shamt;  // logical shift (loads with 0)                
            end
            else begin
               alu_out = $signed(aluin_1) >>> shamt; // arithmetic shift (preserves sign)
            end
         end

       //logic operations
         XOR     : alu_out = aluin_1 ^ aluin_2;
         OR      : alu_out = aluin_1 | aluin_2;
         AND     : alu_out = aluin_1 & aluin_2;

       //safety clause
         default : alu_out = aluin_1;
      endcase

      rf_wdat = alu_out;
   end: _alu
      
//-------------------------------------------------
// Rudimentary Trace and Debug
//-------------------------------------------------
   always_comb begin: _led
      if (instr_decode.SYSTEM == HI) begin
         led_n = '1;
      end
      else begin
         led_n[6]   = ~instr_decode.ALUREG;
         led_n[5]   = ~instr_decode.ALUIMM;
         led_n[4:1] =  alu_out[3:0]; 
      end
   end: _led
   
endmodule : lab_6

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/09/09 TI: initial creation    
*/
