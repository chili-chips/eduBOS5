#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 16: build the C program, and from it the memory's contents.
#   bash build.sh [OUT.sv]   default: ../src/prog_pkg.sv
# CROSS: the RISC-V GCC's prefix, default riscv-none-elf- (xPack); Ubuntu's
# gcc-riscv64-unknown-elf: CROSS=riscv64-unknown-elf-. The program and its
# listing (prog.elf, prog.lst) go to sw/output/ (not tracked).
#
#   -march=rv32i_zicsr         our CPU: RV32I and the CSR instructions (Zicsr);
#   -mabi=ilp32                no M (no multiply, divide)
#   -nostdlib -ffreestanding   no C library, no start-up code but ours
#   -Wl,--no-relax             no gp-relative addresses (start.S sets no gp)
#   --no-warn-rwx-segments     one memory, code and data: the warning is no news

set -eu
SW=$(cd "$(dirname "$0")" && pwd)
OUT=$(realpath -m "${1:-$SW/../src/prog_pkg.sv}")
DIR=$SW/output
mkdir -p "$DIR"
CROSS=${CROSS:-riscv-none-elf-}

"${CROSS}gcc" -march=rv32i_zicsr -mabi=ilp32 -Os -Wall -Wextra -ffreestanding -nostdlib \
  -Wl,--no-relax -Wl,--no-warn-rwx-segments -T "$SW/linker.ld" \
  -o "$DIR/prog.elf" "$SW/start.S" "$SW/regtest.S" "$SW/main.c"
"${CROSS}objdump" -d "$DIR/prog.elf" > "$DIR/prog.lst"
CROSS=$CROSS FROM="1.gowin/sw/main.c (sw/build.sh)" bash "$SW/../../../0.common/make-mem.sh" "CPU123 lab 16" "$DIR/prog.elf" "$OUT"
