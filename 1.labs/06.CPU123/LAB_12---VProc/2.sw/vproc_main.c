// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 12: where VProc starts the C. VProc calls VUserMain0 (node
// 0) when the simulation starts, as a coroutine (our patch); each VWrite,
// VRead, VTick hands the simulator a bus cycle and waits for it to finish.
// On a CPU, start.S would call app_main() instead.

#include "VUser.h"

void app_main(void);

void VUserMain0(void) {
  VTick(20, 0);  // past the reset
  app_main();
  for (;;) {  // the program is over: the simulation goes on, the bench ends it
    VTick(1000, 0);
  }
}
