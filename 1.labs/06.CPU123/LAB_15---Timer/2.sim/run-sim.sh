#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 15, the timer, in JanusHDL (Verilator the backup):
#   0. the C program (1.gowin/sw), compiled, when the RISC-V GCC is found
#      (CROSS as in 1.gowin/sw/build.sh): the bench runs this build. Else
#      the one in git, 1.gowin/src/prog_pkg.sv (xPack GCC 15.2)
#   1. lint of the chip, cpu123_lab15 (Verilator -Wall)
#   2. the bench (tb_cpu123_lab15.sv): a tick every 1000 counts of mtime,
#      across 2**32; every instruction, and every interrupt in the clock it
#      is due, against the reference; the tick rate, the safe mtimecmp
#      write, S2 and a tick at once; the console, the LEDs
#   3. riscv-tests on the chip (tb_cpu123_lab15_tests.sv), each in step with
#      the reference: lab 10's 39 rv32ui tests, and lab 13's 12 rv32mi tests
#      (CSRs and traps); needs the RISC-V GCC
#
# env:  SIMS       the simulators: janushdl (default; 4-state, --strict,
#                  --xprop merge), verilator (the backup), or both:
#                  "janushdl verilator"
#       PARTS      what to run: "fw tests" (default), fw, or tests
#       TESTS      the riscv-tests to run, default all: "rv32mi/csr add"
#       SEED       default 1; Verilator starts the registers at random values
#                  from it, JanusHDL at X
#       WAVES      1: also 2.sim/tb_cpu123_lab15.fst (not in git), from the
#                  first simulator of SIMS, and its WaveCrux session,
#                  2.sim/tb_cpu123_lab15.wavecrux (in git: open it in WaveCrux)
#       PICS       1: then draw 0.doc/lab15-wave.png from this run
#                  (0.common/draw-wave.py; Python 3 with matplotlib)
#       JHDL       default jhdl
#       VERILATOR  default verilator (also the lint)
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
COMMON=$(cd ../.. && pwd)/0.common
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl}
PARTS=${PARTS:-fw tests}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
SEED=${SEED:-1}
WAVES=${WAVES:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
part() { case " $PARTS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
PICS=${PICS:-0}
CROSS=${CROSS:-riscv-none-elf-}
TOP=cpu123_lab15
TB=tb_cpu123_lab15

SRC=$LAB/1.gowin/src
PROG=$SRC/prog_pkg.sv  # the program: the one in git, or step 0's build
RTL=("$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv" "$COMMON/cpu123_uart_tx.sv"
     "$SRC/edubos5_pkg.sv" PROG "$SRC/cpu123_core.sv" "$SRC/cpu123_mem.sv"
     "$SRC/$TOP.sv")
MODELS=$REPO/5.sim/0.models/gowin_prims.sv  # rPLL (its frequency from its parameters), lock after 1 us

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT"
cd "$OUT"

# 0. the program: the C, compiled
if command -v "${CROSS}gcc" > /dev/null; then
  echo "== prog_pkg.sv from main.c, ${CROSS}gcc"
  CROSS=$CROSS bash "$LAB/1.gowin/sw/build.sh" "$OUT/prog_pkg.sv" > /dev/null
  PROG=$OUT/prog_pkg.sv
  words() { grep -oE "^ +32'h[0-9a-f]{8}" "$1"; }
  if diff -q <(words prog_pkg.sv) <(words "$SRC/prog_pkg.sv") > /dev/null; then
    echo "the same as 1.gowin/src/prog_pkg.sv"
  else
    echo "not the same as 1.gowin/src/prog_pkg.sv: another compiler, or main.c changed"
    echo "(to update it: bash 1.gowin/sw/build.sh); the bench runs this build"
  fi
else
  echo "== prog_pkg.sv: no ${CROSS}gcc, the one in git"
fi
RTL[3]=$PROG

# 1. lint: an open output on purpose, .PIN (/*LINT:OK*/), waives its
# PINCONNECTEMPTY, and an NC_ (no-connect) signal its UNUSEDSIGNAL, as in
# run-lint-waivers.txt; any other finding fails
echo "== lint: $TOP"
printf '`verilator_config\nlint_off -file "%s"\n' "$MODELS" > models.vlt
"$VERILATOR" --lint-only -Wall --timing --top-module $TOP models.vlt "$MODELS" "${RTL[@]}" \
  > lint.log 2>&1 || true
found=0
while IFS= read -r l; do
  loc=$(echo "$l" | grep -oE '[^ :]+\.sv:[0-9]+' | head -1 || true)
  if [ -n "$loc" ] && echo "$l" | grep -q 'PINCONNECTEMPTY' &&
     sed -n "${loc##*:}p" "${loc%:*}" | grep -q 'LINT:OK'; then
    continue
  fi
  if echo "$l" | grep -qE "^%Warning-UNUSEDSIGNAL: .*'NC_[A-Za-z0-9_]+'"; then
    continue
  fi
  echo "$l"
  found=$((found + 1))
done < <(grep -E '^%(Warning|Error)' lint.log | grep -v '^%Error: Exiting' || true)
if [ $found -ne 0 ]; then
  echo "LINT FAILED: $found finding(s), $OUT/lint.log"
  exit 1
fi
echo "clean"

# a bench in each simulator of SIMS: sim TB LOGNAME PARAMS...; the FST (and
# wave.csv) from the first simulator only
rc=0
sim() {
  local tb=$1 name=$2 w=$WAVES t=$PICS
  shift 2
  if has janushdl; then
    echo "== sim: $tb, JanusHDL --strict --xprop merge"
    "$JHDL" --top "$tb" --strict --xprop merge --timescale 1ns/1ps -gSEED="$SEED" -gWAVES="$w" \
      "${@//-G/-g}" "$MODELS" "$COMMON/rv32i_ref_pkg.sv" "${RTL[@]}" "$SIM/$tb.sv" \
      2>&1 | tee "$name.jhdl.log"
    grep -q '^PASS' "$name.jhdl.log" || rc=1
    w=0
    t=0
  fi
  if has verilator; then
    echo "== sim: $tb, Verilator"
    local p=("$@")
    [ "$t" = 0 ] && p=("${p[@]/-GTRACE=1/-GTRACE=0}")
    "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module "$tb" \
      --x-assign unique --x-initial unique \
      $( [ "$w" = 1 ] && echo --trace-fst --trace-structs ) \
      -GSEED="$SEED" -GWAVES="$w" "${p[@]}" \
      --Mdir "obj_dir.$name" -o Vtb "$MODELS" "$COMMON/rv32i_ref_pkg.sv" "${RTL[@]}" \
      "$SIM/$tb.sv" > "$name.build.log" 2>&1 || { echo "build failed: $OUT/$name.build.log"; exit 1; }
    "obj_dir.$name/Vtb" +verilator+rand+reset+2 +verilator+seed+"$SEED" 2>&1 | tee "$name.log"
    grep -q '^PASS' "$name.log" || rc=1
  fi
}

# 2. the program's bench
if part fw; then
  sim $TB fw -GTRACE="$PICS"
  if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
    cp $TB.fst "$SIM/$TB.fst"  # beside its session, as the session names it
    python3 "$REPO/5.sim/5.wavecrux/wavecrux-session-lab.py" "$SIM/$TB.fst" "$SIM/$TB.wavecrux" \
      --from-us 2 --view-us 3 --riscv $TB.dut.clk,$TB.wave_insn,$TB.wave_valid,$TB.wave_pc \
      $TB.dut.clk:binary $TB.dut.u_core.state:unsignedDecimal \
      $TB.wave_pc:hexadecimal $TB.wave_insn:hexadecimal $TB.dut.u_core.retire:binary \
      $TB.dut.u_core.trap:binary $TB.dut.u_core.next_pc:hexadecimal \
      $TB.dut.u_core.rf_we:binary $TB.dut.u_core.rf_wdat:hexadecimal \
      $TB.dut.u_core.mepc:hexadecimal $TB.dut.u_core.mcause:unsignedDecimal \
      $TB.dut.u_core.mtval:hexadecimal $TB.dut.u_core.st_mie:binary \
      $TB.dut.u_core.st_mpie:binary $TB.dut.mtime:hexadecimal $TB.dut.mtimecmp:hexadecimal \
      $TB.dut.mtip:binary $TB.dut.btn_pend:binary $TB.dut.u_core.mie_mtie:binary \
      $TB.dut.u_core.intr:binary \
      $TB.dut.u_core.wfi_wait:binary $TB.dut.led:binary $TB.uart_tx:binary
  fi
  if [ "$PICS" = 1 ] && [ $rc = 0 ]; then
    first=$(sed -n 2p wave.csv | cut -d, -f1)  # the CSV's first clock
    python3 "$COMMON/draw-wave.py" wave.csv "$LAB/0.doc/lab15-wave.png" \
      --title "Lab 15 in the bench: mtime reaches mtimecmp; mtip; WFI ends; the timer interrupt" \
      --clocks "${WAVE_CLOCKS:-$first:$((first + 23))}" \
      --hex mtime,mtimecmp,pc,instr,next_pc,mepc,mcause \
      --only mtime,mtimecmp,mtip,state,pc,instr,retire,intr,next_pc,mepc,mcause,mie \
      --states state=FETCH_INSTR,FETCH_REGS,EXECUTE,MEM_HI,LOAD_WB,TRAP --rom instr="$PROG"
  fi
fi

# 3. riscv-tests: each built for the 8 KB memory, its words in tests/NAME.hex
if part tests; then
  command -v "${CROSS}gcc" > /dev/null || { echo "no ${CROSS}gcc: set CROSS"; exit 1; }
  SW10=$(cd "$LAB/../LAB_10---Verification/2.sw" && pwd)
  RT=$(cd "$LAB/../LAB_13---CSRs&Traps/2.sim/riscv-tests" && pwd)  # lab 13's
  ALL="$(cd "$SW10/riscv-tests" && ls ./*.S | sed 's|^\./||; s|\.S$||')
       $(cd "$RT/rv32mi" && ls ./*.S | sed 's|^\./|rv32mi/|; s|\.S$||')"
  echo "== riscv-tests, ${CROSS}gcc"
  mkdir -p tests/rv32mi
  : > tests.txt
  for t in ${TESTS:-$ALL}; do
    case $t in
      rv32mi/*)  # ours: CSRs and traps
        "${CROSS}gcc" -march=rv32i_zicsr -mabi=ilp32 -nostdlib -nostartfiles -I"$RT" \
          -Wl,--no-relax -Wl,--no-warn-rwx-segments -T "$RT/linker.ld" \
          -o "tests/$t.elf" "$RT/$t.S" ;;
      *)  # lab 10's
        "${CROSS}gcc" -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles -I"$SW10/riscv-tests" \
          -Wl,--no-relax -Wl,--no-warn-rwx-segments -T "$SW10/linker.ld" \
          -o "tests/$t.elf" "$SW10/riscv-tests/$t.S" ;;
    esac
    "${CROSS}objcopy" -O binary "tests/$t.elf" "tests/$t.bin"
    size=$(wc -c < "tests/$t.bin")
    head -c $(((4 - size % 4) % 4)) /dev/zero >> "tests/$t.bin"
    od -An -v -tx4 -w4 "tests/$t.bin" | tr -d ' ' > "tests/$t.hex"
    echo "$t $(wc -l < "tests/$t.hex")" >> tests.txt
  done
  echo "$(wc -l < tests.txt) tests"
  sim ${TB}_tests tests
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
