module ROM( 
   input  logic       arst_n,
   input  logic       clk,
   input  logic [4:0] ad_i,
   output logic [5:0] dout_o /* synthesis syn_romstyle = "block_rom" */
);
   always_ff @(posedge clk or negedge arst_n) begin
      if(arst_n == 1'b0) begin
         dout_o <= '0;
      end
      else begin
         unique case (ad_i) //script-generated random numbers
            5'd0:    dout_o <= 6'd27;
            5'd1:    dout_o <= 6'd4;
            5'd2:    dout_o <= 6'd25;
            5'd3:    dout_o <= 6'd28;
            5'd4:    dout_o <= 6'd1;
            5'd5:    dout_o <= 6'd59;
            5'd6:    dout_o <= 6'd2;
            5'd7:    dout_o <= 6'd59;
            5'd8:    dout_o <= 6'd18;
            5'd9:    dout_o <= 6'd58;
            5'd10:   dout_o <= 6'd40;
            5'd11:   dout_o <= 6'd24;
            5'd12:   dout_o <= 6'd9;
            5'd13:   dout_o <= 6'd38;
            5'd14:   dout_o <= 6'd51;
            5'd15:   dout_o <= 6'd13;
            5'd16:   dout_o <= 6'd44;
            5'd17:   dout_o <= 6'd57;
            5'd18:   dout_o <= 6'd2;
            5'd19:   dout_o <= 6'd11;
            5'd20:   dout_o <= 6'd53;
            5'd21:   dout_o <= 6'd26;
            5'd22:   dout_o <= 6'd47;
            5'd23:   dout_o <= 6'd19;
            5'd24:   dout_o <= 6'd48;
            5'd25:   dout_o <= 6'd49;
            5'd26:   dout_o <= 6'd20;
            5'd27:   dout_o <= 6'd40;
            5'd28:   dout_o <= 6'd36;
            5'd29:   dout_o <= 6'd57;
            5'd30:   dout_o <= 6'd14;
            5'd31:   dout_o <= 6'd4;

            default: dout_o <= 6'd31;
         endcase
      end
   end
endmodule: ROM
