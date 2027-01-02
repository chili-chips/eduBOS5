# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduBOS5 simulation, formal and lint entry points (README.md, Simulation):
#
#   make power-up | muldiv | halt | rtos | rvc   one core bench (1.core/run-*.sh)
#   make sims                       all five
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
#   make soc-beeps                  beeps, the hardware synth of lab 15: the same
#                                   (BEEPS_MS, default 1000)
#   make soc-sid                    sid, the synth with lab 16's filter: the same
#                                   (SID_MS, default 2900: the tune's first
#                                   line, all 11 notes, ~21 min)
#   make soc-organ                  organ, lab 17's partials: drawbars and a bell
#                                   to a .wav file (ORGAN_MS, default 3000)
#   make songs                      TetriSaraj's songs to .wav files, on the PC
#                                   (0.models/song_wav.c), into lab 08's folder
#   make sanity                     after every change, about 50 minutes
#   make regression                 before a push, a few hours
#   make waves                      the halt bench with its RVFI view (JanusHDL),
#                                   and a WaveCrux session for it, in 5.wavecrux/
#   make mtimer                     the machine timer bench (3.blocks/run-mtimer.sh)
#   make soc-ram                    the DMEM bench (3.blocks/run-soc-ram.sh)
#   make csr-reads                  the CSR read bench (3.blocks/run-csr-reads.sh)
#   make illegal-store              the illegal store bench (3.blocks/run-illegal-store.sh)
#   make rtc-waves                  the RTC bench with its view (JanusHDL), and
#                                   a WaveCrux session for it, in lab 1's 2.sim/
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
#   APPS   the programs of make soc*: "main rtc ..." (default: all but fcapz,
#          tetris, tetris_rtos and synth_clocks)

SHELL := /bin/bash
.SHELLFLAGS := -o pipefail -c
export SEED SIMS RISCV_FORMAL APPS

.PHONY: power-up muldiv halt rtos rvc sims soc soc-native soc-iss soc-video soc-tetris soc-clocks soc-sound soc-beeps soc-sid soc-organ soc-fcapz songs \
	mtimer soc-ram csr-reads illegal-store sanity regression waves rtc-waves clean

power-up:
	bash 1.core/run-power-up.sh

muldiv:
	bash 1.core/run-muldiv.sh

halt:
	bash 1.core/run-halt.sh

rtos:
	bash 1.core/run-rtos.sh

rvc:
	bash 1.core/run-rvc.sh

sims: power-up muldiv halt rtos rvc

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

mtimer:
	bash 3.blocks/run-mtimer.sh

soc-ram:
	bash 3.blocks/run-soc-ram.sh

csr-reads:
	bash 3.blocks/run-csr-reads.sh

illegal-store:
	bash 3.blocks/run-illegal-store.sh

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

soc-beeps:
	APPS=beeps WAV=1 MELODY_MS=$(or $(BEEPS_MS),1000) bash 2.soc-rtl/run-soc.sh

soc-sid:
	APPS=sid WAV=1 MELODY_MS=$(or $(SID_MS),2900) bash 2.soc-rtl/run-soc.sh

soc-organ:
	APPS=organ WAV=1 MELODY_MS=$(or $(ORGAN_MS),3000) bash 2.soc-rtl/run-soc.sh

sanity:
	bash run-sanity.sh

regression:
	bash run-regression.sh

# The halt bench, 2 programs, the 2-state core, with WAVES=1, in JanusHDL: the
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

# The RTC bench with WAVES=1, as lab 1 runs it (JanusHDL): its view
# (5.wavecrux/rtc_view.sv) to an FST, then a WaveCrux session bound to it.
# Open 1.labs/01.poor-student-RTC/2.sim/tb_rtc.wavecrux in WaveCrux
rtc-waves:
	SEED=$(SEED1) SIMS=janushdl WAVES=1 bash ../1.labs/01.poor-student-RTC/2.sim/run-sim.sh

clean:
	rm -rf work $(WAVES_DIR)/tb_halt.fst
