module Gowin_CLKDIV(
   output logic clkout,
   input  logic hclkin,
   input  logic resetn 
);
   logic [2:0] cnt = '0;

   always_ff @(posedge hclkin or negedge resetn) begin
      if(resetn == 0) begin
         cnt <= '0;
      end
      else begin
         cnt <= cnt + 1;
      end
   end

   assign clkout = cnt[2];
   
endmodule : Gowin_CLKDIV
