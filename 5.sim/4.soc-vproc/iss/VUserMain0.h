// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The rv32 ISS on VProc node 0: its configuration (vusermain.cfg).
// Ported from wireguard-fpga and openPCIE (5.sim/models/rv32/usercode),
// whose integration Simon Southwell (wyvernSemi) wrote.
//==========================================================================

#ifndef VUSERMAIN0_H
#define VUSERMAIN0_H

#include <cstdint>
#include <cstdio>
#include <cstdlib>

#include "mem_vproc_api.h"
#include "rv32.h"
#include "rv32_cpu_gdb.h"
#include "rv32_timing_config.h"

#ifndef CFGFILENAME
#define CFGFILENAME "vusermain.cfg"
#endif
#define MAXARGS 100

// by default no access goes to the simulation
#define EXT_ACCESS_BASE 0xFFFFFFFF
#define EXT_ACCESS_TOP  0xFFFFFFFF

typedef struct vusermain_cfg_s {
  uint32_t ext_access_base_addr;  // -x: from here ...
  uint32_t ext_access_top_addr;   // -X: ... to below here, loads and stores are bus cycles
  bool     load_binary;           // -B: -t is a raw binary, not an ELF file
  uint32_t bin_load_addr;         // -L: where the binary goes
  rv32_timing_config::risc_v_core_e riscv_core;  // -V: the timing model

  vusermain_cfg_s() {
    ext_access_base_addr = EXT_ACCESS_BASE;
    ext_access_top_addr  = EXT_ACCESS_TOP;
    load_binary          = false;
    bin_load_addr        = 0;
    riscv_core           = rv32_timing_config::risc_v_core_e::DEFAULT;
  }
} vusermain_cfg_t;

#endif

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
