#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Writes sine_rom.sv: a quarter of a sine period, 256 samples, Q15, and the
# logic that unfolds it into a whole period of 1024.
#
#   usage: python3 sine_rom.py   (in this folder; then run-format.sh)
#
# Entry i is round(32767 x sin(2 pi (i + 0.5) / 1024)): half a step off 0,
# so the second quarter is the first read backwards (~i), exactly.

import math
import pathlib

N = 256
values = [round(32767 * math.sin(2 * math.pi * (i + 0.5) / (4 * N))) for i in range(N)]
rows = "\n".join(f"      8'd{i}: q = 15'd{v};" for i, v in enumerate(values) if i != N - 1)

text = f"""// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The sine from a table (lab 15): a quarter period in a ROM, 256 samples
//   of 15 bits; symmetry gives the other three quarters. Written by
//   sine_rom.py: entry i is round(32767 x sin(2 pi (i + 0.5) / 1024)).
//
//   phase, the top 10 bits of the oscillator's 32:
//     phase[9:8]  the quarter: 0 up, 1 down (the index read backwards),
//                 2 and 3 the same, negative
//     phase[7:0]  the index in the quarter
//
//   A sine every clock, two clocks after its phase: the ROM's read, then
//   the sign. The ROM is a block RAM (4 Kbit of 18).
//==========================================================================

module sine_rom (
    input  logic               clk,
    input  logic               srst_n,
    input  logic        [ 9:0] phase,  // 1024 to a turn
    output logic signed [15:0] sine
);

  // the quarter sine: 0 to 32767, the table
  function automatic logic [14:0] quarter(input logic [7:0] i);
    logic [14:0] q;
    unique case (i)
{rows}
      default: q = 15'd{values[-1]};  // 8'd{N - 1}
    endcase
    return q;
  endfunction

  logic [ 7:0] addr;
  logic [14:0] q;  // the ROM's output
  logic        neg;  // the second half of the turn: q is negated

  // the second and fourth quarters read the table backwards
  assign addr = phase[8] ? ~phase[7:0] : phase[7:0];

  always_ff @(posedge clk) begin : _rom
    q <= quarter(addr);
  end : _rom

  // neg picks the sign: a control flop, with a reset
  always_ff @(negedge srst_n or posedge clk) begin : _neg
    if (srst_n == 1'b0) begin
      neg <= 1'b0;
    end
    else begin
      neg <= phase[9];
    end
  end : _neg

  always_ff @(posedge clk) begin : _sign
    sine <= neg ? -$signed({{1'b0, q}}) : $signed({{1'b0, q}});
  end : _sign

endmodule : sine_rom

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
"""

pathlib.Path(__file__).with_name("sine_rom.sv").write_text(text, encoding="utf-8")
print("sine_rom.py: wrote sine_rom.sv")
