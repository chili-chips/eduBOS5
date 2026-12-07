///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Branch instructions and timing analysis
///////////////////////////////////////////////////////////////////////////////      
//`include "edubos5_pkg.sv"
//`include "MEM.sv"

module eduSOC_test
   import edubos5_pkg::*;
(   
   input  logic       clk_27,   // 27MHz crystal oscilator
   input  logic       arst_n,   // reset button
   output logic [6:1] led_n     // system LEDs
);                               
                                 
   logic              clk;      // final internal clock
//-------------------------------------------------
// clock handling for ease of sim and lab debug
//-------------------------------------------------
   //`ifdef SIM_ONLY
      assign clk = clk_27;

  /* `else 
      logic [22:0] clk_div;

      always_ff @(posedge clk_27) begin
         clk_div <= 23'(clk_div + 23'(1));
      end
      assign clk  = clk_div[22];
   `endif
*/
//-----------------------------------------------------
// 512x32 IMEM single port and 2048x32 single port DMEM
//-----------------------------------------------------
   cpu_data_t imem_rdat,
              dmem_rdat, dmem_wdat;

   cpu_addr_t imem_addr,
              dmem_addr;

   logic       strobe;
   we_bs_t     dmem_we;
   MEM u_mem(
      .clk       (clk),
      
      .i_addr    (imem_addr),
      .i_rdat    (imem_rdat),
      
      .strobe    (strobe),
      .d_addr    (dmem_addr),
      .d_we      (dmem_we),
      .d_wdat    (dmem_wdat),   
      .d_rdat    (dmem_rdat)
   ); 

//--------------------------
// edubos5 CPU instantiation
//--------------------------
   edubos5 #(
      .EN_WAIT4REGS(0)
   ) 
   u_edubos5(
      .clk       (clk),
      .arst_n    (arst_n),
      
      .imem_addr (imem_addr),
      .imem_rdat (imem_rdat),

      .strobe    (strobe),
      .dmem_addr (dmem_addr),
      .dmem_we   (dmem_we),
      .dmem_wdat (dmem_wdat),
      .dmem_rdat (dmem_rdat)
   );
   

   always_ff @(posedge clk or negedge arst_n) begin
      if(arst_n==1'b0) begin
         led_n[6:1] <= '1;
      end
      else begin
         if(dmem_addr== 11'b000_0000_0000_0100 & (|dmem_we)) begin
            led_n[6:1] <= ~dmem_wdat[5:0];
         end
      end
    end
endmodule : eduSOC_test

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2023/08/09 TI: initial creation    
*/
