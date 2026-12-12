# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduBOS5 simulation, formal and lint entry points (README.md, Simulation):
#
#   make power-up | muldiv | halt   one core bench (1.core/run-*.sh)
#   make sims                       all three
#   make soc                        the eduSOC bench (2.soc-rtl/run-soc.sh)
#   make soc-native | soc-iss       the same, VProc as the CPU (4.soc-vproc):
#                                   the firmware for the PC, or on the rv32 ISS
#   make soc-video                  HDMI, the video program: the screen to
#                                   PNG files (FRAMES, default 2)
#   make soc-fcapz                  FCAPZ=1: the bench as the debugger at the
#                                   JTAG pins (fCAPZ's ELA and EIO)
#   make soc-tetris                 the TetriSaraj game: a short scripted game,
#                                   LCD and HDMI, two frames of each to PNG files
#   make soc-clocks                 synth_clocks: the synth of lab 08, block by
#                                   block, in CPU clocks a sample (~12 min)
#   make soc-sound                  the melody program: the speaker to a .wav
#                                   file, its notes checked (MELODY_MS, default 700)
#   make songs                      TetriSaraj's songs to .wav files, on the PC
#                                   (0.models/song_wav.c), into lab 08's folder
#   make sanity                     after every change, about 50 minutes
#   make regression                 before a push, a few hours
#   make waves                      the halt bench with its RVFI view (JanusHDL),
#                                   and a WaveCrux session for it, in 5.wavecrux/
#   make rtc-waves                  the RTC bench with its view (JanusHDL), and
#                                   a WaveCrux session for it, in 5.wavecrux/
#   make clean                      removes work/ and the waveform
#
# Variables, passed on to the scripts when set:
#   SEED   1 to 2147483647, or off: the random stimulus, and in Verilator the
#          random start values of the registers; default a random one, printed
#   SIMS   the simulators: janushdl (the primary), icarus, verilator (the
#          backup); default: each bench's own, JanusHDL (and Icarus in the
#          core and RTC benches); the eduSOC bench: Verilator (JanusHDL takes
#          about 100 times as long there)
#   RISCV_FORMAL  a riscv-formal clone, for make regression
#   APPS   the programs of make soc*: "main rtc ..." (default: all but fcapz and tetris)

SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c
export SEED SIMS RISCV_FORMAL APPS

.PHONY: power-up muldiv halt sims soc soc-native soc-iss soc-video soc-tetris soc-clocks soc-sound soc-fcapz songs \
	sanity regression waves rtc-waves clean

power-up:
	bash 1.core/run-power-up.sh

muldiv:
	bash 1.core/run-muldiv.sh

halt:
	bash 1.core/run-halt.sh

sims: power-up muldiv halt

soc:
	bash 2.soc-rtl/run-soc.sh

soc-native:
	CPU=native bash 2.soc-rtl/run-soc.sh

soc-iss:
	CPU=iss bash 2.soc-rtl/run-soc.sh

FRAMES ?= 2
soc-video:
	APPS=video PNG=$(FRAMES) bash 2.soc-rtl/run-soc.sh

soc-tetris:
	APPS=tetris PNG=2 bash 2.soc-rtl/run-soc.sh

soc-clocks:
	APPS=synth_clocks bash 2.soc-rtl/run-soc.sh

soc-fcapz:
	APPS=fcapz bash 2.soc-rtl/run-soc.sh

songs:
	mkdir -p work
	cc -O2 -std=c11 -Wall -Wextra -Werror -I../4.sw/examples \
	  -o work/song_wav 0.models/song_wav.c
	work/song_wav ../1.labs/08.TetriSaraj-Bare

MELODY_MS ?= 700
soc-sound:
	APPS=melody WAV=1 MELODY_MS=$(MELODY_MS) bash 2.soc-rtl/run-soc.sh

sanity:
	bash run-sanity.sh

regression:
	bash run-regression.sh

# The halt bench, 2 programs, the 2-stage core, with WAVES=1, in JanusHDL: the
# reference core's RVFI (5.wavecrux/soc_cpu_view.sv) to an FST, then a
# WaveCrux session bound to it. Open 5.wavecrux/tb_halt.RISCV-ISA.wavecrux in
# WaveCrux.
CORE = ../../2.rtl/2.eduBOS5
WAVES_DIR = 5.wavecrux
JHDL ?= jhdl
JHDL_FLAGS := $(shell . ./jhdl-flags.sh && echo "$${JHDL_FLAGS[@]}")
SEED1 = $(if $(filter-out off,$(SEED)),$(SEED),1)
waves:
	mkdir -p work/waves
	cd $(WAVES_DIR) && $(JHDL) --top tb_halt --timescale 1ns/10ps $(JHDL_FLAGS) --seed $(SEED1) \
	  +define+RISCV_FORMAL -gN_PROG=2 -gWAVES=1 \
	  $(CORE)/edubos5_pkg.sv $(CORE)/edubos5_rf.sv $(CORE)/edubos5_alu.sv $(CORE)/edubos5.sv \
	  soc_cpu_view.sv ../1.core/tb_halt.sv > ../work/waves/sim.log 2>&1
	grep -E '^(PASS|FAIL)' work/waves/sim.log
	python3 $(WAVES_DIR)/wavecrux-session.py tb_halt.g_waves.cpu_view \
	  $(WAVES_DIR)/tb_halt.fst $(WAVES_DIR)/tb_halt.RISCV-ISA.wavecrux

# The RTC bench (3.blocks/tb_rtc.sv) with WAVES=1 and 6 random loads, in
# JanusHDL: its view (5.wavecrux/rtc_view.sv) to an FST, then a WaveCrux
# session bound to it. Open 5.wavecrux/tb_rtc.RTC.wavecrux in WaveCrux (lab 1)
RTC_RTL = $(shell cd .. && . 6.build/hw_build.lint/sources.sh && \
  for f in $$(edusoc_pkg_rtl 2.rtl) $$(csr_pkg_rtl 2.rtl) 2.rtl/1.lib/rtc.sv; do echo ../../$$f; done)
rtc-waves:
	mkdir -p work/rtc-waves
	cd $(WAVES_DIR) && $(JHDL) --top tb_rtc --timescale 1ns/10ps $(JHDL_FLAGS) --seed 1 \
	  -gWAVES=1 -gN_RAND=6 +SEED=1 $(RTC_RTL) rtc_view.sv ../3.blocks/tb_rtc.sv \
	  > ../work/rtc-waves/sim.log 2>&1
	grep -E '^PASS' work/rtc-waves/sim.log
	python3 $(WAVES_DIR)/wavecrux-session-rtc.py tb_rtc.g_waves.rtc_view \
	  $(WAVES_DIR)/tb_rtc.fst $(WAVES_DIR)/tb_rtc.RTC.wavecrux

clean:
	rm -rf work $(WAVES_DIR)/tb_halt.fst $(WAVES_DIR)/tb_rtc.fst
