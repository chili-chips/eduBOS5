#!/bin/bash
# Builds main.c with start.S for the legacy lab 9 CPU (RV32I).
# CROSS: the compiler prefix (default: the xPack riscv-none-elf-).
set -e
cd "$(dirname "$0")"
CROSS=${CROSS:-riscv-none-elf-}
"${CROSS}gcc" -mabi=ilp32 -march=rv32i -mstrict-align -nostdlib -nostartfiles -O1 \
  -T linker.ld -o main.out start.S main.c
"${CROSS}objdump" -d main.out > main.dump
