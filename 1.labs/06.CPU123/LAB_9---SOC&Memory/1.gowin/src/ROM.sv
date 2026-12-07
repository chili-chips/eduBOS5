module ROM( 
   input  logic [7:0]  ad_i,
   output logic [31:0] dout_o /* synthesis syn_romstyle = "block_rom" */
);
   import edubos5_pkg::*;

   always_comb begin
      unique case (ad_i) 

         8'd0:   dout_o = 32'h000fa097;
         8'd1:   dout_o = 32'h003e8137;
         default: dout_o = '0;
      endcase
   end
endmodule: ROM
