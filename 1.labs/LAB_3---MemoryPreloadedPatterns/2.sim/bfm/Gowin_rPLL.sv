module Gowin_rPLL (
   input  logic clkin,
   output logic clkout,
   output logic clkoutd
);

   logic [9:0] cnt = '0; //900 puta manji
   logic clk = 1'b0;

   always_ff @(posedge clkin) begin
      if(cnt == 899) begin
         cnt <= '0;
         clk <= clk ^ 1'b1;
      end
      else if (cnt == 449) begin
         clk <= clk ^ 1'b1;
         cnt <= 10'(cnt + 10'b1);
      end
      else begin
         cnt <= 10'(cnt + 10'b1);
      end
   end

   assign clkoutd = clk;
   assign clkout  = cnt[6];
   
endmodule: Gowin_rPLL
