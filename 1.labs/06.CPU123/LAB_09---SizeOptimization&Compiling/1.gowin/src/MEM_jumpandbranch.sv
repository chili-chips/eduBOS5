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

      // addi x1, x0, 1      /* x1  = 1*/
      // addi x2, x0, 1      /* x2  = 1*/
      // jal  x3, label1     /* x3  = 3*4*/
      // /* jump back here with jalr*/
      // addi x5, x0, 1      /* x5  = 1*/
      // beq  x1, x2, label2 /* branch to label 2*/
      // label1:
      // jalr x4, 0(x3)
      // label2:
      // bne  x0, x1, label3 /* bne tested*/     
      // addi x0, x0, 0      /* nop*/
      // label3:
      // blt  x0, x1, label4 /* blt tested*/     
      // addi x0, x0, 0      /* nop*/
      // label4:
      // bltu x0, x1, label5 /* bltu tested*/
      // addi x0, x0, 0      /* nop*/
      // label5:
      // bge x1, x0, label6  /* bge tested*/
      // addi x0, x0, 0      /* nop*/
      // label6:
      // bgeu x1, x0, label7 /* bgeu tested*/
      // addi x0, x0, 0      /* nop*/
      // label7:
      // jalr x6, 0(x4)      /* back to branching*/