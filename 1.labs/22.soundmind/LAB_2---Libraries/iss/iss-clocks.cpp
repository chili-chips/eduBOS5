// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// Lab 22, part 2: a firmware image on the ISS, with eduBOS5's clocks, and
// as much IMEM and DMEM as it needs. For a program that does not fit
// eduSOC's 32 KB of IMEM: how many clocks it would take, if it did.
//
//   iss-clocks PROG.bin [STOP] [MAX_CLOCKS]
//
// The ISS is wyvernSemi's rv32 (5.sim/0.models/wyvernsemi, GPL-3.0-or-later),
// with eduBOS5's 3-state timing (5.sim/4.soc-vproc/iss/rv32_timing_config.h),
// the same as CPU=iss in the eduSOC bench. Here there is no SoC around it:
//   IMEM  the ISS's own memory, 2 MB from 0: the image goes in at 0
//   DMEM  1 MB at 0x1000_0000
//   CSR   the console's TX register prints to stdout, and is never busy;
//         every other register reads 0
// It stops at the first line holding STOP (default "done"), or after
// MAX_CLOCKS (default 2,000,000,000). eduBOS5's divide takes 37 clocks,
// the ISS counts 6, as for a multiply: the one known gap of the model.
//
// It also runs lab 22 step 4's custom-0 instructions (mac4, mac4z: the
// unit of LAB_4---MacInstruction/1.gowin/src/mac_cfu.sv), in 6 clocks as
// on eduSOC. Without them a custom-0 word stops the ISS, as it halts eduBOS5.

#include <csignal>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

#include "csr.h"
#include "rv32.h"
#include "rv32_timing_config.h"

static const uint32_t DMEM_BASE  = 0x10000000u;
static const uint32_t DMEM_BYTES = 1u << 20;
static const uint32_t CSR_BASE   = 0x20000000u;
static const uint32_t UART_TX    = (uint32_t)offsetof(eduSOC_t, csr.uart.tx);

static std::vector<uint8_t> dmem(DMEM_BYTES);
static std::string          line;
static std::string          stop = "done";
static bool                 stopped;

// lab 22 step 4's unit: acc += (or =) the 4 int8 products of rs1 and rs2
class rv32_mac : public rv32 {
 public:
  explicit rv32_mac(FILE *fp) : rv32(fp) {
    primary_tbl[0x02] = {false, mac4_str, RV32I_INSTR_FMT_R, (pFunc_t)&rv32_mac::mac4};
  }

 private:
  const char mac4_str[DISASSEM_STR_SIZE] = "mac4     ";
  int32_t    acc                         = 0;

  void mac4(const p_rv32i_decode_t d) {
    const uint32_t w = state.hart[curr_hart].x[d->rs1];
    const uint32_t x = state.hart[curr_hart].x[d->rs2];
    int32_t        s = 0;
    for (int i = 0; i < 32; i += 8) {
      s += (int8_t)(w >> i) * (int8_t)(x >> i);
    }
    if (d->funct7 == 0 && d->funct3 <= 1) {
      acc = (d->funct3 == 0 ? acc : 0) + s;  // mac4, mac4z
    }
    if (d->rd) {
      state.hart[curr_hart].x[d->rd] = (uint32_t)acc;
    }
    cycle_count += 3;  // 6 in all, as eduSOC: 3 more than an add
    increment_pc();
  }
};

static int mem_cb(const uint32_t addr, uint32_t &data, const int type, const rv32i_time_t) {
  const int  acc = type & MEM_NOT_DBG_MASK;
  const int  n   = (acc == MEM_WR_ACCESS_BYTE || acc == MEM_RD_ACCESS_BYTE)     ? 1
                   : (acc == MEM_WR_ACCESS_HWORD || acc == MEM_RD_ACCESS_HWORD) ? 2
                                                                                : 4;
  const bool wr  = acc <= MEM_WR_ACCESS_WORD;
  if (addr >= DMEM_BASE && addr < DMEM_BASE + DMEM_BYTES) {
    const uint32_t a = addr - DMEM_BASE;
    if (wr) {
      for (int i = 0; i < n; i++) {
        dmem[a + i] = (uint8_t)(data >> (8 * i));
      }
    }
    else {
      data = 0;
      for (int i = 0; i < n; i++) {
        data |= (uint32_t)dmem[a + i] << (8 * i);
      }
    }
    return 0;  // the timing model counts the load or the store
  }
  if (addr >= CSR_BASE && addr < CSR_BASE + 0x10000000u) {
    if (wr && addr == UART_TX) {
      char c = (char)(data & 0xff);
      putchar(c);
      if (c == '\n') {
        stopped |= line.find(stop) != std::string::npos;
        line.clear();
      }
      else if (c != '\r') {
        line += c;
      }
    }
    else if (!wr) {
      data = 0;  // TX never busy, no RX data
    }
    return 0;
  }
  return RV32I_EXT_MEM_NOT_PROCESSED;
}

int main(int argc, char **argv) {
  if (argc < 2) {
    fprintf(stderr, "usage: iss-clocks PROG.bin [STOP] [MAX_CLOCKS]\n");
    return 2;
  }
  if (argc > 2) {
    stop = argv[2];
  }
  const uint64_t max = argc > 3 ? strtoull(argv[3], nullptr, 0) : 2000000000ull;

  rv32_mac cpu(stderr);
  cpu.register_ext_mem_callback(mem_cb);
  rv32_timing_config timing;
  timing.update_timing(&cpu, rv32_timing_config::risc_v_core_e::EDUBOS5STG3);
  if (cpu.read_binary(argv[1], 0) != 0) {
    fprintf(stderr, "iss-clocks: cannot read %s\n", argv[1]);
    return 2;
  }
  rv32i_cfg_s cfg;
  cfg.num_instr       = 10000;
  cfg.hlt_on_inst_err = true;
  while (!stopped && cpu.clk_cycles() < max) {
    const int r = cpu.run(cfg);  // SIGTRAP: num_instr more done
    if (r != 0 && r != SIGTRAP) {
      fprintf(stderr, "iss-clocks: the ISS stopped at 0x%08x\n", cpu.pc_val());
      return 1;
    }
  }
  fflush(stdout);
  fprintf(stderr, "iss-clocks: %llu clocks%s\n", (unsigned long long)cpu.clk_cycles(),
          stopped ? "" : ", no stop line");
  return stopped ? 0 : 1;
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
