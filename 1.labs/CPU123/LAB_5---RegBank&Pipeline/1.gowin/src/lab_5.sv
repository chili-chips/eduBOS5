///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Description: Execution FSM and Register File
///////////////////////////////////////////////////////////////////////////////      

module lab_5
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
      assign clk    = clk_27;

   `else 
      logic [22:0]    clk_div;

      always_ff @(posedge clk_27) begin
         clk_div <= 23'(clk_div + 23'(1));
      end
      assign clk = clk_div[22];
   `endif

   instr_t        instr;
   instr_decode_t instr_decode; 
   
//-------------------------------------------------
// instruction storage
//-------------------------------------------------
   logic [2:0]    rom_addr; // -\ ROM I/O
   cpu_data_t     rom_dout; // -/

   assign         rom_addr = pc[4:2];

   ROM u_mem(
      .dout_o (rom_dout),   
      .ad_i   (rom_addr) 
   ); 
  
//-------------------------------------------------
// instruction decoder
//-------------------------------------------------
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

   always_ff @(negedge arst_n or posedge clk) begin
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
   end
   
//-------------------------------------------------
// Misc: TODO
//-------------------------------------------------
   always_comb begin: _misc
      rf_wdat = '0; // TODO

      rf_we   = (state == EXECUTE)
              & (instr.grp.reg2reg.rd != '0); //RF[0] is not writable!
   end: _misc
   
//-------------------------------------------------
// Rudimentary Trace and Debug
//-------------------------------------------------
   always_comb begin: _led
      if (instr_decode.SYSTEM == HI) begin
         led_n = '1;
      end
      else begin
         led_n[6] = ~state[1];
         led_n[5] = ~instr_decode.ALUREG;
         led_n[4] = ~instr_decode.ALUIMM;
         led_n[3] = ~instr_decode.LOAD;
         led_n[2] = ~instr_decode.STORE;
         led_n[1] = ~instr_decode.JAL;
      end
   end: _led
   
endmodule : lab_5

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/09/02 TI: initial creation    
*/
