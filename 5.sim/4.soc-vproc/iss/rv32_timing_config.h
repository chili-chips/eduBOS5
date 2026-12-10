// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The rv32 ISS's timing: the clocks of each kind of instruction, per core.
// Ported from openPCIE (models/rv32/usercode), which measured eduBOS5 and
// PicoRV32 on the RTL, fetch included: linear, jump or taken branch, load,
// store. eduSOC's eduBOS5 (3-stage, MUL_33X33): a multiply 6 clocks, a
// divide 37; the ISS has one count for both, the multiply's.
//==========================================================================

#ifndef RV32_TIMING_CONFIG_H
#define RV32_TIMING_CONFIG_H

#include <cstdint>

#include "rv32.h"

class rv32_timing_config {
 public:
  typedef struct {
    uint32_t linear_cycles;
    uint32_t jump_cycles;
    uint32_t load_cycles;
    uint32_t store_cycles;
    uint32_t trap_cycles;
    uint32_t mul_div_cycles;
    uint32_t float_cycles;
  } rv32_iss_timing_t;

 private:
  const rv32_iss_timing_t riscV        = {1, 4, 3, 3, 4, 34, 4};  // rv32's own
  const rv32_iss_timing_t picorv32     = {4, 4, 8, 7, 4, 4, 4};
  const rv32_iss_timing_t edubos5_2stg = {2, 2, 5, 2, 2, 5, 2};
  const rv32_iss_timing_t edubos5_3stg = {3, 4, 6, 3, 3, 6, 3};

 public:
  enum class risc_v_core_e {
    DEFAULT,      // rv32's own
    PICORV32,     // PicoRV32
    EDUBOS5STG2,  // eduBOS5, 2-stage
    EDUBOS5STG3   // eduBOS5, 3-stage (eduSOC)
  };

  int update_timing(rv32 *iss, risc_v_core_e core = risc_v_core_e::DEFAULT) {
    rv32_iss_timing_t m;
    switch (core) {
      case risc_v_core_e::PICORV32:
        m = picorv32;
        break;
      case risc_v_core_e::EDUBOS5STG2:
        m = edubos5_2stg;
        break;
      case risc_v_core_e::EDUBOS5STG3:
        m = edubos5_3stg;
        break;
      default:
        m = riscV;
        break;
    }
    int error = 0;
    error += iss->update_timing(rv32::timing_index_e::TIMING_LINEAR, m.linear_cycles);
    error += iss->update_timing(rv32::timing_index_e::TIMING_JUMP, m.jump_cycles);
    error += iss->update_timing(rv32::timing_index_e::TIMING_LOAD, m.load_cycles);
    error += iss->update_timing(rv32::timing_index_e::TIMING_STORE, m.store_cycles);
    error += iss->update_timing(rv32::timing_index_e::TIMING_TRAP, m.trap_cycles);
    error += iss->update_timing(rv32::timing_index_e::TIMING_MUL_DIV, m.mul_div_cycles);
    error += iss->update_timing(rv32::timing_index_e::TIMING_FLOAT, m.float_cycles);
    return error;
  }
};

#endif

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
