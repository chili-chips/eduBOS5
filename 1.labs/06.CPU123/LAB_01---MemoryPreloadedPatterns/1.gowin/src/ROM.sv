// SPDX-FileCopyrightText: 2022-2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   CPU123 lab 1: a ROM of 32 LED patterns, 6 bits each (bit n is LEDn,
//   1: lit). The patterns are random numbers, made by a script. Synchronous:
//   the pattern at ad_i comes out a clock later, as from a block RAM.
//   Synthesis picks a block RAM or LUTs for it.
//==========================================================================

module ROM (
    input  logic       clk,
    input  logic [4:0] ad_i,   // the address
    output logic [5:0] dout_o  // the pattern, a clock later
);

  always_ff @(posedge clk) begin : _rom
    unique case (ad_i)
      5'd0:    dout_o <= 6'b011011;  // 27
      5'd1:    dout_o <= 6'b000100;  //  4
      5'd2:    dout_o <= 6'b011001;  // 25
      5'd3:    dout_o <= 6'b011100;  // 28
      5'd4:    dout_o <= 6'b000001;  //  1
      5'd5:    dout_o <= 6'b111011;  // 59
      5'd6:    dout_o <= 6'b000010;  //  2
      5'd7:    dout_o <= 6'b111011;  // 59
      5'd8:    dout_o <= 6'b010010;  // 18
      5'd9:    dout_o <= 6'b111010;  // 58
      5'd10:   dout_o <= 6'b101000;  // 40
      5'd11:   dout_o <= 6'b011000;  // 24
      5'd12:   dout_o <= 6'b001001;  //  9
      5'd13:   dout_o <= 6'b100110;  // 38
      5'd14:   dout_o <= 6'b110011;  // 51
      5'd15:   dout_o <= 6'b001101;  // 13
      5'd16:   dout_o <= 6'b101100;  // 44
      5'd17:   dout_o <= 6'b111001;  // 57
      5'd18:   dout_o <= 6'b000010;  //  2
      5'd19:   dout_o <= 6'b001011;  // 11
      5'd20:   dout_o <= 6'b110101;  // 53
      5'd21:   dout_o <= 6'b011010;  // 26
      5'd22:   dout_o <= 6'b101111;  // 47
      5'd23:   dout_o <= 6'b010011;  // 19
      5'd24:   dout_o <= 6'b110000;  // 48
      5'd25:   dout_o <= 6'b110001;  // 49
      5'd26:   dout_o <= 6'b010100;  // 20
      5'd27:   dout_o <= 6'b101000;  // 40
      5'd28:   dout_o <= 6'b100100;  // 36
      5'd29:   dout_o <= 6'b111001;  // 57
      5'd30:   dout_o <= 6'b001110;  // 14
      5'd31:   dout_o <= 6'b000100;  //  4
      default: dout_o <= '0;
    endcase
  end : _rom

endmodule : ROM

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: CPU123 lab 1: memory with preloaded patterns
// -----------------------------------------------------------------------------
