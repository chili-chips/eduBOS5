///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Description: 
//  LEDs linked to a memory preset
///////////////////////////////////////////////////////////////////////////////    
/* verilator lint_off UNOPTFLAT */

module lab_3 (
    input  logic       clk_27, // 27MHz crystal oscilator
    input  logic       arst_n, // reset button
    output logic [6:1] led_n   //system LEDs
);

   logic        clk_pll, clk_div; //internal clock signals 30.14kHz, 3.75kHz 
   logic [14:0] pc;               //15-bit program counter and clock divider 
   logic [5:0]  dout_o;           //data output from memory            
   logic [4:0]  ad_i;             //address input to memory
   logic        memclk;

   logic a;
 assign a = 0;
    /*Gowin_pROM your_instance_name(
        .dout(dout_o), //output [5:0] dout
        .clk(clk_i), //input clk
        .oce(a), //input oce
        .ce(ce_i), //input ce
        .reset(reset_i), //input reset
        .ad(ad_i) //input [4:0] ad
    );*/

   `ifdef SIM_ONLY
      assign memclk = pc[1];
      assign ad_i   = pc[6:2];
   `else
      assign memclk = pc[9];
      assign ad_i   = pc[14:10];
   `endif

   //PLL instantiation
   Gowin_rPLL u_pll (
      .clkout  (),        //output clkout not used for now
      .clkoutd (clk_pll), //output clkoutd
      .clkin   (clk_27)   //input clkin
   );

   //CLKDIV instantiation
   Gowin_CLKDIV u_clkdiv (
      .clkout  (clk_div), //output clkout
      .hclkin  (clk_pll), //input hclkin
      .resetn  (arst_n)   //input resetn
    );

   //ROM instantiation
   ROM u_patterns ( 
      .dout_o  (dout_o),
      .ad_i    (ad_i),
      .clk     (memclk),
      .arst_n  (arst_n)
   );                                         

   //address generator and final stage of clock divider
   always_ff @(posedge clk_div or negedge arst_n) begin
      if(arst_n == 0) begin                          
          pc <= '0;
      end
      else begin
          pc <= 15'(pc + 15'b1);
      end
   end

   assign led_n = ~dout_o; // assign LEDs to memory output

endmodule : lab_3

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/08/03 TI: initial creation    
 2022/09/03 TI: edit
*/
