#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Firmware QA of eduSOC's C (4.sw: main, drivers, examples): qa-kit's engine
# (qa-kit/fw/fw-qa-lib.sh). Lite: clang-format (run-clang-format.sh
# --check), cppcheck, clang-tidy (.clang-tidy), the firmware built at -Os,
# -O1 and -O2 (6.build/Makefile: main and every app), size, reuse. No host
# suites yet, so heavy has nothing to run.
#
# usage:  bash run-fw-qa.sh [lite | heavy | step ...]    default: lite
# Tools: qa-kit/ci/pins.env. Output: OUT (default build/qa). Exit status:
# the number of failed steps.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
. "${QA_KIT:-$REPO/qa-kit}/fw/fw-qa-lib.sh"
OUT=${OUT:-$REPO/build/qa}

# our C: not FreeRTOS' kernel, not lab 22's generated network (.cc, TFLM)
FW_SRCS=$(cd "$REPO" && git ls-files '4.sw/*.c' | grep -v -e '^4.sw/freertos/kernel/' -e '/freertos_full\.c$' | tr '\n' ' ')
FW_CFLAGS="-I4.sw -I4.sw/drivers -I4.sw/freertos -I4.sw/freertos/kernel/include
  -I4.sw/freertos/kernel/portable/GCC/RISC-V
  -I4.sw/freertos/kernel/portable/GCC/RISC-V/chip_specific_extensions/RISCV_MTIME_CLINT_no_extensions
  -I6.build/csr_build/generated-files -I1.labs/22.soundmind/LAB_2---Libraries/tflm
  $(python3 -c 'import emlearn; print("-isystem", emlearn.includedir)' 2>/dev/null)"
FW_TIDY_ARGS="-march=rv32im_zicsr_zicntr -mabi=ilp32 -std=gnu11"
FW_SYSROOT_GCC_ARGS="-march=rv32im_zicsr -mabi=ilp32"
FW_CPPCHECK_ARGS="--platform=unix32 --suppress=*:4.sw/freertos/kernel/*"

# freertos_full: the same files with RTOS_FULL=1 (6.build/Makefile), a run of its own
FULL=4.sw/examples/freertos_full.c
do_cppcheck() {
  fw_pin cppcheck "Cppcheck $CPPCHECK_VERSION" || return
  fw_cppcheck cppcheck
  FW_SRCS=$FULL FW_CFLAGS="$FW_CFLAGS -DRTOS_FULL=1" fw_cppcheck "cppcheck rtos_full"
}
do_tidy() {
  fw_pin clang-tidy "version $CLANG_TIDY_VERSION" >/dev/null || return
  fw_tidy tidy
  FW_SRCS=$FULL FW_CFLAGS="$FW_CFLAGS -DRTOS_FULL=1" fw_tidy "tidy rtos_full"
}
# the house format check: every tracked C/C++ file (.clang-format-ignore)
do_format() { bash "$HERE/run-clang-format.sh" --check || fail format; }

# the firmware at each -O level: main (the eduSOC image) and every app the
# labs load (6.build/Makefile builds them with -Wall -Wextra -Werror)
FW_BUILD='make -s -C 6.build SW_BLD="$FW_BLD" OPT="$FW_OPT" sw_all apps'
FW_OLEVEL_ELF=main.elf
# report only: the linker script holds each image to IMEM and DMEM
FW_SIZE_CHECKS="$OUT/build-Os/main.elf - -
$OUT/build-Os/tetris_rtos/tetris_rtos.elf - -"

fw_main "$@"

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# -----------------------------------------------------------------------------
