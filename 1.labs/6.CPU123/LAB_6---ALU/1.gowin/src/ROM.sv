module ROM( 
   input  logic [7:0]  ad_i,
   output logic [31:0] dout_o /* synthesis syn_romstyle = "block_rom" */
);
   import edubos5_pkg::*;

   always_comb begin
      unique case (ad_i) 

         8'd0:   dout_o = 32'h00100093;
         8'd1:   dout_o = 32'h00008113;
         8'd2:   dout_o = 32'h00010193;
         8'd3:   dout_o = 32'h00100213;
         8'd4:   dout_o = 32'h401101b3;
         8'd5:   dout_o = 32'h001090b3;
         8'd6:   dout_o = 32'h0000c293;
         8'd7:   dout_o = 32'h0000e313;
         8'd8:   dout_o = 32'h0010f393;
         8'd9:   dout_o = 32'h0020d433;
         8'd10:   dout_o = 32'h4020d4b3;
         8'd11:   dout_o = 32'hfff00193;
         8'd12:   dout_o = 32'h0041a533;
         8'd13:   dout_o = 32'h00322533;
         8'd14:   dout_o = 32'h00323533;
         8'd15:   dout_o = 32'h0041b533;
         8'd16:   dout_o = 32'h00944133;
         8'd17:   dout_o = 32'h00946133;
         default: dout_o = '0;
      endcase
   end
endmodule: ROM
