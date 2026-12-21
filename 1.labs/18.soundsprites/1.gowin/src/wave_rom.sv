// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   Lab 18's recordings in block RAM: 2048 words of two samples
//   (sounds_pkg), 64 Kbit, 4 block RAMs. The bus is the wave table's
//   memory bus: vld and addr held until rdy, the word with rdy. The ROM
//   answers the next clock.
//==========================================================================

module wave_rom
  import sounds_pkg::*;
(
    input  logic        clk,
    input  logic        srst_n,
    input  logic        vld,
    input  logic [10:0] addr,
    output logic        rdy,
    output logic [31:0] rdat
);

  logic [31:0] rom[SOUND_WORDS];

  // two loops: Gowin stops a loop at 2000 rounds
  initial begin
    for (int h = 0; h < SOUND_WORDS / 64; h++) begin
      for (int l = 0; l < 64; l++) begin
        rom[64*h+l] = SOUND_ROM[64*h+l];
      end
    end
  end

  always_ff @(posedge clk) begin : _rom
    rdat <= rom[addr];
  end : _rom

  // a clock after the request; then a clock off, as the request drops
  always_ff @(negedge srst_n or posedge clk) begin : _rdy
    if (srst_n == 1'b0) begin
      rdy <= 1'b0;
    end
    else begin
      rdy <= vld & ~rdy;
    end
  end : _rdy

endmodule : wave_rom

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
