// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 18, part 4: the board's choice of effect. The effects and their
// numbers are in the library (2.rtl/1.lib/audio/effects, effects_pkg).
//==========================================================================

package lab_18_4_pkg;

  // S1's order
  typedef enum logic [1:0] {
    EFFECT_DRY    = 2'd0,
    EFFECT_ECHO   = 2'd1,
    EFFECT_CHORUS = 2'd2,
    EFFECT_REVERB = 2'd3
  } effect_t;

endpackage : lab_18_4_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: lab 18: soundsprites
// -----------------------------------------------------------------------------
