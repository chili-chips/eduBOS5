///////////////////////////////////////////////////////////////////////////////
//
// SPDX-FileCopyrightText: 2022 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//-----------------------------------------------------------------------------
// Description: 
//  LED blinker with two modes of operation, TOGGLE and THERMOMETER code
///////////////////////////////////////////////////////////////////////////////
module lab_2 (
   input  logic       clk_27,   // 27MHz external XTAL clock.          PIN52_IOR17A
   input  logic       arst_n,   // Button_S1: Async reset.             PIN4_IOL5A
   input  logic       butnS2_n, // Button_S2: UserApp. 0 when pressed. PIN3_IOT2A
   output logic [6:1] led_n     // active0: Light up when 0
);
   `ifdef SIM_ONLY
      localparam CNT_WIDTH = 4;
   `else
      localparam CNT_WIDTH = 25;
   `endif 
   typedef logic [CNT_WIDTH-1:0] cnt_t;
   cnt_t cnt;

   always_ff @(negedge arst_n or posedge clk_27) begin //another always block for clock drive
      if(arst_n == 1'b0) begin
         cnt <= '0;
      end
      else begin
         cnt <= cnt_t'(cnt + cnt_t'(1));
      end
   end

   always_ff @(negedge arst_n or posedge cnt[CNT_WIDTH-1]) begin //now its driven by our MSB of cnt
      if (arst_n == 1'b0) begin
         led_n  <= '1;
      end
      else begin 
         if (butnS2_n == 1'b1) begin 
            led_n <= ~led_n;
         end
         else begin
            led_n <= {led_n[5:1], ~led_n[6]};
         end
      end
   end

endmodule: lab_2

/*
-----------------------------------------------------------------------------
Version History:
-----------------------------------------------------------------------------
 2022/08/23 TI: initial creation    

*/
