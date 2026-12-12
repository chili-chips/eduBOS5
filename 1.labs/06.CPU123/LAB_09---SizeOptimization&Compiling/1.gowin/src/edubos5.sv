///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// LOAD and STORE instructions
///////////////////////////////////////////////////////////////////////////////      
//`include "edubos5_pkg.sv"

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
   output we_bs_t     dmem_we, 
   output logic       strobe,
   output cpu_data_t  dmem_wdat,
   input  cpu_data_t  dmem_rdat, 

 //Diagnostic LEDs
   output logic [6:1] led_cpu_n 
);                                       

   // declared before their first use (IEEE 1800-2023 6.5)
   typedef enum logic [2:0]{
      FETCH_INSTR = 3'd0,
      WAIT4REGS   = 3'd1,
      LOAD_DATA   = 3'd2,
      WAIT_DATA   = 3'd3,
      EXECUTE     = 3'd4
   } state_t;
   logic [31:0] alu_plus, shifter, shifter_in;
   cpu_pc_t  inc_pc, next_pc, pc_imm;
   state_t state;
   cpu_data_t  aluin_1, aluin_2, alu_out; // 32-bit IO from the ALU
   logic eq, lt, ltu;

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
   //drive instr address
   always_comb begin: _fetch_regs_instr
      if((state == EXECUTE & !instr_decode.LOAD) | state == WAIT_DATA) begin
         imem_addr = next_pc[14:2];
      end                                       
      else begin
         imem_addr = pc[14:2];
      end                       
      instr     = imem_rdat;
   //dmem communication      
      rs1       = rf[instr.grp.reg2reg.rs1];       
      rs2       = rf[instr.grp.reg2reg.rs2];
   end : _fetch_regs_instr
//----------------------------
// Load/Store signals and data
//----------------------------

   cpu_addr_t ls_offset;
   cpu_data_t load_to_reg;
   always_comb begin : _load_store

      //setting up the address to read/write
      ls_offset   = instr_decode.LOAD ? cpu_addr_t'(imm_ILOAD) : cpu_addr_t'(imm_STORE); 
      dmem_addr  = cpu_addr_t'(ls_offset + cpu_addr_t'(rs1));     //alu_plus?
 
      //strobe the memory
      strobe = instr_decode.LOAD | instr_decode.STORE;

      //drive the write-enable signal

      dmem_we = NOWR;
      dmem_wdat = rs2;
      //differentiating between STORE instructions
      if(instr_decode.STORE) begin
         unique case(instr.grp.imm.func3) //MAYBE IF ELSE STRUCTURE INSTEAD
            SB:  begin
               unique case(dmem_addr[1:0]) //see edubos_pkg.sv for definitions
                  2'b00: begin
                     dmem_we = BYTE1;
                     dmem_wdat[7:0] = rs2[7:0];
                  end
                  2'b01: begin
                     dmem_we = BYTE2;
                     dmem_wdat[15:8] = rs2[7:0];
                  end
                  2'b10: begin
                     dmem_we = BYTE3;
                     dmem_wdat[23:16] = rs2[7:0];
                  end
                  2'b11: begin
                     dmem_we = BYTE4;
                     dmem_wdat[31:24] = rs2[7:0];
                  end
               endcase
            end
            SH: begin
               unique case(dmem_addr[1])
                  1'b0: begin
                     dmem_we = HALFWORD1;
                     dmem_wdat[15:0] = rs2[15:0];
                  end
                  1'b1: begin
                     dmem_we = HALFWORD2;
                     dmem_wdat[31:16] = rs2[15:0];
                  end
               endcase
            end
            SW: dmem_we = WORD;
            default: dmem_we = NOWR;
         endcase
      end

      //differentiating between load instructions
      unique case (instr.grp.imm.func3)
         LB :  begin
            unique case (dmem_addr[1:0])
               2'b00: load_to_reg = {{24{dmem_rdat[7]}} ,  dmem_rdat[7:0]};
               2'b01: load_to_reg = {{24{dmem_rdat[15]}}, dmem_rdat[15:8]};
               2'b10: load_to_reg = {{24{dmem_rdat[23]}}, dmem_rdat[23:16]};
               2'b11: load_to_reg = {{24{dmem_rdat[31]}}, dmem_rdat[31:24]};
            endcase
         end
         LH : begin
            unique case(dmem_addr [1])
               1'b0: load_to_reg = {{16{dmem_rdat[15]}}, dmem_rdat[15:0]};
               1'b1: load_to_reg = {{16{dmem_rdat[31]}}, dmem_rdat[31:16]};
            endcase
         end
         LW : load_to_reg = dmem_rdat;
         LBU: begin
            unique case (dmem_addr[1:0])
               2'b00: load_to_reg = {{24{1'b0}}, dmem_rdat[7:0]};
               2'b01: load_to_reg = {{24{1'b0}}, dmem_rdat[15:8]};
               2'b10: load_to_reg = {{24{1'b0}}, dmem_rdat[23:16]};
               2'b11: load_to_reg = {{24{1'b0}}, dmem_rdat[31:24]};
            endcase
         end
         LHU: begin
            unique case(dmem_addr[1])
               1'b0: load_to_reg = {{16{1'b0}}, dmem_rdat[15:0]};
               1'b1: load_to_reg = {{16{1'b0}}, dmem_rdat[31:16]};
            endcase
         end
         default : load_to_reg = '0;
      endcase
   end: _load_store

//--------------
// Branch detect
//-------------- 
   logic take_BRNCH;
   always_comb begin: _branch
      unique case (instr.grp.brnch.func3)
         BEQ    : take_BRNCH = eq;
         BNE    : take_BRNCH = !eq;
         BLT    : take_BRNCH = lt;
         BGE    : take_BRNCH = !lt;
         BLTU   : take_BRNCH = ltu;
         BGEU   : take_BRNCH = !ltu;
         default: take_BRNCH = '0;
      endcase
   end: _branch



//-----------------------------------------------------
// JUMP and Program counter control
//-----------------------------------------------------

   always_comb begin: _jmp_branch      
      inc_pc = cpu_pc_t'(pc + cpu_pc_t'(1));
      pc_imm = pc + ( instr[3] ? imm_JUMP[31:2] :
				          instr[4] ? imm_ULOAD[31:2] :
				          imm_BRNCH[31:2]);
      unique case (HI)
         instr_decode.JAL, (instr_decode.BRNCH & take_BRNCH): next_pc = cpu_pc_t'(pc_imm); //mux this also to the adder
         instr_decode.JALR               : next_pc = cpu_pc_t'(alu_plus[31:2]);
         default                         : next_pc = inc_pc;
      endcase

      rf_we   = (state == EXECUTE | state ==WAIT_DATA) 
              & (instr.grp.reg2reg.rd != '0) //RF[0] is not writable!
              & |{instr_decode.ALUIMM, instr_decode.ALUREG, 
                  instr_decode.JALR,   instr_decode.JAL, 
                  instr_decode.AUIPC, instr_decode.LUI, 
                  instr_decode.LOAD};
      unique case (HI)
        // JUMP: Save return PC address
        instr_decode.JAL, 
        instr_decode.JALR   : rf_wdat = {inc_pc, 2'd0};

        // AUIPC, LUI
        instr_decode.AUIPC  : rf_wdat = {pc_imm, 2'd0};
        instr_decode.LUI    : rf_wdat =       imm_ULOAD;

        // ALU*: Save the result of ALU operation
        instr_decode.ALUIMM,
        instr_decode.ALUREG : rf_wdat = alu_out;

        // LOAD: Save the data read from memory
        instr_decode.LOAD   : rf_wdat = load_to_reg;

        // Other
        default             : rf_wdat = '0;    
      endcase

   end: _jmp_branch
//-------------------------------------------------
// Execution FSM
//-------------------------------------------------


   always_ff @(negedge arst_n or posedge clk) begin: _fsm
      if (arst_n == LO) begin 
         pc                <= '0;
         state             <= FETCH_INSTR;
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

            LOAD_DATA: begin             //data is loaded in the execute cycle
               state <= WAIT_DATA;
            end
            
            WAIT_DATA: begin
               pc <= next_pc;
               state <= FETCH_INSTR;
            end

            EXECUTE: begin
               if(instr_decode.LOAD) state <= LOAD_DATA;
               else begin
                  if(!instr_decode.SYSTEM) begin
                     pc <= next_pc;
                  end
                  state <= FETCH_INSTR;
               end
            end

            default: 
               state <= FETCH_INSTR;
         endcase
      end
   end: _fsm



//-------------------------------------------------
// The ALU
//-------------------------------------------------
integer i ;
//neccessary for the ALU shifts
function [31:0] flip32;
      input [31:0] x;
      for(i = 0; i < 32 ; i = i + 1) begin
         flip32 [i] = x [31 - i];
      end
endfunction

   logic [4:0] shamt;                     //SHift AMounT from immediate or rs2
   logic [32:0] alu_minus;
   always_comb begin: _alu

      aluin_1    = rs1;

      if (instr_decode.ALUREG | instr_decode.BRNCH) begin
         shamt   = rs2[4:0];
         aluin_2 = rs2;
      end
      else begin
         shamt   = instr.grp.imm.imm11_0[4:0];
         aluin_2 = imm_ILOAD;
      end

      shifter_in = instr.grp.reg2reg.func3 == SLL? flip32(aluin_1) : aluin_1;
      shifter = cpu_data_t'($signed({instr.grp.reg2reg.func7[5] & aluin_1[31], shifter_in}) >>> shamt);


      alu_plus = aluin_1 + aluin_2;
      alu_minus = {1'b0, aluin_1} + {1'b1, ~aluin_2} + 33'b1;

      eq = alu_minus[31:0] == 0;
      ltu = alu_minus[32];
      lt = ((aluin_1[31] ^ aluin_2[31]) ? aluin_1[31] : alu_minus[32]);

      //instructions themselves
      unique case (instr.grp.reg2reg.func3) 
       //math: Add; Substract
         ADD_SUB : begin
            if (instr_decode.ALUIMM | (instr.grp.reg2reg.func7 == SEL_FIRST)) begin
               alu_out = cpu_data_t'(alu_plus); //casting to 32 bits
            end
            else begin
               alu_out = cpu_data_t'(alu_minus);
            end
         end
         
       //comparisons: Signed Less Than; Unsigned Less Than
         SLT     : alu_out = {31'b0, lt};
         SLTU    : alu_out = {31'b0, ltu};

       //shifts: Logical Left; Logical Right/Arithmetic
         SLL     : alu_out = flip32(shifter);

         SRL_SRA : alu_out = shifter;

       //logic operations
         XOR     : alu_out = aluin_1 ^ aluin_2;
         OR      : alu_out = aluin_1 | aluin_2;
         AND     : alu_out = aluin_1 & aluin_2;

       //safety clause
         default : alu_out = aluin_1;
      endcase

   end: _alu
   //assign led_cpu_n = instr_decode;
//-------------------------------------------------
// Rudimentary Trace and Debug
//-------------------------------------------------

   always_comb begin: _led
      if (instr_decode.SYSTEM) begin
         led_cpu_n = '1;
      end
      else begin
         led_cpu_n[6]   = ~instr_decode.LOAD;
         led_cpu_n[5]   = ~instr_decode.ALUIMM;
         led_cpu_n[4]   = ~instr_decode.STORE;
         led_cpu_n[3:2] =  alu_out[2:1]; 
         led_cpu_n[1]   =  clk;
      end
   end: _led
   
endmodule : edubos5

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2023/08/09 TI: initial creation    
*/
