// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// The rv32 ISS on VProc: its options (vusermain.cfg), the register dumps.
// Ported from wireguard-fpga and openPCIE (models/rv32/usercode).
//==========================================================================

#ifndef VUSERUTILS_H
#define VUSERUTILS_H

#include <cstdio>
#include <sys/time.h>

#include "VUserMain0.h"
#include "rv32.h"

extern int  parseArgs(int argcIn, char **argvIn, rv32i_cfg_s &cfg, vusermain_cfg_t &vcfg,
                      const int node);
extern void reg_dump(rv32 *pCpu, FILE *dfp, bool abi_en);
extern void csr_dump(rv32 *pCpu, FILE *dfp);
extern void post_run_actions(rv32 *pCpu, const rv32i_cfg_s &cfg, const struct timeval &tv_start);

#endif

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
