#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 20, part 4: the sprite engine's control registers, src/spr.rdl, into
# src/generated: the register file (spr_csr.sv, spr_csr_pkg.sv) and the
# firmware's header (spr_csr.h). PeakRDL, as eduSOC's CSR
# (6.build/MakefileCSR). Run it after a change of spr.rdl.

set -eu
cd "$(dirname "$0")/src"
peakrdl regblock spr.rdl --top spr_csr --cpuif passthrough --default-reset arst_n -o generated/
perl ../../../../../6.build/csr_build/pack-structs.pl generated/spr_csr.sv generated/spr_csr_pkg.sv
peakrdl c-header spr.rdl --top spr_csr -b ltoh -o generated/spr_csr.h
