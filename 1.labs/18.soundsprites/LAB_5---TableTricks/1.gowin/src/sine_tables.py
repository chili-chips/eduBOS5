#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 18, part 5: writes tables_pkg.sv, the tables of the tricks, each 256
# entries of a quarter sine, 0 to 32767:
#   COARSE  sin(a + b): 16 x 16 coarse angles, 15 bits
#   FINE    cos(a) sin(c): what the last 4 bits, c, add, 8 bits, signed
#   LESS_X  sin - x: the lab 15 table less the line 128 i + 64, 13 bits
#
#   usage: python3 sine_tables.py   (in this folder; then run-format.sh)

import math
import pathlib

U = math.pi / 2 / 4096  # 4096 steps a quarter
coarse = [round(32767 * math.sin(U * (16 * i + 8))) for i in range(256)]
fine = [round(32767 * math.cos(U * (256 * (i >> 4) + 136)) * math.sin(U * ((i & 15) + 0.5 - 8)))
        for i in range(256)]
less_x = [round(32767 * math.sin(16 * U * (i + 0.5))) - (128 * i + 64) for i in range(256)]
assert max(coarse) < 2**15 and -128 <= min(fine) and max(fine) < 128
assert 0 <= min(less_x) and max(less_x) < 2**13


def rows(v, f):
    return ",\n".join("      " + ", ".join(f(x) for x in v[i:i + 8]) for i in range(0, 256, 8))


text = f"""// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 5: the tables of the tricks, written by sine_tables.py.
//==========================================================================

package tables_pkg;

  // sin(a + b), a and b 4 bits each
  localparam logic [14:0] COARSE[256] = '{{
{rows(coarse, lambda x: f"15'd{x}")}
  }};

  // cos(a) sin(c), a and c 4 bits each
  localparam logic signed [7:0] FINE[256] = '{{
{rows(fine, lambda x: f"-8'sd{-x}" if x < 0 else f"8'sd{x}")}
  }};

  // the sine less a straight line
  localparam logic [12:0] LESS_X[256] = '{{
{rows(less_x, lambda x: f"13'd{x}")}
  }};

endpackage : tables_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
"""
pathlib.Path(__file__).with_name("tables_pkg.sv").write_text(text, encoding="utf-8")
