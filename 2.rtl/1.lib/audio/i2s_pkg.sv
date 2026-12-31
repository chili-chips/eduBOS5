// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   The I2S sample, for i2s_master and its users.
//==========================================================================

package i2s_pkg;

  // one sample: 16 bits, two's complement, left and right. Packed left first,
  // so bit 31 is the left word's MSB: the first bit of a frame on the wire
  typedef struct packed {
    logic [15:0] left;   // [31:16]
    logic [15:0] right;  // [15:0]
  } sample_t;

endpackage : i2s_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: the I2S sample (lab 14)
// -----------------------------------------------------------------------------
