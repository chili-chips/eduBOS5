// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The native CPU of the co-simulation: VProc node 0 runs the eduSOC
// firmware compiled for the PC (5.build/sw with VPROC defined), and these
// are the functions its HAL (edusoc.h) calls:
//   edusoc_vp_read, edusoc_vp_write  one bus cycle in soc_cpu.VPROC.sv, of
//                                    the address and byte enables eduBOS5
//                                    would use, then GAP clocks
//   edusoc_vp_cycles                 the CPU's cycle counter (rdcycle on
//                                    eduBOS5): soc_cpu.VPROC.sv's, page 0xF
// The program: +APP=<name>, as for the RTL bench (default main). Each one is
// linked in with its main() renamed fw_<name>_main (cosim-build.sh).
// The CPU reset (VProc interrupt bit 3: the SoC's, or the UART loader's)
// starts main() again at the next access; the firmware's static variables
// keep their values (eduBOS5 would set them again in boot.s).
//==========================================================================

#include <csetjmp>
#include <cstdint>
#include <cstring>

extern "C" {
#include "VUser.h"
}

// the programs: COSIM_APPS is a list of APP(<name>), from cosim-build.sh
#define APP(n) int fw_##n##_main(void);
COSIM_APPS
#undef APP

static const struct {
  const char *name;
  int (*main)(void);
} apps[] = {
#define APP(n) {#n, fw_##n##_main},
    COSIM_APPS
#undef APP
};

extern "C" const char *edusoc_cosim_app_name(void);  // cosim_dpi.cpp: +APP

// the clocks after each access, about the instructions eduBOS5 runs
// between two accesses (a polling loop: 2 or 3)
#ifndef COSIM_GAP
#define COSIM_GAP 2
#endif

static const int      node     = 0;
static const uint32_t cnt_addr = 0xF0000000;  // soc_cpu.VPROC.sv: cycle, cycleh

static volatile bool in_reset   = true;   // until the first callback says otherwise
static volatile bool reset_seen = false;  // a reset came, even one shorter than a wait
static jmp_buf       restart;

// VProc's interrupt callback; it must not call VProc itself
static int irq(int val) {
  in_reset = (val >> 3) & 1;
  reset_seen |= in_reset;
  return 0;
}

// after each access: the gap, then main() again if the CPU reset came
static void after_access(void) {
  if (COSIM_GAP > 0) {
    VTick(COSIM_GAP, node);
  }
  if (reset_seen) {
    longjmp(restart, 1);
  }
}

extern "C" uint32_t edusoc_vp_read(uint32_t addr, uint32_t bytes) {
  uint32_t w;
  VRead(addr & ~3u, &w, 0, node);
  after_access();
  w >>= 8 * (addr & 3);
  return (bytes == 4) ? w : w & ((1u << (8 * bytes)) - 1);
}

extern "C" void edusoc_vp_write(uint32_t addr, uint32_t data, uint32_t bytes) {
  uint32_t sh = 8 * (addr & 3);
  uint32_t be = ((1u << bytes) - 1) << (addr & 3);
  VWriteBE(addr & ~3u, data << sh, be, 0, node);
  after_access();
}

extern "C" uint32_t edusoc_vp_cycles(void) {
  return edusoc_vp_read(cnt_addr, 4);
}

// the program's end (idle_forever): time goes on; a CPU reset restarts it
extern "C" void edusoc_vp_idle(void) {
  for (;;) {
    VTick(100, node);
    if (reset_seen) {
      longjmp(restart, 1);
    }
  }
}

// =============================================
// VProc node 0
// =============================================

extern "C" void VUserMain0() {
  VRegIrq(irq, node);

  // a reset (setjmp returns 1) lands here: wait for its release
  if (setjmp(restart)) {
    VPrint("cosim: the CPU reset, main() starts again\n");
  }
  while (in_reset) {
    VTick(1, node);
  }
  reset_seen = false;

  const char *name  = edusoc_cosim_app_name();
  bool        found = false;
  for (const auto &a : apps) {
    if (strcmp(a.name, name) == 0) {
      found = true;
      a.main();
      VPrint("cosim: %s's main() returned\n", name);
    }
  }
  if (!found) {
    VPrint("cosim: no program %s in this build\n", name);
  }

  // a CPU with nothing to run: wait for a reset
  for (;;) {
    VTick(100, node);
    if (reset_seen) {
      longjmp(restart, 1);
    }
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
