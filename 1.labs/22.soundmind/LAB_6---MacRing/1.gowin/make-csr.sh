#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 6: the MAC array's registers, src/mac6.rdl, into
# src/generated: the register file (mac6_csr.sv, mac6_csr_pkg.sv) and the
# firmware's header (mac6_csr.h). PeakRDL, as eduSOC's CSR
# (6.build/MakefileCSR). Run it after a change of mac6.rdl.

set -eu
cd "$(dirname "$0")/src"
peakrdl regblock mac6.rdl --top mac6_csr --cpuif passthrough --default-reset arst_n -o generated/
perl ../../../../../6.build/csr_build/pack-structs.pl generated/mac6_csr.sv generated/mac6_csr_pkg.sv
peakrdl c-header mac6.rdl --top mac6_csr -b ltoh -o generated/mac6_csr.h
