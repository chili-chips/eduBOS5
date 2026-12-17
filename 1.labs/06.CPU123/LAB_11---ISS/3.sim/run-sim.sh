#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# CPU123 lab 11, the ISS: lab 10's programs (the riscv-tests, rv32ui) on
# the ISS and on lab 9's RTL, and their traces compared, line for line:
#   1. the ISS: wyvernSemi's rv32 model (5.sim/0.models/wyvernsemi/rv32,
#      with our fixes, rv32-fixes.patch) and 2.iss/iss-trace.cpp, built
#      with g++
#   2. the tests, as lab 10 builds them (CROSS's gcc)
#   3. each test on the ISS: iss/NAME.trace
#   4. each test on lab 9's chip (tb_cpu123_lab11.sv): rtl/NAME.trace, in
#      each simulator of SIMS
#   5. the traces compared; the first difference of each test shown.
#      What must come out:
#        clean   lab 9's CPU as it is: every test the same on both, but
#                ma_data, which ends where the ISS traps on its first
#                misaligned load (lab 9's CPU does it in hardware, lab 8)
#        bug     a copy of lab 9's CPU with a planted bug (XOR does OR):
#                xor and xori must differ, each first at an XOR or XORI
#                instruction; every other test as in "clean"
#
# env:  PARTS      "clean bug" (default), clean, or bug
#       SIMS       the simulators: janushdl (default), verilator, or both:
#                  "janushdl verilator"
#       TESTS      the tests to run, default all of lab 10: "add xor ma_data"
#       SEED       default 1
#       WAVES      1: 3.sim/tb_cpu123_lab11.fst (not in git), the first
#                  simulator of SIMS, the clean run, and its WaveCrux session,
#                  3.sim/tb_cpu123_lab11.wavecrux (in git: open it in WaveCrux)
#       CXX        default g++
#       JHDL       default jhdl
#       VERILATOR  default verilator
# Output in 3.sim/output; exit 0 only when all come out as above.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
COMMON=$(cd ../.. && pwd)/0.common
REPO=$(cd ../../../.. && pwd)
SIMS=${SIMS:-janushdl}
PARTS=${PARTS:-clean bug}
JHDL=${JHDL:-jhdl}
VERILATOR=${VERILATOR:-verilator}
CXX=${CXX:-g++}
SEED=${SEED:-1}
WAVES=${WAVES:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }
CROSS=${CROSS:-riscv-none-elf-}
TB=tb_cpu123_lab11

SW10=$(cd ../../LAB_10---*/2.sw && pwd)  # lab 10's tests
SRC9=$(cd ../../LAB_09---*/1.gowin/src && pwd)  # lab 9's chip
RV32=$REPO/5.sim/0.models/wyvernsemi
MODELS=$REPO/5.sim/0.models/gowin_prims.sv

OUT=$SIM/output
rm -rf "$OUT"
mkdir -p "$OUT/tests" "$OUT/iss"
cd "$OUT"

# 1. the ISS
echo "== the ISS: wyvernSemi rv32 + iss-trace.cpp, $CXX"
cp -r "$RV32/rv32/src" iss-src
patch -s -p0 -d iss-src < "$RV32/rv32-fixes.patch"
"$CXX" -O2 -std=c++17 -w -Iiss-src -o iss-trace "$LAB/2.iss/iss-trace.cpp" \
  iss-src/rv32i_cpu.cpp iss-src/rv32i_cpu_elf.cpp

# 2. the tests, as lab 10
command -v "${CROSS}gcc" > /dev/null || { echo "no ${CROSS}gcc: set CROSS"; exit 1; }
TESTS=${TESTS:-$(cd "$SW10/riscv-tests" && ls ./*.S | sed 's|^\./||; s|\.S$||')}
echo "== the tests, ${CROSS}gcc"
: > tests.txt
for t in $TESTS; do
  "${CROSS}gcc" -march=rv32i -mabi=ilp32 -nostdlib -nostartfiles -I"$SW10/riscv-tests" \
    -Wl,--no-relax -Wl,--no-warn-rwx-segments -T "$SW10/linker.ld" \
    -o "tests/$t.elf" "$SW10/riscv-tests/$t.S"
  "${CROSS}objcopy" -O binary "tests/$t.elf" "tests/$t.bin"
  size=$(wc -c < "tests/$t.bin")
  head -c $(((4 - size % 4) % 4)) /dev/zero >> "tests/$t.bin"
  od -An -v -tx4 -w4 "tests/$t.bin" | tr -d ' ' > "tests/$t.hex"
  echo "$t $(wc -l < "tests/$t.hex")" >> tests.txt
done
echo "$(wc -l < tests.txt) tests"
CROSS=$CROSS bash "$COMMON/make-mem.sh" "CPU123 lab 11" "tests/$(head -1 tests.txt | cut -d' ' -f1).elf" \
  prog_pkg.sv > /dev/null

# 3. on the ISS
echo "== the tests on the ISS"
n=0
t0=$(date +%s.%N)
for t in $TESTS; do
  ./iss-trace "tests/$t.bin" "iss/$t.trace" 2> "iss/$t.log"
  n=$((n + $(wc -l < "iss/$t.trace")))
done
t1=$(date +%s.%N)
echo "$n instructions; with start-up and loading: $(awk -v n=$n -v a="$t0" -v b="$t1" \
  'BEGIN { printf "%.0f thousand a second", n / (b - a) / 1000 }')"
grep -h "^iss-trace:" iss/*.log | awk '{ n += $2; s += $5 } END { if (s > 0) printf "inside iss-trace (no start-up): %.1f million instructions a second\n", n / s / 1e6 }'

# the first difference of a test's two traces: "LINE<TAB>ISS<TAB>RTL", none if the same
first_diff() {
  awk 'NR == FNR { a[FNR] = $0; na = FNR; next }
       { b[FNR] = $0; nb = FNR }
       END { n = (na > nb) ? na : nb
             for (i = 1; i <= n; i++) if (a[i] != b[i]) { printf "%d\t%s\t%s\n", i, a[i], b[i]; exit } }' \
    "$1" "$2"
}

# is this line's instruction XOR or XORI?
is_xor() {
  local w=$((16#$(echo "$1" | cut -d' ' -f2)))
  [ $(((w >> 12) & 7)) = 4 ] && { [ $((w & 127)) = 51 ] || [ $((w & 127)) = 19 ]; }
}

# 4 and 5: on the RTL, each simulator, and the traces compared
rc=0
w=$WAVES
run_rtl() {  # run_rtl PART CORE
  local part=$1 core=$2 sim
  local rtl=("$REPO/2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv"
             "$SRC9/edubos5_pkg.sv" "$OUT/prog_pkg.sv" "$core"
             "$SRC9/cpu123_mem.sv" "$SRC9/cpu123_lab9.sv")
  for sim in janushdl verilator; do
    has $sim || continue
    rm -rf rtl
    mkdir rtl
    if [ $sim = janushdl ]; then
      echo "== $part: the tests on lab 9's chip, JanusHDL --strict --xprop merge"
      "$JHDL" --top $TB --strict --xprop merge --timescale 1ns/1ps -gSEED="$SEED" -gWAVES="$w" \
        "$MODELS" "${rtl[@]}" "$SIM/$TB.sv" > "$part.janushdl.log" 2>&1 || true
    else
      echo "== $part: the tests on lab 9's chip, Verilator"
      "$VERILATOR" --binary --timing --timescale 1ns/1ps -O2 -Wno-fatal --top-module $TB \
        --x-assign unique --x-initial unique \
        $( [ "$w" = 1 ] && echo --trace-fst --trace-structs ) \
        -GSEED="$SEED" -GWAVES="$w" \
        --Mdir "obj_dir.$part" -o Vtb "$MODELS" "${rtl[@]}" "$SIM/$TB.sv" \
        > "$part.build.log" 2>&1 || { echo "build failed: $OUT/$part.build.log"; exit 1; }
      "obj_dir.$part/Vtb" +verilator+rand+reset+2 +verilator+seed+"$SEED" > "$part.verilator.log" 2>&1 || true
    fi
    w=0
    grep -E '^lab 11|^ERROR|^FAIL' "$part.$sim.log" || true
    grep -q '^PASS' "$part.$sim.log" || { echo "FAIL: the bench"; rc=1; }
    mv rtl "rtl.$part.$sim"
    compare "$part" "rtl.$part.$sim"
  done
}

compare() {  # compare PART RTLDIR
  local part=$1 dir=$2 t d same=0 bad=0 xors=""
  for t in $TESTS; do
    d=$(first_diff "iss/$t.trace" "$dir/$t.trace")
    if [ -z "$d" ]; then
      same=$((same + 1))
      case "$part:$t" in
        bug:xor | bug:xori | *:ma_data) echo "  $t: the same, want a difference"; bad=1 ;;
      esac
      continue
    fi
    local line iss rtl
    IFS=$'\t' read -r line iss rtl <<< "$d"
    echo "  $t: first difference, instruction $line"
    echo "    ISS: $iss"
    echo "    RTL: $rtl"
    if [ "$t" = ma_data ]; then
      # the ISS traps on a misaligned load: the expected difference
      local op=$((16#$(echo "$iss" | cut -d' ' -f2) & 127))
      case "$iss" in
        *" trap") [ $op = 3 ] || { echo "    want: a load the ISS traps on"; bad=1; } ;;
        *) echo "    want: a load the ISS traps on"; bad=1 ;;
      esac
    elif [ "$part" = bug ] && is_xor "$iss"; then
      xors="$xors $t"
    else
      echo "    want: the same"
      bad=1
    fi
  done
  if [ "$part" = bug ]; then
    case " $xors " in *" xor "*) ;; *) echo "  want: xor differs"; bad=1 ;; esac
    case " $xors " in *" xori "*) ;; *) echo "  want: xori differs"; bad=1 ;; esac
  fi
  echo "  $same of $(echo $TESTS | wc -w) the same"
  if [ $bad = 0 ]; then
    echo "  as it must be"
  else
    echo "  NOT as it must be"
    rc=1
  fi
}

case " $PARTS " in *" clean "*)
  run_rtl clean "$SRC9/cpu123_core.sv"
  if [ "$WAVES" = 1 ] && [ $rc = 0 ]; then
    cp $TB.fst "$SIM/$TB.fst"  # beside its session, as the session names it
    python3 "$REPO/5.sim/5.wavecrux/wavecrux-session-lab.py" "$SIM/$TB.fst" "$SIM/$TB.wavecrux" \
      --from-us 2 --view-us 2 --riscv $TB.dut.clk,$TB.wave_insn,$TB.wave_valid,$TB.wave_pc \
      $TB.dut.clk:binary $TB.rst_btn:binary $TB.dut.u_core.state:unsignedDecimal \
      $TB.wave_pc:hexadecimal $TB.wave_insn:hexadecimal $TB.dut.u_core.retire:binary \
      $TB.dut.u_core.rf_we:binary $TB.dut.u_core.rf_wdat:hexadecimal \
      $TB.dut.u_core.ls_addr:hexadecimal $TB.dut.u_core.next_pc:hexadecimal
  fi
;; esac
case " $PARTS " in *" bug "*)
  # the planted bug: in a copy of lab 9's core, XOR does OR
  sed 's/XOR: *alu_out = rs1 \^ op2;/XOR:          alu_out = rs1 | op2;  \/\/ the planted bug/' \
    "$SRC9/cpu123_core.sv" > cpu123_core.bug.sv
  grep -q "the planted bug" cpu123_core.bug.sv || { echo "the bug: no XOR line in lab 9's core"; exit 1; }
  run_rtl bug "$OUT/cpu123_core.bug.sv"
;; esac

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
