#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 2: TFLite Micro for eduBOS5, as build/libtflm.a.
#   1. its sources at the pinned commit (TFLM_REV), fetched once into build/
#   2. TFLite Micro's own create_tflm_tree.py: only the files a build needs,
#      and its third-party headers (FlatBuffers, gemmlowp, ruy)
#   3. every .cc of that tree, and tflm_run.cc, for RV32IM with -Os: the
#      linker then takes only what the program calls
#
# Flags: no exceptions, no RTTI (eduSOC has no C++ run time); no error
# strings (TF_LITE_STRIP_ERROR_STRINGS), no asserts (NDEBUG): the smallest
# build TFLite Micro offers.
#
# env:  CROSS  the RISC-V GCC prefix (default riscv-none-elf-)
#       JOBS   compiles at once (default: the CPUs)

set -eu
cd "$(dirname "$0")"
TFLM_REV=0afb6241d6e1e08e2f09efc4db2ba9eda538794c  # main, 2026-12-17
CROSS=${CROSS:-riscv-none-elf-}
B=$PWD/build

if [ ! -d "$B/tree" ]; then
  rm -rf "$B"
  mkdir -p "$B"
  git init -q "$B/tflite-micro"
  git -C "$B/tflite-micro" fetch -q --depth 1 https://github.com/tensorflow/tflite-micro "$TFLM_REV"
  git -C "$B/tflite-micro" checkout -q FETCH_HEAD
  (cd "$B/tflite-micro" &&
    python3 tensorflow/lite/micro/tools/project_generation/create_tflm_tree.py "$B/tree-new" \
      > "$B/tree.log" 2>&1) || { tail "$B/tree.log"; exit 1; }
  mv "$B/tree-new" "$B/tree"
  rm -rf "$B/tflite-micro"
fi

T=$B/tree
FLAGS=(-march=rv32im_zicsr -mabi=ilp32 -Os -std=gnu++17 -fno-exceptions -fno-rtti
  -fno-threadsafe-statics -fno-use-cxa-atexit -ffunction-sections -fdata-sections
  -fno-asynchronous-unwind-tables -DNDEBUG -DTF_LITE_STATIC_MEMORY -DTF_LITE_STRIP_ERROR_STRINGS
  -DTF_LITE_USE_GLOBAL_CMATH_FUNCTIONS -DTF_LITE_USE_GLOBAL_MIN -DTF_LITE_USE_GLOBAL_MAX
  -DTF_LITE_MCU_DEBUG_LOG -I"$T" -I"$T/third_party/flatbuffers/include" -I"$T/third_party/gemmlowp"
  -I"$T/third_party/ruy" -I"$PWD")
rm -rf "$B/obj" "$B/libtflm.a"
mkdir -p "$B/obj"
export CROSS B
compile() {
  "${CROSS}g++" "${@:2}" -c "$1" -o "$B/obj/$(echo "$1" | tr / _).o"
}
export -f compile
{ cd "$T" && find tensorflow -name '*.cc' ! -name '*_test.cc' && echo "$PWD/../../tflm_run.cc"; } |
  (cd "$T" && xargs -P "${JOBS:-$(nproc)}" -I{} bash -c 'compile "$@"' _ {} "${FLAGS[@]}")
"${CROSS}ar" rcs "$B/libtflm.a" "$B"/obj/*.o
echo "tflm: $(ls "$B"/obj/*.o | wc -l) files in build/libtflm.a, TFLite Micro ${TFLM_REV:0:8}"

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
