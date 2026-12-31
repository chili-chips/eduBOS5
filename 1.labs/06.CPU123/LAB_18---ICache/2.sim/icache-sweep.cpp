// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// CPU123 lab 18: the cache sweep. Every fetch of a program goes through 24
// models of the instruction cache at once: 1, 2, 4 and 8 KB; 8-, 16- and
// 32-byte lines; direct-mapped and 2-way (LRU). Each counts its misses.
//
//   icache-sweep --iss PROG.bin [STOP]   a firmware image on the ISS
//   icache-sweep --trace FILE            fetch addresses, one hex a line
//                                        (tb_soc's +ICACHE_TRACE)
//
// The ISS is lab 22's set-up (LAB_2---Libraries/iss/iss-clocks.cpp):
// wyvernSemi's rv32 with eduBOS5's 3-state clocks, the image at 0, 1 MB of
// DMEM, the console on stdout. It stops at the first console line holding
// STOP (default "done"). Every fetch counts, as if all code ran from the
// SDRAM.
//
// Out, on stdout after the program's own: one line a model,
//   sweep KB LINE WAYS FETCHES MISSES CLOCKS
// CLOCKS: the ISS's clocks without the cache (0 for a trace).

#include <csignal>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "csr.h"
#include "rv32.h"
#include "rv32_timing_config.h"

// one cache: sets of WAYS lines; 2-way replaces the one used least lately
struct cache_model {
  int                   kb, line, ways, sets;
  std::vector<uint32_t> tag;   // [set * ways + way]: the line's address, +1 (0: empty)
  std::vector<uint8_t>  old;   // 2-way: the way to replace next, per set
  uint64_t              misses = 0;

  cache_model(int k, int l, int w)
      : kb(k), line(l), ways(w), sets(k * 1024 / l / w), tag(sets * w, 0), old(sets, 0) {}

  void fetch(uint32_t addr) {
    const uint32_t ln  = addr / line;
    const uint32_t set = ln % sets;
    uint32_t      *t   = &tag[set * ways];
    for (int w = 0; w < ways; w++) {
      if (t[w] == ln + 1) {
        old[set] = (uint8_t)(1 - w);  // the other way is the older one
        return;
      }
    }
    misses++;
    const int w = (ways == 1) ? 0 : old[set];
    t[w]        = ln + 1;
    old[set]    = (uint8_t)(1 - w);
  }
};

static std::vector<cache_model> models;
static uint64_t                 fetches;

static void fetch(uint32_t addr) {
  fetches++;
  for (auto &m : models) {
    m.fetch(addr);
  }
}

static const uint32_t DMEM_BASE  = 0x10000000u;
static const uint32_t DMEM_BYTES = 1u << 20;
static const uint32_t CSR_BASE   = 0x20000000u;
static const uint32_t UART_TX    = (uint32_t)offsetof(eduSOC_t, csr.uart.tx);

static std::vector<uint8_t> dmem(DMEM_BYTES);
static std::string          con_line;
static std::string          stop = "done";
static bool                 stopped;

static int mem_cb(const uint32_t addr, uint32_t &data, const int type, const rv32i_time_t) {
  const int  acc = type & MEM_NOT_DBG_MASK;
  const int  n   = (acc == MEM_WR_ACCESS_BYTE || acc == MEM_RD_ACCESS_BYTE)     ? 1
                   : (acc == MEM_WR_ACCESS_HWORD || acc == MEM_RD_ACCESS_HWORD) ? 2
                                                                                : 4;
  const bool wr  = acc <= MEM_WR_ACCESS_WORD;
  if (acc == MEM_RD_ACCESS_INSTR) {  // a fetch: to the models, then from the ISS's memory
    fetch(addr);
    return RV32I_EXT_MEM_NOT_PROCESSED;
  }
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
    return 0;
  }
  if (addr >= CSR_BASE && addr < CSR_BASE + 0x10000000u) {
    if (wr && addr == UART_TX) {
      const char c = (char)(data & 0xff);
      putchar(c);
      if (c == '\n') {
        stopped |= con_line.find(stop) != std::string::npos;
        con_line.clear();
      }
      else if (c != '\r') {
        con_line += c;
      }
    }
    else if (!wr) {
      data = 0;  // TX never busy, no RX data
    }
    return 0;
  }
  return RV32I_EXT_MEM_NOT_PROCESSED;
}

static int run_iss(const char *bin, uint64_t &clocks) {
  rv32 cpu(stderr);
  cpu.register_ext_mem_callback(mem_cb);
  rv32_timing_config timing;
  timing.update_timing(&cpu, rv32_timing_config::risc_v_core_e::EDUBOS5STG3);
  if (cpu.read_binary(bin, 0) != 0) {
    fprintf(stderr, "icache-sweep: cannot read %s\n", bin);
    return 2;
  }
  rv32i_cfg_s cfg;
  cfg.num_instr       = 10000;
  cfg.hlt_on_inst_err = true;
  while (!stopped && cpu.clk_cycles() < 2000000000ull) {
    const int r = cpu.run(cfg);  // SIGTRAP: num_instr more done
    if (r != 0 && r != SIGTRAP) {
      fprintf(stderr, "icache-sweep: the ISS stopped at 0x%08x\n", cpu.pc_val());
      return 1;
    }
  }
  clocks = cpu.clk_cycles();
  return stopped ? 0 : 1;
}

static int run_trace(const char *file) {
  FILE *f = fopen(file, "r");
  if (f == nullptr) {
    fprintf(stderr, "icache-sweep: cannot read %s\n", file);
    return 2;
  }
  char buf[64];
  while (fgets(buf, sizeof buf, f) != nullptr) {
    fetch((uint32_t)strtoul(buf, nullptr, 16));
  }
  fclose(f);
  return 0;
}

int main(int argc, char **argv) {
  if (argc < 3 || (strcmp(argv[1], "--iss") != 0 && strcmp(argv[1], "--trace") != 0)) {
    fprintf(stderr, "usage: icache-sweep --iss PROG.bin [STOP] | --trace FILE\n");
    return 2;
  }
  for (int kb : {1, 2, 4, 8}) {
    for (int line : {8, 16, 32}) {
      for (int ways : {1, 2}) {
        models.emplace_back(kb, line, ways);
      }
    }
  }
  uint64_t clocks = 0;
  int      rc;
  if (strcmp(argv[1], "--iss") == 0) {
    if (argc > 3) {
      stop = argv[3];
    }
    rc = run_iss(argv[2], clocks);
  }
  else {
    rc = run_trace(argv[2]);
  }
  fflush(stdout);
  if (rc != 0) {
    fprintf(stderr, "icache-sweep: no end (%s)\n", argv[2]);
    return rc;
  }
  for (const auto &m : models) {
    printf("sweep %d %d %d %llu %llu %llu\n", m.kb, m.line, m.ways, (unsigned long long)fetches,
           (unsigned long long)m.misses, (unsigned long long)clocks);
  }
  return 0;
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
