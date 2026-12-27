#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 7: the MAC array's registers, src/mac7.rdl, into
# src/generated: the register file (mac7_csr.sv, mac7_csr_pkg.sv) and the
# firmware's header (mac7_csr.h). PeakRDL, as eduSOC's CSR
# (6.build/MakefileCSR). Run it after a change of mac7.rdl.

set -eu
cd "$(dirname "$0")/src"
peakrdl regblock mac7.rdl --top mac7_csr --cpuif passthrough --default-reset arst_n -o generated/
perl ../../../../../6.build/csr_build/pack-structs.pl generated/mac7_csr.sv generated/mac7_csr_pkg.sv
peakrdl c-header mac7.rdl --top mac7_csr -b ltoh -o generated/mac7_csr.h
