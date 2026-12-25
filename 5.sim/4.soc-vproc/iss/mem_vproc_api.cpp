// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The rv32 ISS's memory accesses: with access_sim, one bus cycle with the
// byte enables of the access (VProc, soc_cpu.VPROC.sv); else the ISS's own
// memory (mem_model's C model, node 0). Ported from wireguard-fpga and
// openPCIE (models/rv32/usercode).
//==========================================================================

#include "mem_vproc_api.h"

void write_word(uint32_t byte_addr, uint32_t data, bool access_sim) {
  if (access_sim) {
    VWriteBE(byte_addr & ~0x3u, data, 0xf, NORMAL_UPDATE, node);
  }
  else {
    WriteRamWord(byte_addr, data, LITTLE_ENDIAN_MEM, node);
  }
}

void write_hword(uint32_t byte_addr, uint32_t data, bool access_sim) {
  if (access_sim) {
    VWriteBE(byte_addr & ~0x3u, data << ((byte_addr & 0x2) * 8), 0x3u << (byte_addr & 0x2),
             NORMAL_UPDATE, node);
  }
  else {
    WriteRamHWord(byte_addr, data, LITTLE_ENDIAN_MEM, node);
  }
}

void write_byte(uint32_t byte_addr, uint32_t data, bool access_sim) {
  if (access_sim) {
    VWriteBE(byte_addr & ~0x3u, data << ((byte_addr & 0x3) * 8), 0x1u << (byte_addr & 0x3),
             NORMAL_UPDATE, node);
  }
  else {
    WriteRamByte(byte_addr, data, node);
  }
}

uint32_t read_word(uint32_t byte_addr, bool access_sim) {
  uint32_t word;
  if (access_sim) {
    VRead(byte_addr & ~0x3u, &word, NORMAL_UPDATE, node);
  }
  else {
    word = ReadRamWord(byte_addr & ~0x3u, LITTLE_ENDIAN_MEM, node);
  }
  return word;
}

uint32_t read_hword(uint32_t byte_addr, bool access_sim) {
  return (read_word(byte_addr, access_sim) >> ((byte_addr & 0x2) * 8)) & 0xffff;
}

uint32_t read_byte(uint32_t byte_addr, bool access_sim) {
  return (read_word(byte_addr, access_sim) >> ((byte_addr & 0x3) * 8)) & 0xff;
}

uint32_t read_instr(uint32_t byte_addr, bool access_sim) {
  return read_word(byte_addr, access_sim);
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
