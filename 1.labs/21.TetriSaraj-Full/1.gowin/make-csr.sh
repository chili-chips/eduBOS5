#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 21: the song sequencer's registers, src/song.rdl, into
# src/generated: the register file (song_csr.sv, song_csr_pkg.sv) and the
# firmware's header (song_csr.h). PeakRDL, as eduSOC's CSR
# (6.build/MakefileCSR). Run it after a change of song.rdl.

set -eu
cd "$(dirname "$0")/src"
peakrdl regblock song.rdl --top song_csr --cpuif passthrough --default-reset arst_n -o generated/
perl ../../../../6.build/csr_build/pack-structs.pl generated/song_csr.sv generated/song_csr_pkg.sv
peakrdl c-header song.rdl --top song_csr -b ltoh -o generated/song_csr.h
