#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, step 9: the 32 voices' registers, 2.rtl/1.lib/audio/wave.rdl
# with VOICES=32, into src/generated: the register file (wave_csr.sv,
# wave_csr_pkg.sv) and the firmware's header (wave_csr.h). PeakRDL, as
# eduSOC's CSR (6.build/MakefileCSR). Run it after a change of wave.rdl.

set -eu
cd "$(dirname "$0")/src"
RDL=../../../../../2.rtl/1.lib/audio/wave.rdl
V=(-D VOICES=32 -D VOICE_BITS=5)
peakrdl regblock $RDL "${V[@]}" --top wave_csr --cpuif passthrough --default-reset arst_n -o generated/
perl ../../../../../6.build/csr_build/pack-structs.pl generated/wave_csr.sv generated/wave_csr_pkg.sv
peakrdl c-header $RDL "${V[@]}" --top wave_csr -b ltoh -o generated/wave_csr.h
