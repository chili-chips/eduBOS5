#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 7: the MAC array's registers, src/mac7.rdl, into
# src/generated: the register file (mac7_csr.sv, mac7_csr_pkg.sv) and the
# firmware's header (mac7_csr.h). PeakRDL, as eduSOC's CSR
# (6.build/MakefileCSR). The header holds the whole page (mac7_page):
# its windows from 1.lib/nn/mac_pkg.sv (mac-map.sh); the drawn row is
# 0x100 above R (mac7_soc: address bit 8). Run it after a change of
# mac7.rdl or of mac_pkg's map.

set -eu
cd "$(dirname "$0")/src"
. ../../../LAB_3---MacArray/1.gowin/mac-map.sh
MAP_DEFS+=(-D PICK_AT=$(printf 0x%x $((MAP_R_AT + 0x100))))
peakrdl regblock mac7.rdl "${MAP_DEFS[@]}" --top mac7_csr --cpuif passthrough --default-reset arst_n -o generated/
perl ../../../../../6.build/csr_build/pack-structs.pl generated/mac7_csr.sv generated/mac7_csr_pkg.sv
peakrdl c-header mac7.rdl "${MAP_DEFS[@]}" --top mac7_page -b ltoh -o generated/mac7_csr.h
