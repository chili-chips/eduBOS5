// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// main() of the Verilator benches here, in place of the one --binary
// makes: the same, with the assertions off at the start. Registers may start at
// random values (+verilator+rand+reset+2), and a `unique if' on a flop with
// no reset would fire before the reset acts; $assertoff does not stop it
// (Verilator 5.055). Each bench turns them on ($asserton) after its reset.
// Build: verilator --cc --exe --build --prefix Vtb ... vmain.cpp
//==========================================================================
#include "verilated.h"
#include "Vtb.h"

int main(int argc, char **argv, char **) {
  const std::unique_ptr<VerilatedContext> contextp{new VerilatedContext};
  contextp->threads(1);
  contextp->commandArgs(argc, argv);
  contextp->assertOn(false);
#if VM_TRACE
  contextp->traceEverOn(true);  // for $dumpvars
#endif
  const std::unique_ptr<Vtb> topp{new Vtb{contextp.get(), ""}};

  // until $finish
  while (!contextp->gotFinish()) {
    topp->eval();
    if (!topp->eventsPending()) break;
    contextp->time(topp->nextTimeSlot());
  }
  if (!contextp->gotFinish()) {
    VL_DEBUG_IF(VL_PRINTF("+ Exiting without $finish; no events left\n"););
  }
  topp->final();
  contextp->statsPrintSummary();
  return 0;
}

// -----------------------------------------------------------------------------
// Project:     eduBOS5
// Description: RISC-V CPU for teaching and FPGA SoCs
// Version:     1.0
// Date:        Dec 4, 2026
// -----------------------------------------------------------------------------
