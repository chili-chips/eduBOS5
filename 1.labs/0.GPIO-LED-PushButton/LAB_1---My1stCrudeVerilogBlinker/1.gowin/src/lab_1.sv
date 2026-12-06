///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Description: 
//  LED blinker with two modes of operation, TOGGLE and THERMOMETER code
///////////////////////////////////////////////////////////////////////////////
/* verilator lint_off UNUSED */

module lab_1 (
   input  logic       clk_27,   // 27MHz external XTAL clock.          PIN52_IOR17A
   input  logic       arst_n,   // Button_S1: Async reset.             PIN4_IOL5A
   input  logic       butnS2_n, // Button_S2: UserApp. 0 when pressed. PIN3_IOT2A  
   output logic [6:1] led_n     // active0: Light up when 0
);

   logic [22:0]       cnt;
   logic              strobe;

   `ifdef SIM_ONLY
      assign strobe = &cnt[3:0];
   `else
      assign strobe = &cnt[22:0];
   `endif
 
   always_ff @(negedge arst_n or posedge clk_27) begin
      if (arst_n == 1'b0) begin
         led_n  <= '1;
         cnt    <= '0;
      end
      else begin
         cnt <= 23'(cnt + 23'b1);

         if (strobe == 1'b1) begin 
            // S2 button not pressed: TOGGLE all at once
            if (butnS2_n == 1'b1) begin 
               led_n <= ~led_n;
            end
            // S3 button pressed: Up/Down THERMOMETER code
            else begin
               led_n <= {led_n[5:1], ~led_n[6]};
            end

            // Q1) What happens when you press Button_S1? Why?
          
            // Q2) What happens on pressing Button_S2, then letting
            //    it go before thermometer completes the full round? 

            // Q3) What happens when you increase the counter from
            //    23 to 25 bits, or decrease it to 21 bits? Why?

         end
      end
   end

endmodule: lab_1

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/07/22 JI: initial creation    
 2022/09/02 TI: edit

*/
