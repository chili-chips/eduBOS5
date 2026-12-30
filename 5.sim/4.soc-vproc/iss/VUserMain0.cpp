// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The rv32 ISS (wyvernSemi) as eduSOC's CPU: VProc node 0 runs the ISS,
// and the ISS runs the RV32IM firmware.
//
// The program: the IMEM image, which soc_cpu.VPROC.sv copies into the
// ISS's memory (mem_model) at each release of the CPU reset; or, with -t in
// vusermain.cfg, an ELF file (or a binary, -B).
//
// Memory: loads and stores in the -x .. -X range (DMEM, CSR, video, SDRAM)
// are bus cycles in the simulation; the rest (IMEM: the code, its
// constants) is the ISS's own memory. The ISS counts its clocks with the
// eduBOS5 timing model (-V) and keeps the simulation in step: before each
// bus cycle, and every max_sync_diff clocks without one.
//
// The CPU reset (VProc interrupt bit 3): the ISS waits for its release and
// starts at address 0, as eduBOS5 does.
//
// Ported from wireguard-fpga and openPCIE (models/rv32/usercode), whose
// integration Simon Southwell (wyvernSemi) wrote: their eduBOS5 instruction
// filter, reset and bus credit; their UART model, cache model and software
// interrupt are left out (eduSOC has none of them).
//==========================================================================

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <sys/time.h>

#include "VUserMain0.h"
#include "vuserutils.h"

// ---------------------------------------------
// CONSTANTS
// ---------------------------------------------

// VProc node 0: the CPU
const int node = 0;

// the most clocks the ISS runs ahead of the simulation without a bus cycle
static const uint32_t max_sync_diff = 1000;

// Bus credit (openPCIE): the simulation clocks one bus cycle takes in
// soc_cpu.VPROC.sv, from the request to the clock VProc takes the ack. The
// timing model already counts the load or store, so they are taken off the
// following synchronisations: an access costs its timing-model clocks, as
// on eduBOS5. A slower slave (the SDRAM) makes the simulation run ahead of
// the ISS's clock count by the difference.
static const uint32_t sim_write_cycles = 2;
static const uint32_t sim_read_cycles  = 2;

// ---------------------------------------------
// LOCAL STATICS
// ---------------------------------------------

// the CPU reset, VProc interrupt bit 3: asserted until the first interrupt
// callback says otherwise
static volatile bool in_reset   = true;
static volatile bool reset_seen = false;  // a reset came, even one shorter than a wait
static uint32_t      extirq     = 0;

static rv32           *pCpu;
static vusermain_cfg_t vcfg;
static struct timeval  tv_start;

// eduBOS5 as soc_cpu.EDUBOS5.sv builds it: RV32IM with the Zicntr counter reads.
// The ISS decodes every extension it was built with, so a fetched word the
// core lacks becomes an illegal instruction (an ISS halt with -H) instead
// of code eduBOS5 cannot run (openPCIE's filter).
static bool edubos5_core = false;

// ---------------------------------------------
// The eduBOS5 fetch filter
// ---------------------------------------------

// RV32IM, FENCE, ECALL, EBREAK, and the counter reads: csrrs/csrrc rd,
// cycle|time|instret[h], x0 (or csrrsi/csrrci with uimm 0)
static bool is_edubos5(const uint32_t insn) {
  const uint32_t opcode = insn & 0x7f;
  const uint32_t funct3 = (insn >> 12) & 0x7;
  const uint32_t funct7 = insn >> 25;

  switch (opcode) {
    case 0x37:
    case 0x17:
    case 0x6f: return true;                                       // LUI, AUIPC, JAL
    case 0x67: return funct3 == 0;                                // JALR
    case 0x63: return funct3 != 2 && funct3 != 3;                 // branches
    case 0x03: return funct3 <= 2 || funct3 == 4 || funct3 == 5;  // LB LH LW LBU LHU
    case 0x23: return funct3 <= 2;                                // SB SH SW
    case 0x13:
      return funct3 == 1   ? funct7 == 0x00                    // SLLI
             : funct3 == 5 ? funct7 == 0x00 || funct7 == 0x20  // SRLI, SRAI
                           : true;                             // ADDI .. ANDI
    case 0x33:
      return funct7 == 0x00 ||                                  // ADD .. AND
             funct7 == 0x01 ||                                  // MUL .. REMU
             (funct7 == 0x20 && (funct3 == 0 || funct3 == 5));  // SUB, SRA
    case 0x0f: return funct3 == 0;                              // FENCE
    case 0x73:
      return insn == 0x00000073 || insn == 0x00100073 ||  // ECALL, EBREAK
             ((funct3 & 2) && ((insn >> 15) & 0x1f) == 0 && ((insn >> 20) & 0xf7c) == 0xc00 &&
              ((insn >> 20) & 3) != 3);  // 0xC00-2, 0xC80-2
    default: return false;               // incl. compressed
  }
}

// the fetched word, or 0 (an illegal instruction) when eduBOS5 lacks it
static uint32_t core_fetch_filter(const uint32_t addr, const uint32_t insn) {
  static int reported = 0;

  if (!edubos5_core || is_edubos5(insn)) {
    return insn;
  }
  if (reported++ < 4) {
    VPrint("rv32 ISS: 0x%08x at 0x%08x is not an eduBOS5 instruction: illegal\n", insn, addr);
  }
  return 0x00000000;
}

// ---------------------------------------------
// The ISS's memory callback: every fetch, load and store
// ---------------------------------------------

int ext_mem_access(const uint32_t addr, uint32_t &data, const int type, const rv32i_time_t time) {
  // no wait states: the timing model counts the fetch and the load
  const int       wait_cycles = 0;
  int             processed   = RV32I_EXT_MEM_NOT_PROCESSED;
  static uint64_t last_cycles = 0;
  static uint64_t sim_ahead   = 0;  // bus clocks not yet taken off
  const int       acc         = type & MEM_NOT_DBG_MASK;
  (void)time;

  // the CPU reset while running (seen at the latest synchronisation): wait
  // for its release, then start again at address 0
  auto restart = [&]() {
    while (in_reset) {
      VTick(1, node);
    }
    reset_seen = false;
    pCpu->reset_cpu();
    last_cycles = pCpu->clk_cycles();
    sim_ahead   = 0;
    data        = core_fetch_filter(pCpu->pc_val(), read_instr(pCpu->pc_val(), false));
    return wait_cycles;
  };
  if (acc == MEM_RD_ACCESS_INSTR && reset_seen) {
    return restart();
  }

  const bool access_sim = addr >= vcfg.ext_access_base_addr && addr < vcfg.ext_access_top_addr;

  // Keep the simulation in step with the ISS's clocks: advance it by the
  // clocks since the last time, less the bus clocks it already spent
  const uint64_t curr_cycles = pCpu->clk_cycles();
  const uint64_t cycle_diff  = curr_cycles - last_cycles;

  auto sync = [&]() {
    if (cycle_diff > sim_ahead) {
      VTick((uint32_t)(cycle_diff - sim_ahead), node);
      sim_ahead = 0;
    }
    else {
      sim_ahead -= cycle_diff;
    }
    last_cycles = curr_cycles;
  };

  if (!access_sim) {
    if (acc == MEM_RD_ACCESS_INSTR && cycle_diff >= max_sync_diff) {
      sync();
    }
  }
  else {
    sync();
    sim_ahead += (acc <= MEM_WR_ACCESS_INSTR) ? sim_write_cycles : sim_read_cycles;
  }

  // a reset that came while the simulation caught up: no access in it
  if (reset_seen && !(type & MEM_DBG_MASK)) {
    if (acc == MEM_RD_ACCESS_INSTR) {
      return restart();
    }
    data = 0;
    return wait_cycles;
  }

  // eduBOS5 drops stores to IMEM (soc_cpu.EDUBOS5.sv): so does the ISS
  if (acc <= MEM_WR_ACCESS_WORD && !(type & MEM_DBG_MASK) && addr < vcfg.ext_access_base_addr) {
    static int reported = 0;
    if (reported++ < 4) {
      VPrint("rv32 ISS: a store to 0x%08x (IMEM), dropped as eduBOS5 does\n", addr);
    }
    return wait_cycles;
  }

  switch (acc) {
    case MEM_RD_ACCESS_BYTE:
      data      = read_byte(addr, access_sim);
      processed = wait_cycles;
      break;
    case MEM_RD_ACCESS_HWORD:
      data      = read_hword(addr, access_sim);
      processed = wait_cycles;
      break;
    case MEM_RD_ACCESS_WORD:
      data      = read_word(addr, access_sim);
      processed = wait_cycles;
      break;
    case MEM_RD_ACCESS_INSTR:
      data = read_instr(addr, access_sim);
      if (!(type & MEM_DBG_MASK)) {
        data = core_fetch_filter(addr, data);
      }
      processed = wait_cycles;
      break;
    case MEM_WR_ACCESS_BYTE:
      write_byte(addr, data, access_sim);
      processed = wait_cycles;
      break;
    case MEM_WR_ACCESS_HWORD:
      write_hword(addr, data, access_sim);
      processed = wait_cycles;
      break;
    case MEM_WR_ACCESS_WORD:
      write_word(addr, data, access_sim);
      processed = wait_cycles;
      break;
    case MEM_WR_ACCESS_INSTR:  // loading the program: always the ISS's memory
      write_word(addr, data, false);
      processed = 0;
      break;
    default: break;
  }
  return processed;
}

// ---------------------------------------------
// VProc's interrupt callback: the CPU reset, and interrupts (none yet)
// ---------------------------------------------

// It runs only while the ISS waits in a VProc call, so it may change shared
// state, but must not call VProc itself.
static int vproc_irq_callback(int val) {
  extirq   = val & 0x7;
  in_reset = (val >> 3) & 1;
  reset_seen |= in_reset;
  return 0;
}

// the ISS asks for its interrupts each instruction; the next ask: a clock on
static uint32_t iss_int_callback(const rv32i_time_t time, rv32i_time_t *wakeup_time) {
  *wakeup_time = time + 1;
  return extirq;
}

// ---------------------------------------------
// A raw binary into the ISS's memory
// ---------------------------------------------

static int read_binary(const char *fname, uint32_t load_addr) {
  FILE *fp = fopen(fname, "rb");
  if (fp == NULL) {
    fprintf(stderr, "*** read_binary(): unable to open %s\n", fname);
    return 1;
  }
  uint8_t buf[4];
  size_t  n;
  bool    fault;
  for (uint32_t a = load_addr; (n = fread(buf, 1, 4, fp)) > 0; a += 4) {
    uint32_t w = 0;
    for (size_t i = 0; i < n; i++) {
      w |= (uint32_t)buf[i] << (8 * i);
    }
    pCpu->write_mem(a, w, MEM_WR_ACCESS_INSTR, fault);
  }
  fclose(fp);
  return 0;
}

// =============================================
// VProc node 0
// =============================================

extern "C" void VUserMain0() {
  rv32i_cfg_s cfg;
  int         error = 0;

  // before the first tick, so that no reset edge is missed
  VRegIrq(vproc_irq_callback, node);
  VTick(20, node);

  if (parseArgs(0, NULL, cfg, vcfg, node)) {
    VPrint("rv32 ISS: error in %s, not run\n", CFGFILENAME);
  }
  else {
    pCpu = new rv32(cfg.dbg_fp);
    pCpu->register_ext_mem_callback(ext_mem_access);
    pCpu->register_int_callback(iss_int_callback);
    rv32_timing_config timing;
    timing.update_timing(pCpu, vcfg.riscv_core);
    edubos5_core = vcfg.riscv_core == rv32_timing_config::risc_v_core_e::EDUBOS5STG2 ||
                   vcfg.riscv_core == rv32_timing_config::risc_v_core_e::EDUBOS5STG3;

    // the program: a file (-t), or the IMEM image (soc_cpu.VPROC.sv)
    if (cfg.user_fname) {
      error = vcfg.load_binary ? read_binary(cfg.exec_fname, vcfg.bin_load_addr)
                               : pCpu->read_elf(cfg.exec_fname);
    }
    VPrint("rv32 ISS: eduBOS5 timing %s, bus cycles 0x%08x-0x%08x, program %s\n",
           edubos5_core ? "on" : "off", vcfg.ext_access_base_addr, vcfg.ext_access_top_addr - 1,
           cfg.user_fname ? cfg.exec_fname : "IMEM");

    if (!error) {
      if (cfg.gdb_mode) {
        // gdb: its own commands run the program; halt on ebreak
        cfg.hlt_on_ebreak = true;
        if (rv32gdb_process_gdb(pCpu, cfg.gdb_ip_portnum, cfg)) {
          fprintf(stderr, "*** rv32 ISS: no gdb connection\n");
        }
      }
      else {
        // start at the reset's release, as eduBOS5 does
        while (in_reset) {
          VTick(1, node);
        }
        reset_seen = false;
        pCpu->reset_cpu();
        gettimeofday(&tv_start, NULL);
        pCpu->run(cfg);
        VPrint("rv32 ISS: stopped at 0x%08x\n", pCpu->pc_val());
      }
    }
    post_run_actions(pCpu, cfg, tv_start);
    if (cfg.dbg_fp != stdout) {
      fclose(cfg.dbg_fp);
    }
    delete pCpu;
  }

  // a stopped CPU: the simulation goes on
  for (;;) {
    VTick(0x10000000, node);
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
