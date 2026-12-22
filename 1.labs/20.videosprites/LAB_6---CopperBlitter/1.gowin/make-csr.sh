#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 20, part 6: the control registers, src/spr6.rdl (the engine's, the
# Copper's, the blitter's), into src/generated: the register file
# (spr6_csr.sv, spr6_csr_pkg.sv) and the firmware's header (spr6_csr.h).
# PeakRDL, as eduSOC's CSR (6.build/MakefileCSR). Run it after a change of
# spr6.rdl.

set -eu
cd "$(dirname "$0")/src"
peakrdl regblock spr6.rdl --top spr6_csr --cpuif passthrough --default-reset arst_n -o generated/
perl ../../../../../6.build/csr_build/pack-structs.pl generated/spr6_csr.sv generated/spr6_csr_pkg.sv
peakrdl c-header spr6.rdl --top spr6_csr -b ltoh -o generated/spr6_csr.h
