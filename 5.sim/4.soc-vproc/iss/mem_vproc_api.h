// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The rv32 ISS's memory accesses: a bus cycle in the simulation (VProc), or
// the ISS's own memory (mem_model's C model). Ported from wireguard-fpga and
// openPCIE (models/rv32/usercode).
//==========================================================================

#ifndef MEM_VPROC_API_H
#define MEM_VPROC_API_H

#include <cstdint>

extern "C" {
#include "VUser.h"
#include "mem.h"
}

#define NORMAL_UPDATE     0  // VProc: no delta-cycle update
#define LITTLE_ENDIAN_MEM 1

extern const int node;

extern void     write_word(uint32_t byte_addr, uint32_t data, bool access_sim = false);
extern void     write_hword(uint32_t byte_addr, uint32_t data, bool access_sim = false);
extern void     write_byte(uint32_t byte_addr, uint32_t data, bool access_sim = false);
extern uint32_t read_word(uint32_t byte_addr, bool access_sim = false);
extern uint32_t read_instr(uint32_t byte_addr, bool access_sim = false);
extern uint32_t read_hword(uint32_t byte_addr, bool access_sim = false);
extern uint32_t read_byte(uint32_t byte_addr, bool access_sim = false);

#endif

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
