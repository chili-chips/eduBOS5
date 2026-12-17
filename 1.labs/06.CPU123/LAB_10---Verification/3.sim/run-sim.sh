#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 10, riscv-tests on lab 9's CPU, in JanusHDL (Verilator the
# backup):
#   1. each test of 2.sw/riscv-tests (the RV32I user tests, rv32ui, but
#      fence_i: no Zifencei) built for the 8 KB memory: CROSS's gcc
#      (default riscv-none-elf-, the xPack GCC; or riscv64-unknown-elf-,
#      Ubuntu's gcc-riscv64-unknown-elf), then its words, tests/NAME.hex
#   2. the bench (tb_cpu123_lab10.sv) runs them all on lab 9's chip, each
#      in step with the RV32I reference
# The chip is lab 9's RTL, as it is (its lint is lab 9's run-sim.sh).
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       TESTS      the tests to run, default all: "add lw ma_data"
#       SEED       default 1; Verilator starts the registers at random values
#                  from it, JanusHDL at X
#       WAVES      1: also 3.sim/tb_cpu123_lab10.fst (not in git), from the
#                  first simulator of SIMS, and its WaveCrux session,
#                  3.sim/tb_cpu123_lab10.wavecrux (in git: open it in WaveCrux)
#       JHDL       default jhdl
#       VERILATOR  default verilator
# Output in 3.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
COMMON=$(cd ../.. && pwd)/0.common
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
SEED=${SEED:-1}
WAVES=${WAVES:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
CROSS=${CROSS:-riscv-none-elf-}
TB=tb_cpu123_lab10

SW=$LAB/2.sw
SRC9=$(cd ../../LAB_09---*/1.gowin/src && pwd)  # lab 9's chip
RTL=("$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv"
     "$SRC9/edubos5_pkg.sv" "$SIM/output/prog_pkg.sv" "$SRC9/cpu123_core.sv"
     "$SRC9/cpu123_mem.sv" "$SRC9/cpu123_lab9.sv")
MODELS=$REPO/5.sim/0.models/gowin_prims.sv  # rPLL (its frequency from its parameters), lock after 1 us

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT/tests"
cd "$OUT"

# 1. the tests: each linked at address 0 (2.sw/linker.ld), its words
command -v "${CROSS}gcc" > /dev/null || { echo "no ${CROSS}gcc: set CROSS"; exit 1; }
TESTS=${TESTS:-$(cd "$SW/riscv-tests" && ls ./*.S | sed 's|^\./||; s|\.S$||')}
echo "== the tests, ${CROSS}gcc"
: > tests.txt
for t in $TESTS; do
  "${CROSS}gcc" -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles -I"$SW/riscv-tests" \
    -Wl,--no-relax -Wl,--no-warn-rwx-segments -T "$SW/linker.ld" \
    -o "tests/$t.elf" "$SW/riscv-tests/$t.S"
  "${CROSS}objcopy" -O binary "tests/$t.elf" "tests/$t.bin"
  size=$(wc -c < "tests/$t.bin")
  head -c $(((4 - size % 4) % 4)) /dev/zero >> "tests/$t.bin"
  od -An -v -tx4 -w4 "tests/$t.bin" | tr -d ' ' > "tests/$t.hex"
  echo "$t $(wc -l < "tests/$t.hex")" >> tests.txt
done
echo "$(wc -l < tests.txt) tests:" $TESTS
# the chip's memory at power-up: the first test (the bench loads each one)
CROSS=$CROSS bash "$COMMON/make-mem.sh" "CPU123 lab 10" "tests/$(head -1 tests.txt | cut -d' ' -f1).elf" \
  prog_pkg.sv > /dev/null

# 2. the bench, in each simulator of SIMS
rc=0
w=$WAVES  # the FST from the first simulator of SIMS
if has janushdl; then
  echo "== sim: $TB, JanusHDL --strict --xprop merge"
  "$JHDL" --top $TB --strict --xprop merge --timescale 1ns/1ps -gSEED="$SEED" -gWAVES="$w" \
    "$MODELS" "$COMMON/rv32i_ref_pkg.sv" "${RTL[@]}" "$SIM/$TB.sv" 2>&1 | tee sim.jhdl.log
  grep -q '^PASS' sim.jhdl.log || rc=1
  w=0
fi
if has verilator; then
  echo "== sim: $TB, Verilator"
  "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module $TB \
    --x-assign unique --x-initial unique \
    $( [ "$w" = 1 ] && echo --trace-fst --trace-structs ) \
    -GSEED="$SEED" -GWAVES="$w" \
    --Mdir obj_dir -o Vtb "$MODELS" "$COMMON/rv32i_ref_pkg.sv" "${RTL[@]}" "$SIM/$TB.sv" \
    > build.log 2>&1 || { echo "build failed: $OUT/build.log"; exit 1; }
  obj_dir/Vtb +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee sim.log
  grep -q '^PASS' sim.log || rc=1
fi

if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
  cp $TB.fst "$SIM/$TB.fst"  # beside its session, as the session names it
  python3 "$REPO/5.sim/5.wavecrux/wavecrux-session-lab.py" "$SIM/$TB.fst" "$SIM/$TB.wavecrux" \
    --from-us 2 --view-us 2 --riscv $TB.dut.clk,$TB.wave_insn,$TB.wave_valid,$TB.wave_pc \
    $TB.dut.clk:binary $TB.rst_btn:binary $TB.dut.u_core.state:unsignedDecimal \
    $TB.wave_pc:hexadecimal $TB.wave_insn:hexadecimal $TB.dut.u_core.ls_addr:hexadecimal \
    $TB.dut.dmem_io:binary $TB.dut.dmem_we:binary $TB.dut.dmem_wdat:hexadecimal \
    $TB.dut.dmem_rdat:hexadecimal $TB.dut.u_core.rf_we:binary \
    $TB.dut.u_core.rf_wdat:hexadecimal $TB.dut.u_core.next_pc:hexadecimal
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
