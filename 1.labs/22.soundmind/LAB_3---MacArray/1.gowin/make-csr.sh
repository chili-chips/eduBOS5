#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 3: the MAC array's registers, src/mac.rdl, into
# src/generated: the register file (mac_csr.sv, mac_csr_pkg.sv) and the
# firmware's header (mac_csr.h). PeakRDL, as eduSOC's CSR
# (6.build/MakefileCSR). Run it after a change of mac.rdl.

set -eu
cd "$(dirname "$0")/src"
peakrdl regblock mac.rdl --top mac_csr --cpuif passthrough --default-reset arst_n -o generated/
perl ../../../../../6.build/csr_build/pack-structs.pl generated/mac_csr.sv generated/mac_csr_pkg.sv
peakrdl c-header mac.rdl --top mac_csr -b ltoh -o generated/mac_csr.h
