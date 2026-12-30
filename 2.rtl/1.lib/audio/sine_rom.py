#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Writes the two sine tables of lab 15, each a quarter of a period in 256
# entries, and the logic that unfolds it into a whole period:
#   sine_rom.sv     the plain table: entry i is
#                   round(32767 x sin(2 pi (i + 0.5) / 1024)): half a step
#                   off 0, so the second quarter is the first read
#                   backwards (~i), exactly
#   sine_interp.sv  the table with a straight line between its points:
#                   entry j is the point t(j) = round(32767 x
#                   sin(2 pi j / 1024)) and the slope t(j + 1) - t(j)
#
#   usage: python3 sine_rom.py   (in this folder; then run-format.sh)

import math
import pathlib

N = 256
values = [round(32767 * math.sin(2 * math.pi * (i + 0.5) / (4 * N))) for i in range(N)]
rows = "\n".join(f"      8'd{i}: e = 15'd{v};" for i, v in enumerate(values) if i != N - 1)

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
    logic [14:0] e;  // the entry
    unique case (i)
{rows}
      default: e = 15'd{values[-1]};  // 8'd{N - 1}
    endcase
    return e;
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

# the points, 0 to 256 (a quarter and its end), and the slope to the next
points = [round(32767 * math.sin(2 * math.pi * j / (4 * N))) for j in range(N + 1)]
slopes = [points[j + 1] - points[j] for j in range(N)]
assert max(slopes) < 256 and min(slopes) >= 0
rows = "\n".join(f"      8'd{j}: e = {{8'd{slopes[j]}, 15'd{points[j]}}};" for j in range(N - 1))

text = f"""// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The sine from a table, with a straight line between its points (lab
//   15): sine_rom's 256 entries a quarter, but 64 times as accurate, for
//   one multiplier. Written by sine_rom.py.
//
//   Entry j holds a point of the quarter sine, t(j) = round(32767 x
//   sin(2 pi j / 1024)), and the slope to the next, d(j) = t(j + 1) - t(j):
//   0 to 201, 8 bits. One read gives both ends of the line.
//
//   phase, the top 20 bits of the oscillator's 32:
//     phase[19:18]  the quarter: 0 up, 1 down, 2 and 3 the same, negative
//     phase[17:10]  the point j in the quarter
//     phase[ 9: 0]  f, how far towards the next point, in 1024ths
//
//     sine = t(j) + d(j) x f / 1024, rounded
//
//   Going down (quarters 1, 3) the table is read backwards: the point
//   ~j, the way 1024 - f. At exactly 90 degrees that is t(255) + d(255),
//   the point 256, 32767: no 257th entry needed.
//
//   A sine every clock, three clocks after its phase: the ROM's read, the
//   multiply, the add and the sign. The ROM is a block RAM (6 Kbit of 18).
//==========================================================================

module sine_interp (
    input  logic               clk,
    input  logic               srst_n,
    input  logic        [19:0] phase,  // a turn is 2**20
    output logic signed [15:0] sine
);

  // the quarter sine's points and slopes: {{d(j), t(j)}}
  function automatic logic [22:0] entry(input logic [7:0] j);
    logic [22:0] e;
    unique case (j)
{rows}
      default: e = {{8'd{slopes[-1]}, 15'd{points[N - 1]}}};  // 8'd{N - 1}
    endcase
    return e;
  endfunction

  logic        [ 7:0] j;  // the point
  logic        [10:0] f;  // how far towards the next: 0 to 1024
  logic        [22:0] e;  // the ROM's output: {{d, t}}
  logic        [10:0] f1;
  logic        [18:0] dx;  // d x f
  logic        [14:0] t2;
  logic        [ 1:0] neg;  // the second half of the turn: negated

  // going down, read backwards: the point ~j, the way 1024 - f
  assign j = phase[18] ? ~phase[17:10] : phase[17:10];
  assign f = phase[18] ? 11'd1024 - 11'(phase[9:0]) : 11'(phase[9:0]);

  always_ff @(posedge clk) begin : _line
    e  <= entry(j);  // 1: the ROM
    f1 <= f;
    dx <= e[22:15] * f1;  // 2: the multiply
    t2 <= e[14:0];
    sine <= neg[1] ? -(16'(t2) + 16'((dx + 19'd512) >> 10))  // 3: the add, the sign
                   :  (16'(t2) + 16'((dx + 19'd512) >> 10));
  end : _line

  // neg picks the sign: a control flop, with a reset
  always_ff @(negedge srst_n or posedge clk) begin : _neg
    if (srst_n == 1'b0) begin
      neg <= '0;
    end
    else begin
      neg <= {{neg[0], phase[19]}};
    end
  end : _neg

endmodule : sine_interp

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
"""

pathlib.Path(__file__).with_name("sine_interp.sv").write_text(text, encoding="utf-8")
print("sine_rom.py: wrote sine_rom.sv and sine_interp.sv")
