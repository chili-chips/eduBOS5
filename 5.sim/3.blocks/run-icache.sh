#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The instruction cache bench (tb_icache.sv): CPU123 lab 10's programs (the
# riscv-tests) and fence_i.S (new code, fence.i, run it) on eduBOS5, with
# the cache in and out, and their traces compared with lab 11's ISS, line
# for line:
#   1. the ISS: wyvernSemi's rv32 model with our fixes, and lab 11's
#      iss-trace.cpp, built with g++
#   2. the tests, as lab 10 builds them (CROSS's gcc); and again with C, in
#      c/ (lab 10's riscv_test.h without its ".option norvc")
#   3. each test on the ISS: iss/NAME.trace
#   4. each test on eduBOS5, in each configuration below: <cfg>/NAME.trace
#        out          the fetch straight from the memory, as from IMEM
#        k1l8 k1l16   1 KB, 8-, 16- and 32-byte lines, and 4 KB, 8 bytes (the
#        k1l32 k4l8   build), through the cache; the fills answered at random,
#                     the stores after 0 to 4 clocks (STORE_LAT)
#        rvc-out      PLUS_RVC (the halfword fetch), straight, and rvc
#        rvc          through 1 KB, 8 bytes: the tests built with C (in
#                     c/), so 32-bit instructions cross lines
#   5. what must come out: each cache run's traces the same as "out" (rvc:
#      as "rvc-out"); and "out" the same as the ISS, but ma_data, where the
#      ISS traps on its first misaligned load (eduBOS5 has no trap: it loads).
#      And the bench's own checks of the cost: no line filled twice in a row,
#      the next line only for a 32-bit instruction, no valid tag after a
#      sweep (the bench starts the tags at random, so the reset sweep counts)
# The planted bugs: copies of the cache. BUG=1: its fill writes back the
# set's old tag, not its line's: a stale tag. BUG=2: it ignores fence.i.
# Each cache run must then differ from "out" or hang.
#
# usage: [SIMS="janushdl verilator"] [BUG=0|1|2] [TESTS="add jal"] [SEED=<n>] bash run-icache.sh
#   SIMS   the simulators: janushdl (default), verilator, or both
#   BUG    1: the stale-tag copy, 2: the one without fence.i; must fail
#   TESTS  the tests, default all of lab 10
#   SEED   the fills' random answer times (default: a random seed, printed)
# Exits 0 only when all come out as above (with BUG=1: when every cache run
# fails).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$HERE/../.." && pwd)
. "$HERE/../jhdl-flags.sh"
SIMS=${SIMS:-janushdl}
BUG=${BUG:-0}
SEED=${SEED:-$((RANDOM + 1))}
CROSS=${CROSS:-riscv-none-elf-}
echo "SEED=$SEED"
LAB=$R/1.labs/06.CPU123
SW10=$(cd "$LAB"/LAB_10---*/2.sw && pwd)
ISS=$(cd "$LAB"/LAB_11---*/2.iss && pwd)
RV32=$R/5.sim/0.models/wyvernsemi
C=$R/2.rtl/2.eduBOS5
CACHE=$R/2.rtl/3.eduSOC/icache.sv
W=$(mktemp -d "${TMPDIR:-/tmp}/icache_edusoc.XXXX")
# the work folder goes when the run passes; when it fails or is stopped, it
# stays and its path is printed
PASSED=0
trap '[ $PASSED = 1 ] && rm -rf "$W" || echo "work folder kept: $W"' EXIT
trap 'echo; echo "run-icache: stopped"; exit 130' INT TERM
cd "$W"

# 1. the ISS
echo "== the ISS"
cp -r "$RV32/rv32/src" iss-src
patch -s -p0 -d iss-src < "$RV32/rv32-fixes.patch"
g++ -O2 -std=c++17 -w -Iiss-src -o iss-trace "$ISS/iss-trace.cpp" \
  iss-src/rv32i_cpu.cpp iss-src/rv32i_cpu_elf.cpp

# 2. the tests, as lab 10
TESTS=${TESTS:-$(cd "$SW10/riscv-tests" && ls ./*.S | sed 's|^\./||; s|\.S$||') fence_i}
mkdir -p tests iss c/tests src c/src
cp -r "$SW10"/riscv-tests "$SW10"/rv64ui src/  # the tests include ../rv64ui
cp "$HERE/fence_i.S" src/riscv-tests/
cp -r src/* c/src/
sed -i 's/\.option norvc;//' c/src/riscv-tests/riscv_test.h
grep -q norvc c/src/riscv-tests/riscv_test.h && { echo "riscv_test.h: norvc still there"; exit 1; }
: > tests.txt
: > c/tests.txt
build() {  # folder, -march, test
  local d=$1 t=$3 size
  "${CROSS}gcc" -march=$2 -mabi=ilp32 -nostdlib -nostartfiles -I"$d/src/riscv-tests" \
    -Wl,--no-relax -Wl,--no-warn-rwx-segments -T "$SW10/linker.ld" \
    -o "$d/tests/$t.elf" "$d/src/riscv-tests/$t.S"
  "${CROSS}objcopy" -O binary "$d/tests/$t.elf" "$d/tests/$t.bin"
  size=$(wc -c < "$d/tests/$t.bin")
  head -c $(((4 - size % 4) % 4)) /dev/zero >> "$d/tests/$t.bin"
  od -An -v -tx4 -w4 "$d/tests/$t.bin" | tr -d ' ' > "$d/tests/$t.hex"
  echo "$t $(wc -l < "$d/tests/$t.hex")" >> "$d/tests.txt"
}
for t in $TESTS; do
  build . rv32i_zifencei "$t"
  build c rv32ic_zifencei "$t"  # with compressed instructions: for rvc
done
echo "$(wc -l < tests.txt) tests"

# 3. on the ISS
for t in $TESTS; do
  ./iss-trace "tests/$t.bin" "iss/$t.trace" 2> "iss/$t.log"
done

if [ "$BUG" = 1 ]; then  # the stale tag: the fill writes back the set's old tag
  sed 's/tag: fill_line.tag}/tag: tag_a.tag}/' "$CACHE" > icache.bug.sv
  grep -q 'tag: tag_a.tag}' icache.bug.sv || { echo "the bug: no tag write in icache.sv"; exit 1; }
  CACHE=$W/icache.bug.sv
elif [ "$BUG" = 2 ]; then  # fence.i ignored
  sed "s/if (flush) begin/if (1'b0) begin/" "$CACHE" > icache.bug.sv
  grep -q "if (1'b0) begin" icache.bug.sv || { echo "the bug: no flush in icache.sv"; exit 1; }
  CACHE=$W/icache.bug.sv
fi
SRC=("$R/2.rtl/3.eduSOC/soc_pkg.sv" "$R/2.rtl/3.eduSOC/soc_if.sv" "$C/edubos5_pkg.sv"
     "$C/imem.sv" "$CACHE" "$C/edubos5_rf.sv" "$C/edubos5_alu.sv" "$C/edubos5.sv"
     "$HERE/tb_icache.sv")
# IMEM's initial value: none, its words start X (imem.sv includes it)
echo "// tb_icache: IMEM starts empty" > imem.INIT.vh

# the first difference of two traces: "LINE<TAB>A<TAB>B", none if the same
first_diff() {
  awk 'NR == FNR { a[FNR] = $0; na = FNR; next }
       { b[FNR] = $0; nb = FNR }
       END { n = (na > nb) ? na : nb
             for (i = 1; i <= n; i++) if (a[i] != b[i]) { printf "%d\t%s\t%s\n", i, a[i], b[i]; exit } }' \
    "$1" "$2"
}

# 4. on eduBOS5: a run per configuration and simulator, into $cfg.$sim/
fails=0
run() {  # name, parameters (name=value ...); rvc*: in c/, the C builds
  local cfg=$1 sim p g=() v=() d=.
  [[ $cfg == rvc* ]] && d=c
  shift
  for p; do g+=(-g"$p"); v+=(-G"$p"); done
  for sim in janushdl verilator; do
    case " $SIMS " in *" $sim "*) ;; *) continue ;; esac
    cd "$W/$d"
    rm -rf rtl && mkdir rtl
    if [ $sim = janushdl ]; then
      timeout 1200 jhdl --top tb_icache --timescale 1ns/10ps "${JHDL_FLAGS[@]}" --seed "$SEED" +define+RISCV_FORMAL "+incdir+$W" \
        -gSEED="$SEED" "${g[@]}" "${SRC[@]}" > "$cfg.$sim.log" 2>&1 || true
    else
      verilator --binary --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint -Wno-style \
        -DRISCV_FORMAL "-I$W" --top-module tb_icache -GSEED="$SEED" "${v[@]}" -Mdir "$W/vl.$cfg" \
        "${SRC[@]}" > "$W/$cfg.build.log" 2>&1 || { echo "FAIL: $cfg: the build"; fails=$((fails + 1)); continue; }
      timeout 1200 "$W/vl.$cfg/Vtb_icache" "+verilator+seed+$SEED" > "$cfg.$sim.log" 2>&1 || true
    fi
    mv rtl "$W/$cfg.$sim"
    [ $d = . ] || mv "$cfg.$sim.log" "$W/"
    cd "$W"
    echo "== $cfg, $sim: $(grep -E '^icache: [0-9]' "$cfg.$sim.log" || true)"
    grep -E '^(ERROR|FAIL)' "$cfg.$sim.log" | head -5 || true
    if ! grep -q '^PASS' "$cfg.$sim.log"; then
      echo "   the bench failed or did not end: see $W/$cfg.$sim.log"
      [ "$BUG" != 0 ] && [[ $cfg != *out ]] || fails=$((fails + 1))
      continue
    fi
    compare "$cfg" "$sim"
  done
}

# 5. the traces: out against the ISS, a cache run against out
compare() {  # cfg, sim
  local cfg=$1 sim=$2 t d n=0 line a b base=out
  [ "$cfg" = rvc ] && base=rvc-out
  [ "$cfg" = rvc-out ] && { echo "   ran: the base for rvc"; return; }
  for t in $TESTS; do
    if [ "$cfg" = out ]; then
      d=$(first_diff "iss/$t.trace" "out.$sim/$t.trace")
    else
      d=$(first_diff "$base.$sim/$t.trace" "$cfg.$sim/$t.trace")
    fi
    [ -z "$d" ] && continue
    IFS=$'\t' read -r line a b <<< "$d"
    if [ "$cfg" = out ] && [ "$t" = ma_data ]; then
      case "$a" in  # the ISS traps on a misaligned load: expected
        *" trap") [ $((16#$(echo "$a" | cut -d' ' -f2) & 127)) = 3 ] && continue ;;
      esac
    fi
    n=$((n + 1))
    if [ $n -le 3 ]; then
      echo "   $t: first difference, instruction $line"
      echo "     $([ "$cfg" = out ] && echo ISS || echo $base): $a"
      echo "     $cfg: $b"
    fi
  done
  if [ "$BUG" != 0 ] && [[ $cfg != *out ]]; then
    if [ $n = 0 ]; then
      echo "   FAIL: the stale tag went unseen"
      fails=$((fails + 1))
    else
      echo "   caught: $n tests differ"
    fi
  elif [ $n != 0 ]; then
    echo "   FAIL: $n tests differ"
    fails=$((fails + 1))
  else
    echo "   all the same"
  fi
}

run out ICACHE=0
run k1l8 ICACHE=1 ICACHE_KB=1 ICACHE_LINE=8
run k1l16 ICACHE=1 ICACHE_KB=1 ICACHE_LINE=16 STORE_LAT=1
run k1l32 ICACHE=1 ICACHE_KB=1 ICACHE_LINE=32 STORE_LAT=4
run k4l8 ICACHE=1 ICACHE_KB=4 ICACHE_LINE=8 STORE_LAT=2
run rvc-out ICACHE=0 PLUS_RVC=1
run rvc ICACHE=1 ICACHE_KB=1 ICACHE_LINE=8 PLUS_RVC=1 STORE_LAT=3
echo "run-icache: $fails runs failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
