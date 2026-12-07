// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The rv32 ISS on VProc: its options, read from vusermain.cfg (the line
// that starts "vusermain0"), and the register dumps at the end. Ported from
// wireguard-fpga and openPCIE (models/rv32/usercode); the cache and UART
// options are left out.
//==========================================================================

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <unistd.h>

#include "vuserutils.h"

static const int strbufsize = 1024;
static char      argstr[strbufsize];

// ---------------------------------------------
// The options
// ---------------------------------------------

int parseArgs(int argcIn, char **argvIn, rv32i_cfg_s &cfg, vusermain_cfg_t &vcfg, const int node) {
  int         error = 0;
  int         c;
  int         argc = 0;
  char       *argvBuf[MAXARGS];
  char      **argv = argvBuf;
  char        name[16];
  std::string core;

  if (argcIn > 1) {
    argc = argcIn;
    argv = argvIn;
  } else {
    FILE *fp = fopen(CFGFILENAME, "r");
    if (fp == NULL) {
      fprintf(stderr, "parseArgs: no %s\n", CFGFILENAME);
      return 1;
    }
    snprintf(name, sizeof(name), "vusermain%d", node);
    while (fgets(argstr, strbufsize, fp) != NULL) {
      char *w = strtok(argstr, " \t\r\n");
      if (w != NULL && strcmp(w, name) == 0) {
        argvBuf[argc++] = w;
        break;
      }
    }
    fclose(fp);
    if (argc == 0) {
      fprintf(stderr, "parseArgs: no line %s in %s\n", name, CFGFILENAME);
      return 1;
    }
    while (argc < MAXARGS - 1 && (argvBuf[argc] = strtok(NULL, " \t\r\n")) != NULL) {
      argc++;
    }
    argvBuf[argc] = NULL;
  }

  optind = 1;
  while ((c = getopt(argc, argv, "t:n:bA:rdHTeED:gp:S:Cahx:X:RcV:BL:")) != EOF) {
    switch (c) {
      case 't':
        cfg.exec_fname = strdup(optarg);
        cfg.user_fname = true;
        break;
      case 'B':
        vcfg.load_binary = true;
        break;
      case 'L':
        vcfg.bin_load_addr = strtoul(optarg, NULL, 0);
        break;
      case 'n':
        cfg.num_instr = atoi(optarg);
        break;
      case 'b':
        cfg.en_brk_on_addr = true;
        break;
      case 'A':
        cfg.brk_addr = strtoul(optarg, NULL, 0);
        break;
      case 'r':
        cfg.rt_dis = true;
        break;
      case 'd':
        cfg.dis_en = true;
        break;
      case 'H':
        cfg.hlt_on_inst_err = true;
        break;
      case 'T':
        cfg.use_external_timer = true;
        break;
      case 'e':
        cfg.hlt_on_ecall = true;
        break;
      case 'E':
        cfg.hlt_on_ebreak = true;
        break;
      case 'D':
        if ((cfg.dbg_fp = fopen(optarg, "wb")) == NULL) {
          fprintf(stderr, "parseArgs: cannot write %s\n", optarg);
          cfg.dbg_fp = stdout;
          error++;
        }
        break;
      case 'g':
        cfg.gdb_mode = true;
        break;
      case 'p':
        cfg.gdb_ip_portnum = strtoul(optarg, NULL, 0);
        break;
      case 'S':
        cfg.update_rst_vec = true;
        cfg.new_rst_vec    = strtoul(optarg, NULL, 0);
        break;
      case 'C':
        cfg.use_cycles_for_mtime = true;
        break;
      case 'a':
        cfg.abi_en = true;
        break;
      case 'x':
        vcfg.ext_access_base_addr = strtoul(optarg, NULL, 0);
        break;
      case 'X':
        vcfg.ext_access_top_addr = strtoul(optarg, NULL, 0);
        break;
      case 'R':
        cfg.dump_regs = true;
        break;
      case 'c':
        cfg.dump_csrs = true;
        break;
      case 'V':
        core = optarg;
        if (core == "DEFAULT") {
          vcfg.riscv_core = rv32_timing_config::risc_v_core_e::DEFAULT;
        } else if (core == "PICORV32") {
          vcfg.riscv_core = rv32_timing_config::risc_v_core_e::PICORV32;
        } else if (core == "EDUBOS5STG2") {
          vcfg.riscv_core = rv32_timing_config::risc_v_core_e::EDUBOS5STG2;
        } else if (core == "EDUBOS5STG3") {
          vcfg.riscv_core = rv32_timing_config::risc_v_core_e::EDUBOS5STG3;
        } else {
          fprintf(stderr, "parseArgs: no timing model %s\n", optarg);
          error++;
        }
        break;
      case 'h':
      default:
        fprintf(stderr,
                "vusermain0 [-t <program>] [-B] [-L <addr>] [-V <core>] [-x <addr>] [-X <addr>]\n"
                "           [-n <count>] [-b -A <addr>] [-d|-r] [-a] [-H] [-e] [-E] [-R] [-c]\n"
                "           [-D <file>] [-g [-p <port>]] [-S <addr>] [-C] [-T]\n"
                "  -t  the program, an ELF file (default: the IMEM image)\n"
                "  -B  -t is a raw binary; -L its load address (default 0)\n"
                "  -V  timing model: DEFAULT, PICORV32, EDUBOS5STG2, EDUBOS5STG3\n"
                "  -x, -X  loads and stores from -x to below -X are bus cycles\n"
                "  -n  stop after this many instructions (default: never)\n"
                "  -b  stop at the address -A\n"
                "  -d  disassemble; -r  disassemble while running; -a  ABI register names\n"
                "  -H  halt on an instruction the core lacks; -e on ecall; -E on ebreak\n"
                "  -R, -c  print the registers, the CSRs when the ISS stops\n"
                "  -D  debug output to this file (default the console)\n"
                "  -g  wait for gdb on port -p (default 49152)\n"
                "  -S  start address (default 0)\n"
                "  -C  mtime counts clocks (default real time); -T  external timer\n");
        error++;
        break;
    }
  }
  return error;
}

// ---------------------------------------------
// The registers and CSRs
// ---------------------------------------------

void reg_dump(rv32 *pCpu, FILE *dfp, bool abi_en) {
  fprintf(dfp, "\nRegister state:\n\n  ");
  for (int idx = 0; idx < rv32i_consts::RV32I_NUM_OF_REGISTERS; idx++) {
    const char *map_str = abi_en ? pCpu->rmap_str[idx] : pCpu->xmap_str[idx];
    size_t      slen    = strlen(map_str);
    fprintf(dfp, "%s%s = 0x%08x ", (slen == 2) ? "  " : (slen == 3) ? " " : "", map_str,
            pCpu->regi_val(idx));
    if ((idx % 4) == 3) {
      fprintf(dfp, "\n  ");
    }
  }
  fprintf(dfp, "\n");
}

void csr_dump(rv32 *pCpu, FILE *dfp) {
  fprintf(dfp, "CSR state:\n\n");
  fprintf(dfp, "  mstatus    = 0x%08x\n", pCpu->csr_val(rv32csr_consts::RV32CSR_ADDR_MSTATUS));
  fprintf(dfp, "  mepc       = 0x%08x\n", pCpu->csr_val(rv32csr_consts::RV32CSR_ADDR_MEPC));
  fprintf(dfp, "  mcause     = 0x%08x\n", pCpu->csr_val(rv32csr_consts::RV32CSR_ADDR_MCAUSE));
  fprintf(dfp, "  mtval      = 0x%08x\n", pCpu->csr_val(rv32csr_consts::RV32CSR_ADDR_MTVAL));
  fprintf(dfp, "  mcycle     = 0x%08x%08x\n", pCpu->csr_val(rv32csr_consts::RV32CSR_ADDR_MCYCLEH),
          pCpu->csr_val(rv32csr_consts::RV32CSR_ADDR_MCYCLE));
  fprintf(dfp, "  minstret   = 0x%08x%08x\n", pCpu->csr_val(rv32csr_consts::RV32CSR_ADDR_MINSTRETH),
          pCpu->csr_val(rv32csr_consts::RV32CSR_ADDR_MINSTRET));
}

// ---------------------------------------------
// When the ISS stops
// ---------------------------------------------

void post_run_actions(rv32 *pCpu, const rv32i_cfg_s &cfg, const struct timeval &tv_start) {
  struct timeval tv_stop;
  gettimeofday(&tv_stop, NULL);
  double us = (tv_stop.tv_sec - tv_start.tv_sec) * 1e6 + (tv_stop.tv_usec - tv_start.tv_usec);

  if (cfg.dump_regs) {
    reg_dump(pCpu, cfg.dbg_fp, cfg.abi_en);
  }
  if (cfg.dump_csrs) {
    csr_dump(pCpu, cfg.dbg_fp);
  }
  if (cfg.num_instr != 0 && us > 0) {
    VPrint("rv32 ISS: %.3f million instructions, %.0f a second\n", cfg.num_instr / 1e6,
           cfg.num_instr / (us / 1e6));
  }
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
