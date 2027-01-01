#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lint of our RTL (LINT_TOPS and own_rtl in sources.sh): eduBOS5 in each
# configuration a user can build, eduSOC in both its tops (eduSOC_top,
# eduSOC_fcapz_top) and the labs. The phases, their rules, the waivers and
# the exit status are qa-kit's (qa-kit/lint/lint-lib.sh, the same engine in
# every repo); this file is eduBOS5's configuration of it.
#
# usage:  bash run-lint.sh [phase ...]    default: all phases
#         VIEW=sim bash run-lint.sh        lint the simulation view: RVFI
#                                          (RISCV_FORMAL) and the SVA checks
#                                          (EDUBOS5_CHECK) compiled in;
#                                          default chip: SYNTHESIS
#         LINT_TOPS="top[@P=V,...] ..." bash run-lint.sh
#                                          the tops (and parameters) to
#                                          elaborate (default: sources.sh)
# Phases: tags verilator yosys reset init ram iob strobe checkrtl slang
# verible. No Vivado phases (cdc, check-timing, methodology): eduSOC is a
# Gowin design. Tools and options: qa-kit/lint/lint-lib.sh.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
. "$HERE/sources.sh"
. "${QA_KIT:-$REPO/qa-kit}/lint/lint-lib.sh"

LINT_DEFINES_sim="RISCV_FORMAL EDUBOS5_CHECK"
# third-party RTL kept as-is: the case and timescale rules skip it
LINT_THIRD_PARTY='csr_build/|fpgacapZero/|femtorv/|opl3_fpga/'
# FemtoRV (2.rtl/1.lib/femtorv, third-party, unmodified) uses signals above
# their declarations (IEEE 1800-2023 6.5): Verilator waives its file, slang
# takes it with --allow-use-before-declare for the tops that read it
LINT_VLT='lint_off -rule USEBEFOREDECL -file "*/1.lib/femtorv/*"'
sl_compat() {
  case " $(top_sv "$1") " in *" 2.rtl/1.lib/femtorv/"*) echo "--allow-use-before-declare" ;; esac
}

# the work copy: 2.rtl, the labs' tops and blocks, eduSOC's generated files
lint_copy() {
  rm -rf "$W/2.rtl" "$W/bb.sv" "$W"/reset*.json "$W"/init*.json "$W"/ram*.json || return 1
  cp -r "$REPO/2.rtl" "$W/" || { echo "run-lint.sh: cannot copy the RTL sources" >&2; return 1; }
  # the HDMI labs: their tops (their core is in 2.rtl/1.lib/video/hdmi)
  rm -rf "$W/1.labs" || return 1
  mkdir -p "$W/1.labs/02.HDMI123" &&
    for d in "$REPO"/1.labs/02.HDMI123/LAB_*/; do
      mkdir -p "$W/1.labs/02.HDMI123/$(basename "$d")/1.gowin" &&
        cp -r "$d/1.gowin/src" "$W/1.labs/02.HDMI123/$(basename "$d")/1.gowin/" || return 1
    done || { echo "run-lint.sh: cannot copy the HDMI labs" >&2; return 1; }
  # lab 3, the fake frame buffer: its IP core and its top
  mkdir -p "$W/1.labs/03.fake-frame-buffer/1.gowin" &&
    cp -r "$REPO/1.labs/03.fake-frame-buffer/0.ffb-core" "$W/1.labs/03.fake-frame-buffer/" &&
    cp -r "$REPO/1.labs/03.fake-frame-buffer/1.gowin/src" "$W/1.labs/03.fake-frame-buffer/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 3 (fake frame buffer)" >&2; return 1; }
  # lab 20, videosprites: the parts' tops and blocks (they use lab 3's, above);
  # a part with no RTL of its own (5: a program on part 4's) has no src
  for d in "$REPO"/1.labs/20.videosprites/LAB_[1-9]---*/; do
    [ -d "$d/1.gowin/src" ] || continue
    mkdir -p "$W/1.labs/20.videosprites/$(basename "$d")/1.gowin" &&
      cp -r "$d/1.gowin/src" "$W/1.labs/20.videosprites/$(basename "$d")/1.gowin/" || return 1
  done || { echo "run-lint.sh: cannot copy lab 20 (videosprites)" >&2; return 1; }
  # the GPIO labs: the blinkers (0 to 2), LED patterns and buttons (3): their
  # tops and blocks
  for G in "$REPO"/1.labs/00.GPIO-LED-PushButton/LAB_[0-3]---*/; do
    G=${G#"$REPO"/}
    mkdir -p "$W/$G/1.gowin" && cp -r "$REPO/$G/1.gowin/src" "$W/$G/1.gowin/" ||
      { echo "run-lint.sh: cannot copy $G" >&2; return 1; }
  done
  # lab 4, the wall clock: its top, blocks and pieces ROM (INC_DIRS)
  mkdir -p "$W/1.labs/04.wall-clock/1.gowin" &&
    cp -r "$REPO/1.labs/04.wall-clock/1.gowin/src" "$W/1.labs/04.wall-clock/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 4 (wall clock)" >&2; return 1; }
  # lab 7, UART: its top and blocks
  mkdir -p "$W/1.labs/07.UART/1.gowin" &&
    cp -r "$REPO/1.labs/07.UART/1.gowin/src" "$W/1.labs/07.UART/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 7 (UART)" >&2; return 1; }
  # lab 10, SPI master: its top and blocks (it uses lab 7's uart_tx)
  mkdir -p "$W/1.labs/10.SPI_master/1.gowin" &&
    cp -r "$REPO/1.labs/10.SPI_master/1.gowin/src" "$W/1.labs/10.SPI_master/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 10 (SPI master)" >&2; return 1; }
  # lab 11, I2C master: its top and blocks (it uses lab 7's uart_tx)
  mkdir -p "$W/1.labs/11.I2C_master/1.gowin" &&
    cp -r "$REPO/1.labs/11.I2C_master/1.gowin/src" "$W/1.labs/11.I2C_master/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 11 (I2C master)" >&2; return 1; }
  # lab 12, SDRAM: its top and blocks (it uses lab 7's uart_tx)
  mkdir -p "$W/1.labs/12.SDRAM/1.gowin" &&
    cp -r "$REPO/1.labs/12.SDRAM/1.gowin/src" "$W/1.labs/12.SDRAM/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 12 (SDRAM)" >&2; return 1; }
  # lab 13, solid storage: each part's top and blocks, and the text_printer
  # they share (0.common; both use lab 7's uart_tx)
  mkdir -p "$W/1.labs/13.solid-storage" &&
    cp -r "$REPO/1.labs/13.solid-storage/0.common" "$W/1.labs/13.solid-storage/" ||
    { echo "run-lint.sh: cannot copy lab 13 (solid storage)" >&2; return 1; }
  for d in "$REPO"/1.labs/13.solid-storage/LAB_[12]---*/; do
    mkdir -p "$W/1.labs/13.solid-storage/$(basename "$d")/1.gowin" &&
      cp -r "$d/1.gowin/src" "$W/1.labs/13.solid-storage/$(basename "$d")/1.gowin/" ||
      { echo "run-lint.sh: cannot copy lab 13 ($d)" >&2; return 1; }
  done
  # lab 14, I2S master: its top and blocks
  mkdir -p "$W/1.labs/14.I2S_master/1.gowin" &&
    cp -r "$REPO/1.labs/14.I2S_master/1.gowin/src" "$W/1.labs/14.I2S_master/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 14 (I2S master)" >&2; return 1; }
  # lab 15, soundbeeps: its top, package and tune player
  mkdir -p "$W/1.labs/15.soundbeeps/1.gowin" &&
    cp -r "$REPO/1.labs/15.soundbeeps/1.gowin/src" "$W/1.labs/15.soundbeeps/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 15 (soundbeeps)" >&2; return 1; }
  # lab 16, soundmath-minus: its top, package and player
  mkdir -p "$W/1.labs/16.soundmath-minus/1.gowin" &&
    cp -r "$REPO/1.labs/16.soundmath-minus/1.gowin/src" "$W/1.labs/16.soundmath-minus/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 16 (soundmath-minus)" >&2; return 1; }
  # lab 17, soundmath-plus: its top, package and player
  mkdir -p "$W/1.labs/17.soundmath-plus/1.gowin" &&
    cp -r "$REPO/1.labs/17.soundmath-plus/1.gowin/src" "$W/1.labs/17.soundmath-plus/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 17 (soundmath-plus)" >&2; return 1; }
  # lab 18, soundsprites: its top, package, recordings, memories and player
  mkdir -p "$W/1.labs/18.soundsprites/1.gowin" &&
    cp -r "$REPO/1.labs/18.soundsprites/1.gowin/src" "$W/1.labs/18.soundsprites/1.gowin/" &&
    for d in "$REPO"/1.labs/18.soundsprites/LAB_[3-5]---*/; do
      p=$W/1.labs/18.soundsprites/$(basename "$d")/1.gowin
      mkdir -p "$p" && cp -r "$d/1.gowin/src" "$p/" && { cp "$d"/1.gowin/*.gprj "$p/" 2> /dev/null || true; } || return 1
    done ||
    { echo "run-lint.sh: cannot copy lab 18 (soundsprites)" >&2; return 1; }
  # lab 19, OPL3: upstream opl3_fpga, our blocks and tables (0.common), and
  # parts 2 to 7 and 11: their Gowin projects (the file lists), RTL and
  # constraints (part 11's chip and the tables: 2.rtl/1.lib/audio/opl3.CHILI);
  # part 8 (eduSOC): its RTL; part 10: its RTL and constraints
  O=1.labs/19.soundblaster
  mkdir -p "$W/$O/0.common/opl3" &&
    cp -r "$REPO/$O/opl3_fpga" "$W/$O/" &&
    cp "$REPO/$O"/0.common/*.sv "$REPO/$O"/0.common/*.vh "$W/$O/0.common/" &&
    cp "$REPO/$O"/0.common/opl3/*.sv "$W/$O/0.common/opl3/" &&
    for d in "$REPO/$O"/LAB_[2-7]---*/ "$REPO/$O"/LAB_11---*/; do
      mkdir -p "$W/$O/$(basename "$d")/1.gowin" &&
        cp -r "$d/1.gowin/src" "$d/1.gowin/constraints" "$d"/1.gowin/*.gprj \
          "$W/$O/$(basename "$d")/1.gowin/" || return 1
    done &&
    for d in "$REPO/$O"/LAB_8---*/ "$REPO/$O"/LAB_10---*/; do
      mkdir -p "$W/$O/$(basename "$d")/1.gowin" &&
        cp -r "$d/1.gowin/src" "$W/$O/$(basename "$d")/1.gowin/" || return 1
    done &&
    cp -r "$REPO/$O"/LAB_10---*/1.gowin/constraints "$W/$O"/LAB_10---*/1.gowin/ ||
    { echo "run-lint.sh: cannot copy lab 19 (OPL3)" >&2; return 1; }
  # lab 21, the full game: its RTL (its registers generated, too)
  mkdir -p "$W/1.labs/21.TetriSaraj-Full/1.gowin" &&
    cp -r "$REPO/1.labs/21.TetriSaraj-Full/1.gowin/src" "$W/1.labs/21.TetriSaraj-Full/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 21 (the full game)" >&2; return 1; }
  # lab 22, step 3: the MAC array (its registers generated, too)
  mkdir -p "$W/1.labs/22.soundmind/LAB_3---MacArray/1.gowin" &&
    cp -r "$REPO/1.labs/22.soundmind/LAB_3---MacArray/1.gowin/src" \
      "$W/1.labs/22.soundmind/LAB_3---MacArray/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 22 (the MAC array)" >&2; return 1; }
  # lab 22, step 4: the MAC as an instruction
  mkdir -p "$W/1.labs/22.soundmind/LAB_4---MacInstruction/1.gowin" &&
    cp -r "$REPO/1.labs/22.soundmind/LAB_4---MacInstruction/1.gowin/src" \
      "$W/1.labs/22.soundmind/LAB_4---MacInstruction/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 22 (the MAC instruction)" >&2; return 1; }
  # lab 22, step 6: X as a ring (its registers generated)
  mkdir -p "$W/1.labs/22.soundmind/LAB_6---MacRing/1.gowin" &&
    cp -r "$REPO/1.labs/22.soundmind/LAB_6---MacRing/1.gowin/src" \
      "$W/1.labs/22.soundmind/LAB_6---MacRing/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 22 (the ring)" >&2; return 1; }
  mkdir -p "$W/1.labs/22.soundmind/LAB_7---GumbelDraw/1.gowin" &&
    cp -r "$REPO/1.labs/22.soundmind/LAB_7---GumbelDraw/1.gowin/src" \
      "$W/1.labs/22.soundmind/LAB_7---GumbelDraw/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 22 (the draw)" >&2; return 1; }
  # lab 22, step 9: the arranger's 16 voices (their registers generated)
  mkdir -p "$W/1.labs/22.soundmind/LAB_9---Arranger/1.gowin" &&
    cp -r "$REPO/1.labs/22.soundmind/LAB_9---Arranger/1.gowin/src" \
      "$W/1.labs/22.soundmind/LAB_9---Arranger/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 22 (the arranger)" >&2; return 1; }
  # lab 22, bonus 3: the result queue (its registers generated)
  mkdir -p "$W/1.labs/22.soundmind/BONUS_3---RingCounters/1.gowin" &&
    cp -r "$REPO/1.labs/22.soundmind/BONUS_3---RingCounters/1.gowin/src" \
      "$W/1.labs/22.soundmind/BONUS_3---RingCounters/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 22 (the result queue)" >&2; return 1; }
  # the CPU123 labs: each lab's RTL (labs 1 to 9 and 13 to 15; labs 10 to 12
  # own), and the RTL they share (0.common)
  mkdir -p "$W/1.labs/06.CPU123/0.common" &&
    cp "$REPO"/1.labs/06.CPU123/0.common/*.sv "$W/1.labs/06.CPU123/0.common/" ||
    { echo "run-lint.sh: cannot copy the CPU123 labs" >&2; return 1; }
  for d in "$REPO"/1.labs/06.CPU123/LAB_0[1-9]---*/ "$REPO"/1.labs/06.CPU123/LAB_1[3-5]---*/; do
    mkdir -p "$W/1.labs/06.CPU123/$(basename "$d")/1.gowin" &&
      cp -r "$d/1.gowin/src" "$W/1.labs/06.CPU123/$(basename "$d")/1.gowin/" || return 1
  done || { echo "run-lint.sh: cannot copy the CPU123 labs" >&2; return 1; }
  # eduSOC's generated files: the PeakRDL CSR, the firmware image (INC_DIRS),
  # the font (font_pkg)
  rm -rf "$W/6.build" || return 1
  mkdir -p "$W/6.build/csr_build/generated-files" "$W/6.build/sw_build" &&
    cp "$REPO"/6.build/csr_build/generated-files/{csr_pkg,csr}.sv "$W/6.build/csr_build/generated-files/" &&
    cp "$REPO"/6.build/sw_build/{imem.INIT.vh,font_pkg.sv} "$W/6.build/sw_build/" ||
    { echo "run-lint.sh: cannot copy the generated CSR, firmware image and font (6.build)" >&2; return 1; }
}

lint_main "$@"

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Ported from: wireguard-fpga (3.build/hw_build.openXC7), openPCIE (4.build)
# -----------------------------------------------------------------------------
