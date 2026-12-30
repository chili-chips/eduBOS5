#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, bonus 3: the MAC array's registers, src/macq.rdl, into
# src/generated: the register file (macq_csr.sv, macq_csr_pkg.sv) and the
# firmware's header (macq_csr.h: the whole page, push-and-pop 1 KB above
# R). PeakRDL, as eduSOC's CSR (6.build/MakefileCSR). Run it after a
# change of macq.rdl.

set -eu
cd "$(dirname "$0")/src"
. ../../../LAB_3---MacArray/1.gowin/mac-map.sh
MAP_DEFS+=(-D PUSHPOP_AT=$(printf 0x%x $((MAP_R_AT + 0x400))))
peakrdl regblock macq.rdl "${MAP_DEFS[@]}" --top macq_csr --cpuif passthrough --default-reset arst_n -o generated/
perl ../../../../../6.build/csr_build/pack-structs.pl generated/macq_csr.sv generated/macq_csr_pkg.sv
peakrdl c-header macq.rdl "${MAP_DEFS[@]}" --top macq_page -b ltoh -o generated/macq_csr.h
