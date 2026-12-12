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
   output logic [3:0] dmem_we, 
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
   logic unaligned_access_next;
   cpu_pc_t  inc_pc, next_pc;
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
   logic [4:0] rs2_addr;
   logic rs2_addr_select;
   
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

      rs2_addr  = rs2_addr_select ? instr.grp.imm.rd : instr.grp.reg2reg.rs2;   //circular logic problem, determine instr_decode based on 
      rs1       = rf[instr.grp.reg2reg.rs1];                                    //instr then decide where does the instr signal go based on instr_decode
      rs2       = rf[rs2_addr];
   end : _fetch_regs_instr
   always_ff @(posedge clk) begin
      rs2_addr_select <= (unaligned_access_next & instr_decode.LOAD)? 1'b1 : 1'b0;
   end
//----------------------------
// Load/Store signals and data
//----------------------------
   cpu_addr_t ls_offset;
   cpu_addr_t dmem_align;
   cpu_data_t load_to_reg;

   logic [63:0] dmem_wdat_select;
   logic [7:0] dmem_we_select;
   logic unaligned_access; //sequential
   logic unaligned_half, unaligned_word;
   always_comb begin : _load_store

      //setting up the address to read/write
      ls_offset   = instr_decode.LOAD ? cpu_addr_t'(imm_ILOAD) : cpu_addr_t'(imm_STORE); 
      dmem_align = cpu_addr_t'(ls_offset + cpu_addr_t'(rs1));
      dmem_addr  = unaligned_access ? cpu_addr_t'(dmem_align + cpu_addr_t'(4)) : dmem_align; //this addition will be sent to the ALU later

      //checking for unaligned access, improved readability fixes must be done
      unaligned_half = (instr.grp.store.func3 == SH | instr.grp.imm.func3 == LH) & dmem_addr[1:0] == 2'b11;
      unaligned_word = (instr.grp.store.func3 == SW | instr.grp.imm.func3 == LW) & dmem_addr[1:0] != 2'b00;
      if(instr_decode.STORE) begin
         unaligned_access_next = (unaligned_half | unaligned_word) & !unaligned_access & state != FETCH_INSTR;
      end
      else begin
         unaligned_access_next = (unaligned_half | unaligned_word) & ((state == WAIT_DATA & !unaligned_access) | (state !=WAIT_DATA) & unaligned_access); //i think this is ok
      end

      //strobe the memory, but save LUTS for now
      //strobe = instr_decode.LOAD | instr_decode.STORE;
      dmem_we = 4'b0;
      dmem_we_select = 8'b0;
      dmem_wdat_select = 64'(rs2); //ovo mozda nece ic
      dmem_wdat = rs2;
      //differentiating between STORE instructions
      if(instr_decode.STORE) begin
         //drive the write-enable signal
         unique case(instr.grp.store.func3) //maybe do some enums
            SB: dmem_we_select = 8'b1;
            SH: dmem_we_select = 8'b11;
            SW: dmem_we_select = 8'b1111;
            default: dmem_we_select = 8'b0;
         endcase
         dmem_we_select = dmem_we_select << dmem_align[1:0];
         //this left shift doesnt work at all

         dmem_wdat_select = (64'(rs2) << (24'(dmem_align[1:0]) << 3)); //this will also be sent to ALU radi ne radi?
                                                                  //OK sb and sh dont work this way
         dmem_we = unaligned_access? dmem_we_select[7:4] : dmem_we_select[3:0];
         dmem_wdat = unaligned_access? dmem_wdat_select[63:32] : dmem_wdat_select[31:0];
      end


      //differentiating between load instructions
      //idea to shorten the code : extract the sign bit
      unique case (instr.grp.imm.func3)
         LB :  begin 
            unique case (dmem_addr[1:0])
               2'b00: load_to_reg = {{24{dmem_rdat[7]}},  dmem_rdat[7:0]};
               2'b01: load_to_reg = {{24{dmem_rdat[15]}}, dmem_rdat[15:8]};
               2'b10: load_to_reg = {{24{dmem_rdat[23]}}, dmem_rdat[23:16]};
               2'b11: load_to_reg = {{24{dmem_rdat[31]}}, dmem_rdat[31:24]};
            endcase
         end
         LH : begin
            unique case(dmem_addr [1:0])
               2'b00: load_to_reg = {{16{dmem_rdat[15]}}, dmem_rdat[15:0]};
               2'b01: load_to_reg = {{16{dmem_rdat[31]}}, dmem_rdat[31:16]};
               2'b10: load_to_reg = {{16{dmem_rdat[23]}}, dmem_rdat[23:8]};
               2'b11: load_to_reg = unaligned_access? {{16{dmem_rdat[7]}},{dmem_rdat[7:0]}, rs2[7:0]} : {{24{dmem_rdat[31]}},{dmem_rdat[31:24]}};
            endcase
         end
         LW : begin
            unique case(dmem_addr [1:0])
               2'b00: load_to_reg = dmem_rdat;
               2'b01: load_to_reg = unaligned_access ? {dmem_rdat[7:0] , rs2[23:0]}  : {{8{1'b0}},{dmem_rdat[31:8]}};
               2'b10: load_to_reg = unaligned_access ? {dmem_rdat[15:0], rs2[15:0]} : {{16{1'b0}},{dmem_rdat[31:16]}};
               2'b11: load_to_reg = unaligned_access ? {dmem_rdat[23:0], rs2[7:0]}  : {{24{1'b0}},{dmem_rdat[31:24]}};
            endcase
         end
         LBU: begin
            unique case (dmem_addr[1:0])
               2'b00: load_to_reg = {{24{1'b0}}, dmem_rdat[7:0]};
               2'b01: load_to_reg = {{24{1'b0}}, dmem_rdat[15:8]};
               2'b10: load_to_reg = {{24{1'b0}}, dmem_rdat[23:16]};
               2'b11: load_to_reg = {{24{1'b0}}, dmem_rdat[31:24]};
            endcase
         end
         LHU: begin
            unique case(dmem_addr [1:0])
               2'b00: load_to_reg = {{16{1'b0}}, dmem_rdat[15:0]};
               2'b01: load_to_reg = {{16{1'b0}}, dmem_rdat[31:16]};
               2'b10: load_to_reg = {{16{1'b0}}, dmem_rdat[23:8]};
               2'b11: load_to_reg = unaligned_access? {{16{1'b0}},{dmem_rdat[7:0]}, rs2[7:0]} : {{24{dmem_rdat[31]}},{dmem_rdat[31:24]}};

            endcase
         end
         default : load_to_reg = '0;
      endcase
   end: _load_store
   //flag for unaligned memory access
   always_ff @(posedge clk) begin : _unaligned
      unaligned_access <= unaligned_access_next;
   end : _unaligned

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
// JUMP and Program counter control
//-----------------------------------------------------

   always_comb begin: _jmp_branch      
      inc_pc = cpu_pc_t'(pc + cpu_pc_t'(1));

      unique case (HI)
         unaligned_access_next           : next_pc = pc; //unaligned
         instr_decode.JAL                : next_pc = cpu_pc_t'(imm_JUMP [31:2] + pc); 
         instr_decode.JALR               : next_pc = cpu_pc_t'(imm_ILOAD[31:2] + rs1[31:2]);
        (instr_decode.BRNCH & take_BRNCH): next_pc = cpu_pc_t'(imm_BRNCH[31:2] + pc); 
         default                         : next_pc = inc_pc;
      endcase

      rf_we   = (state == EXECUTE | (state == WAIT_DATA & instr_decode.LOAD)) 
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
        instr_decode.AUIPC  : rf_wdat = {pc + imm_ULOAD[31:2], 2'd0};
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
               if(!unaligned_access_next) begin //izmjena
                  pc <= next_pc;
                  state <= FETCH_INSTR;
               end
               else begin
                  state <= EXECUTE;
               end
            end

            EXECUTE: begin
               if(instr_decode.LOAD) begin
                  state <= LOAD_DATA;
               end
               else begin
                  if(!instr_decode.SYSTEM & !unaligned_access_next) begin
                     state <= FETCH_INSTR;
                     pc <= next_pc;
                  end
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
 2022/10/21 TI: initial creation   
 2023/07/26 TI: major rework: misaligned access 
*/
