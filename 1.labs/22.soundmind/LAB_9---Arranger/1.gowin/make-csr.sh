#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 9: the 16 voices' registers, src/wave9.rdl, into
# src/generated: the register file (wave9_csr.sv, wave9_csr_pkg.sv) and the
# firmware's header (wave9_csr.h). PeakRDL, as eduSOC's CSR
# (6.build/MakefileCSR). Run it after a change of wave9.rdl.

set -eu
cd "$(dirname "$0")/src"
peakrdl regblock wave9.rdl --top wave9_csr --cpuif passthrough --default-reset arst_n -o generated/
perl ../../../../../6.build/csr_build/pack-structs.pl generated/wave9_csr.sv generated/wave9_csr_pkg.sv
peakrdl c-header wave9.rdl --top wave9_csr -b ltoh -o generated/wave9_csr.h
