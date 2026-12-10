// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// soc_cpu.VPROC.sv's DPI-C functions, for both CPUs of the co-simulation:
//   edusoc_cosim_app   the bench's +APP (the native CPU runs that program)
//   edusoc_cosim_imem  a word of IMEM into the ISS's memory (mem_model's C
//                      model, node 0), at each release of the CPU reset
//==========================================================================

#include <cstdint>
#include <string>

extern "C" {
#include "mem.h"
}

static std::string app = "main";

extern "C" void edusoc_cosim_app(const char *name) {
  app = name;
}

extern "C" const char *edusoc_cosim_app_name(void) {
  return app.c_str();
}

extern "C" void edusoc_cosim_imem(int addr, int data) {
  WriteRamWord((uint32_t)addr, (uint32_t)data, 1, 0);
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
