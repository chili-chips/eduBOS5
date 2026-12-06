module ROM( 
   input  logic [7:0]  ad_i,
   output logic [31:0] dout_o /* synthesis syn_romstyle = "block_rom" */
);
   import edubos5_pkg::*;

   always_comb begin
      unique case (ad_i) 

         8'd0:   dout_o = 32'h00100093;
         8'd1:   dout_o = 32'h00100113;
         8'd2:   dout_o = 32'h00c001ef;
         8'd3:   dout_o = 32'h00100293;
         8'd4:   dout_o = 32'h00208463;
         8'd5:   dout_o = 32'h00018267;
         8'd6:   dout_o = 32'h00101463;
         8'd7:   dout_o = 32'h00000013;
         8'd8:   dout_o = 32'h00104463;
         8'd9:   dout_o = 32'h00000013;
         8'd10:   dout_o = 32'h00106463;
         8'd11:   dout_o = 32'h00000013;
         8'd12:   dout_o = 32'h0000d463;
         8'd13:   dout_o = 32'h00000013;
         8'd14:   dout_o = 32'h0000f463;
         8'd15:   dout_o = 32'h00000013;
         8'd16:   dout_o = 32'h00020367;
         default: dout_o = '0;
      endcase
   end
endmodule: ROM
