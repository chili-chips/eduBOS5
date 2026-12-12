///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Branch instructions and timing analysis
///////////////////////////////////////////////////////////////////////////////      

module edubos5
   import edubos5_pkg::*;
#(
   parameter int EN_WAIT4REGS=1  // 0 for 2-stage CPU pipeline
)(   
   input  logic       clk,
   input  logic       arst_n,    // reset button

 //Intruction Memory access
   output cpu_addr_t  imem_addr, 
   input  cpu_data_t  imem_rdat,

 //Data Memory access
   output cpu_addr_t  dmem_addr,
   output logic       dmem_we, 
   output logic       strobe,
   output cpu_data_t  dmem_wdat,
   input  cpu_data_t  dmem_rdat, 

 //Diagnostic LEDs
   output logic [6:1] led_cpu_n 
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

   cpu_data_t         rs1, rs2, 
                      rf_wdat;
   logic              rf_we;    // write enable for the register file
   
   cpu_data_t         rf[32];   // 32 GP registers within RISC5
   cpu_pc_t           pc;       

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


//-----------------------------------------------------------------
// 2 RF read ports for reg fetch, address out, data and instr fetch
//-----------------------------------------------------------------
   cpu_addr_t ls_res;

   always_comb begin: _fetch_regs_instr
      if(state == EXECUTE) begin
         imem_addr = next_pc[12:2];
      end
      else begin
         imem_addr = pc[12:2];
      end                    //drive instr address

      instr     = imem_rdat;

      ls_res    = '1;       //TODO: load/store not implemented 
      dmem_we   = 1'b0;     //TODO: load/store not implemented
      dmem_addr = ls_res;   //TODO: load/store not implemented
      dmem_wdat = rf_wdat;  //TODO: load/store not implemented

      rs1       = rf[instr.grp.reg2reg.rs1];       
      rs2       = rf[instr.grp.reg2reg.rs2];
   end : _fetch_regs_instr


//--------------
// Branch detect
//-------------- 
   logic take_BRNCH;
   always_comb begin: _branch
      unique case (instr.grp.brnch.func3)
         BEQ    : take_BRNCH = (rs1 == rs2);
         BNE    : take_BRNCH = (rs1 != rs2);
         BLT    : take_BRNCH = ($signed(rs1) <  $signed(rs2));
         BGE    : take_BRNCH = ($signed(rs1) >= $signed(rs2));
         BLTU   : take_BRNCH = (rs1 <  rs2);
         BGEU   : take_BRNCH = (rs1 >= rs2);
         default: take_BRNCH = '0;
      endcase
   end: _branch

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
       /*instr.opcode      <= ALUREG; //add to Reg#0 -> NOP
         instr.grp.reg2reg <= '0;*/
      end
      else begin
         if (rf_we == HI) begin
            rf[instr.grp.reg2reg.rd] <= rf_wdat; // one write port
         end

         unique case (state)
            FETCH_INSTR: begin

               if (EN_WAIT4REGS == 1) begin
                  state <= WAIT4REGS;
               end
               else begin
                  state <= EXECUTE;
               end
            end
            
            WAIT4REGS: begin // MCP=2 for the fetched data
               state <= EXECUTE;
            end
            
            EXECUTE: begin
               if(!instr_decode.SYSTEM) begin
                  pc <= next_pc;
               end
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
         led_cpu_n = '1;
      end
      else begin
         led_cpu_n[6]   = ~instr_decode.AUIPC;
         led_cpu_n[5]   = ~instr_decode.ALUREG;
         led_cpu_n[4]   = ~instr_decode.LUI;
         led_cpu_n[3:2] =  alu_out[2:1]; 
         led_cpu_n[1]   =  clk;
      end
   end: _led
   
endmodule : edubos5

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/10/21 TI: initial creation    
*/
