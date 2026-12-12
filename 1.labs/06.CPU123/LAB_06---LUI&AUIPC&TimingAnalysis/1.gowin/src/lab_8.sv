///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Branch instructions and timing analysis
///////////////////////////////////////////////////////////////////////////////      

module lab_8
   import edubos5_pkg::*;
(   
   input  logic       clk_27,  // 27MHz crystal oscilator
   input  logic       arst_n,  // reset button
   output logic [6:1] led_n    // system LEDs
);                              

   // declared before their first use (IEEE 1800-2023 6.5)
   typedef enum logic [1:0]{
      FETCH_INSTR = 2'd0,
      WAIT4REGS   = 2'd1,
      EXECUTE     = 2'd2
   } state_t;
   cpu_pc_t inc_pc, next_pc;
   state_t state;
   cpu_data_t  aluin_1, aluin_2, alu_out; // 32-bit IO from the ALU
                                
   logic              clk;     // final internal clock

   cpu_data_t         rs1, rs2,
                      rf_wdat;
   logic              rf_we;   // write enable for the register file
   
   cpu_data_t         rf[32];  // 32 GP registers within RISC5
   cpu_pc_t           pc;       

//-------------------------------------------------
// clock handling for ease of sim and lab debug
//-------------------------------------------------
  // `ifdef SIM_ONLY
      assign clk = clk_27;

  /*
 `else 
      logic [22:0] clk_div;

      always_ff @(posedge clk_27) begin
         clk_div <= 23'(clk_div + 23'(1));
      end
      assign clk  = clk_div[22];
   `endif
*/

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
// instruction decode and parsing
//-------------------------------------------------
   instr_t        instr;
   instr_decode_t instr_decode; 

   cpu_data_t     imm_ILOAD, imm_ULOAD, imm_STORE, imm_BRNCH, imm_JUMP;
   logic          take_BRNCH;

   always_comb begin: _instr

   //_decode____________________________________________________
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

   //_assembly of immediates____________________________________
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

   //_RF Fetch (2 read ports)___________________________________
      rs1 = rf[instr.grp.reg2reg.rs1];
      rs2 = rf[instr.grp.reg2reg.rs2];

   //_Branch Detect_____________________________________________
      unique case (instr.grp.brnch.func3)
         BEQ    : take_BRNCH = (rs1 == rs2);
         BNE    : take_BRNCH = (rs1 != rs2);
         BLT    : take_BRNCH = ($signed(rs1) <  $signed(rs2));
         BGE    : take_BRNCH = ($signed(rs1) >= $signed(rs2));
         BLTU   : take_BRNCH = (rs1 <  rs2);
         BGEU   : take_BRNCH = (rs1 >= rs2);
         default: take_BRNCH = LO;
      endcase
   end: _instr

//-----------------------------------------------------
// Program Counter control: Jumps and Branches
//-----------------------------------------------------

   always_comb begin: _jmp_brnch      

      inc_pc = cpu_pc_t'(pc + cpu_pc_t'(1));

      //PC Control 
      unique case (HI)
         instr_decode.JAL                : next_pc = cpu_pc_t'(imm_JUMP [31:2] + pc); 
         instr_decode.JALR               : next_pc = cpu_pc_t'(imm_ILOAD[31:2] + rs1[31:2]);
        (instr_decode.BRNCH & take_BRNCH): next_pc = cpu_pc_t'(imm_BRNCH[31:2] + pc); 
         default                         : next_pc = inc_pc;
      endcase

      //RF Write
      rf_we = (state == EXECUTE) 
            & (instr.grp.reg2reg.rd != '0) //RF[0] is not writable!
            &|{instr_decode.JAL,    instr_decode.JALR,
               instr_decode.AUIPC,  instr_decode.LUI,
               instr_decode.ALUIMM, instr_decode.ALUREG};

      unique case (HI)
        // JUMP: Save return PC address
        instr_decode.JAL, 
        instr_decode.JALR   : rf_wdat = {inc_pc, 2'd0};

        // AUIPC, LUI
        instr_decode.AUIPC  : rf_wdat = {pc + imm_ULOAD[31:2], 2'd0};
        instr_decode.LUI    : rf_wdat =       imm_ULOAD;

        // ALU*: Save the result of ALU operation
        instr_decode.ALUIMM,
        instr_decode.ALUREG : rf_wdat = alu_out;

        // Other
        default             : rf_wdat = '0;       
      endcase

   end: _jmp_brnch

//-------------------------------------------------
// Execution FSM
//-------------------------------------------------


   always_ff @(negedge arst_n or posedge clk) begin: _fsm
      if (arst_n == LO) begin 
         pc                <= '0;
         state             <= FETCH_INSTR;
         instr.opcode      <= ALUREG; //add to Reg#0 -> NOP
         instr.grp.reg2reg <= '0;
      end
      else begin
         if (rf_we == HI) begin
            rf[instr.grp.reg2reg.rd] <= rf_wdat; // RF write port
         end

         unique case (state)
            FETCH_INSTR: begin
               instr <= instr_t'(rom_dout);
               state <= WAIT4REGS;
            end
            
            WAIT4REGS: begin
               state <= EXECUTE;
            end
            
            EXECUTE: begin
               pc    <= next_pc;
               state <= FETCH_INSTR;
            end

            default: 
               state <= FETCH_INSTR;
         endcase
      end
   end: _fsm

//-------------------------------------------------
// The ALU
//-------------------------------------------------
   logic [4:0] shamt;                     //SHift AMounT from immediate or rs2

   always_comb begin: _alu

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

   end: _alu

//-------------------------------------------------
// Rudimentary Trace and Debug
//-------------------------------------------------
   always_comb begin: _led
      if (instr_decode.SYSTEM) begin
         led_n = '1;
      end
      else begin
         led_n[6]   = ~instr_decode.JAL;
         led_n[5]   = ~instr_decode.JALR;
         led_n[4]   = ~instr_decode.ALUIMM;
         led_n[3:1] =  alu_out[2:0]; 
      end
   end: _led
   
endmodule: lab_8

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/09/16 TI: initial creation    
 2023/05/12 TI: Bugs fixed
*/
