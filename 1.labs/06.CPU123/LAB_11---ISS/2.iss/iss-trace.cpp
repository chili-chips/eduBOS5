// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// CPU123 lab 11: a program on the ISS, its trace.
//
//   iss-trace PROG.bin TRACE.txt [MAX]
//
// The ISS is the rv32 model of wyvernSemi (5.sim/0.models/wyvernsemi/rv32,
// GPL-3.0-or-later; this file links its class rv32i_cpu: RV32I, no CSRs).
// The program's image goes in at address 0, where it starts; then the ISS
// runs it one instruction at a time, and after each one this program
// writes a line of the trace, the same as the RTL bench
// (3.sim/tb_cpu123_lab11.sv) writes:
//
//   PC INSTR [xN=VALUE] [mADDR=BYTES]
//
// all in hex: the instruction's address and word; the register it wrote
// (none for x0); the bytes a store wrote, the lowest address first. A
// trap (here: a misaligned load or store; the ISS jumps to its fixed trap
// address, 4) adds " trap". It ends at a store to TOHOST (0x8000_0008,
// where a riscv-tests test writes how it ended; the line has "tohost=V"),
// or after MAX instructions (default 20000). On stderr: the count, and how
// many instructions a second the ISS ran.

#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>

#include "rv32i_cpu.h"

static const uint32_t TOHOST = 0x80000008u;

// what the memory callback saw during one instruction
static bool     st_seen, tohost_seen;
static uint32_t st_addr, st_data, tohost_val;
static int      st_bytes;

// every load and store goes through here first; the internal memory
// (2 MB from 0) does the work, but for TOHOST
static int mem_cb(const uint32_t addr, uint32_t &data, const int type, const rv32i_time_t) {
  if (addr == TOHOST) {
    if (type == MEM_WR_ACCESS_WORD) {
      tohost_seen = true;
      tohost_val  = data;
    }
    data = 0;
    return 1;  // done here: one clock
  }
  if ((type == MEM_WR_ACCESS_BYTE) || (type == MEM_WR_ACCESS_HWORD) ||
      (type == MEM_WR_ACCESS_WORD)) {
    st_seen  = true;
    st_addr  = addr;
    st_data  = data;
    st_bytes = (type == MEM_WR_ACCESS_BYTE) ? 1 : (type == MEM_WR_ACCESS_HWORD) ? 2 : 4;
  }
  return RV32I_EXT_MEM_NOT_PROCESSED;
}

// does this instruction write rd? (by its opcode)
static bool writes_rd(uint32_t insn) {
  switch (insn & 0x7fu) {
    case 0x37:  // LUI
    case 0x17:  // AUIPC
    case 0x6f:  // JAL
    case 0x67:  // JALR
    case 0x03:  // LOAD
    case 0x13:  // OP-IMM
    case 0x33:  // OP
      return true;
    default: return false;
  }
}

static bool is_jump_or_branch(uint32_t insn) {
  uint32_t op = insn & 0x7fu;
  return (op == 0x6f) || (op == 0x67) || (op == 0x63);
}

int main(int argc, char **argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: iss-trace PROG.bin TRACE.txt [MAX]\n");
    return 2;
  }
  unsigned long max = (argc > 3) ? strtoul(argv[3], nullptr, 0) : 20000ul;
  FILE         *tr  = fopen(argv[2], "w");
  if (tr == nullptr) {
    perror(argv[2]);
    return 2;
  }

  rv32i_cpu cpu(stderr);
  cpu.register_ext_mem_callback(mem_cb);  // first: the loader writes through it too
  if (cpu.read_binary(argv[1], 0) != 0) {
    fprintf(stderr, "iss-trace: cannot read %s\n", argv[1]);
    return 2;
  }

  rv32i_cfg_s cfg;
  cfg.num_instr = 1;  // one instruction a call

  unsigned long n  = 0;
  auto          t0 = std::chrono::steady_clock::now();
  while ((n < max) && !tohost_seen) {
    bool     fault;
    uint32_t pc   = cpu.pc_val();
    uint32_t insn = cpu.read_mem(pc, MEM_RD_ACCESS_INSTR, fault);
    st_seen       = false;
    cpu.run(cfg);
    n++;

    std::string line;
    char        buf[64];
    snprintf(buf, sizeof buf, "%08x %08x", pc, insn);
    line             = buf;
    uint32_t rd      = (insn >> 7) & 31u;
    bool     trapped = (cpu.pc_val() == 4u) && !is_jump_or_branch(insn) && (pc != 0u);
    if (trapped) {
      line += " trap";
    }
    else {
      if (writes_rd(insn) && (rd != 0u)) {
        snprintf(buf, sizeof buf, " x%u=%08x", rd, cpu.regi_val(rd));
        line += buf;
      }
      if (tohost_seen) {
        snprintf(buf, sizeof buf, " tohost=%08x", tohost_val);
        line += buf;
      }
      else if (st_seen) {
        snprintf(buf, sizeof buf, " m%08x=", st_addr);
        line += buf;
        for (int i = 0; i < st_bytes; i++) {
          snprintf(buf, sizeof buf, "%02x", (st_data >> (8 * i)) & 0xffu);
          line += buf;
        }
      }
    }
    fprintf(tr, "%s\n", line.c_str());
  }
  double s = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
  fclose(tr);
  fprintf(stderr, "iss-trace: %lu instructions in %.6f s, %.1f million a second%s\n", n, s,
          (s > 0.0) ? (double)n / s / 1e6 : 0.0, tohost_seen ? "" : ", no TOHOST");
  return 0;
}
