#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Formal equivalence check (LEQ) of eduBOS5 between two versions of the RTL,
# with Yosys (read_slang), chip view (SYNTHESIS defined), in each configuration
# of LINT_TOPS (sources.sh). Use it to prove that a cleanup does not change
# behaviour. LEQ_TOPS="top[@P=V,...] ..." picks the tops (default: LINT_TOPS).
#
# usage:  bash run-leq.sh <gold 2.rtl> <gate 2.rtl> [sed script]
#         LEQ_EXTRA=<file> bash run-leq.sh ... Yosys commands run after equiv_make,
#                                              e.g. equiv_add for registers that
#                                              were regrouped into a struct
#                                              (gold: name_gold, gate: name_gate):
#           cd eq
#           equiv_add -try \u_x.ng_cur_state_gold \u_x.ng_q_gate[12]
#           cd ..
#   <gold 2.rtl>, <gate 2.rtl> copies of 2.rtl, e.g. before the change:
#                             mkdir -p /tmp/gold && git archive HEAD 2.rtl | tar -x -C /tmp/gold
#                             bash run-leq.sh /tmp/gold/2.rtl ../../2.rtl
#   [sed script]              renames gold objects to their gate names, for a
#                             change that moves logic between modules, e.g.
#                             's|^u_x\.||'
#
# The vendor primitives (XILINX_PRIMS, GOWIN_PRIMS in sources.sh: DSP48E1)
# are black boxes.
# equiv_make pairs each with its namesake in the other version: their
# inputs are compared, their outputs are shared free inputs, which
# equiv_induct -ignore-unknown-cells leaves out of its model (yosys#6620).
# hierarchy -check makes any other module with no definition an error: a
# file missing from a list would otherwise pass as an unknown cell, ignored
# on both sides. equiv_induct starts from any state, so logic that is only
# constant after reset shows up as unproven and
# needs a look by hand.
#
# Memories stay memory cells (memory -nomap), but a small one (64 words at
# most: the register file) is mapped to flops (memory_map), so it can be
# compared with the same memory written as registers. equiv_struct merges the memories
# whose inputs match; a memory whose inputs differ
# gives each side its own free outputs (equiv_induct leaves memories out of
# its model), so what it feeds stays unproven. Only "Equivalence successfully
# proven" is a pass.
#
# LEQ_MODE (default auto):
#   flat  the whole design flattened, as above: one proof, end to end
#   hier  module by module (read_slang --keep-hierarchy): every submodule
#         instance becomes ports of its parent (its inputs are compared, its
#         outputs are shared free inputs), so each module is proven on its
#         own and an unchanged FIFO never needs SAT. Needs the same modules
#         (the same hierarchy) in gold and gate; a change that moves logic
#         between modules needs flat, with a [sed script]
#   auto  flat; when that fails in a design with memories (the notice
#         "No SAT model ... $mem"), as any change upstream of a FIFO
#         makes it, hier decides
#
# GOLD_SOURCES=<sources.sh> lists the gold tree with an older sources.sh, for a
# change that moves or renames files (default: this one, for both), e.g.
#   git show HEAD:5.build/hw_build.lint/sources.sh > /tmp/gold-sources.sh
#
# Needs Yosys with read_slang: built into the OSS CAD Suite Yosys (a plugin in
# older ones). When YOSYS_ARGS is not set, it is "" if the Yosys has
# read_slang, else "-m slang". YOSYS, YOSYS_CONFIG and PYTHON override the
# commands.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/sources.sh"
[ $# -ge 2 ] || { echo "usage: bash run-leq.sh <gold 2.rtl> <gate 2.rtl> [sed script]"; exit 2; }
GOLD=$(cd "$1" && pwd); GATE=$(cd "$2" && pwd); MAP=${3:-}
YOSYS=${YOSYS:-yosys}
YOSYS_CONFIG=${YOSYS_CONFIG:-yosys-config}
if [ -z "${YOSYS_ARGS+set}" ]; then  # as run-lint.sh
  if "$YOSYS" -p 'help read_slang' 2>/dev/null | grep -q 'read_slang \['; then
    YOSYS_ARGS=""
  else
    YOSYS_ARGS="-m slang"
  fi
fi
PYTHON=${PYTHON:-python3}
# eduSOC_top includes the firmware image and reads the generated CSR from
# 5.build, which copies of 2.rtl do not have: the core's tops by default
# (not eduSOC_top, with or without FCAPZ)
TOPS=$(echo ${LEQ_TOPS:-$(echo $LINT_TOPS | tr ' ' '\n' | grep -v -E '^eduSOC_top$|^edusoc_fcapz:')})
# the work directory goes when the run passes; when the run fails or is
# stopped, it stays and its path is printed
LEQ_PASSED=0
leq_leave() {
  if [ $LEQ_PASSED = 1 ]; then rm -rf "$W"
  else echo "run-leq: work directory kept: $W"; fi
}
W=$(mktemp -d); cd "$W"
trap leq_leave EXIT
trap 'echo; echo "run-leq: stopped"; exit 130' INT TERM

D=$("$YOSYS_CONFIG" --datdir)
: > bb.sv
if [ -n "${XILINX_PRIMS// /}" ]; then
  "$PYTHON" "$HERE/gen_xilinx_bb.py" "$D/xilinx" bb.x.sv $XILINX_PRIMS >/dev/null
  cat bb.x.sv >> bb.sv
fi
if [ -n "${GOWIN_PRIMS// /}" ]; then
  "$PYTHON" "$HERE/gen_gowin_bb.py" "$D/gowin" "$GOWIN_FAMILY" bb.g.sv $GOWIN_PRIMS >/dev/null
  cat bb.g.sv >> bb.sv
fi
PRIMS="$XILINX_PRIMS $GOWIN_PRIMS"

files() {  # $1 = 2.rtl dir, $2 = gold|gate; the files of $TOP
  local s=$HERE/sources.sh
  [ "$2" = gold ] && s=${GOLD_SOURCES:-$s}
  ( . "$s"
    echo bb.sv $(top_rtl "$1" "$TOP" | tr '\n' ' ') )
}

prove() {  # the LEQ of one top ($TOP, parameters $PAR), in its own directory ($DIR)
mkdir -p "$W/$DIR"; cd "$W/$DIR"; cp "$W/bb.sv" .
READ="read_slang --allow-toplevel-iface-ports -D SYNTHESIS $PAR --top $TOP"
PREP="hierarchy -check -top $TOP; proc; flatten; memory -nomap; memory_map t:\$mem_v2 r:SIZE<=64 %i; async2sync"

REN=""
if [ -n "$MAP" ]; then   # rename gold objects to their gate names (skip names the gold already has)
  cat > names.ys <<EOF
$READ $(files $GOLD gold)
$PREP
tee -q -o names.txt select -list $TOP/w:* $TOP/c:*
EOF
  "$YOSYS" $YOSYS_ARGS -q names.ys >/dev/null
  sed "s|^$TOP/||" names.txt | sed -n "h; $MAP; G; s/\n/ /; p" |
    awk 'NR==FNR {have[$1]=1; next} $1!=$2 && substr($2,1,1)!="$" && !($1 in have) {print "rename \\" $2 " \\" $1}' \
        <(sed "s|^$TOP/||" names.txt) - > ren.ys
  echo "renamed: $(wc -l < ren.ys)"
  REN="cd $TOP; script ren.ys; cd .."
fi

EXTRA=""
[ -n "${LEQ_EXTRA:-}" ] && EXTRA="script $(cd "$(dirname "$LEQ_EXTRA")" && pwd)/$(basename "$LEQ_EXTRA")"

flat() {
  cat > eq.ys <<EOF
$READ $(files $GOLD gold)
$PREP
$REN
opt_clean; rename $TOP gold; design -stash gold
$READ $(files $GATE gate)
$PREP
opt_clean; rename $TOP gate; design -stash gate
design -copy-from gold -as gold gold
design -copy-from gate -as gate gate
equiv_make gold gate eq
hierarchy -top eq
$EXTRA
equiv_struct
equiv_simple -seq 3
equiv_induct -ignore-unknown-cells -seq 3
equiv_status
EOF
  rc=0
  "$YOSYS" $YOSYS_ARGS -q -l eq.log eq.ys >/dev/null || rc=$?
  grep -E "Found [0-9]+ .equiv|Of those cells|successfully proven|^ERROR" eq.log | tail -3
  grep "Unproven" eq.log | sed -E 's/.*: .([^ ]*)_gold.*/\1/; s/\[[0-9]+\]//g' | sort | uniq -c
  LOG=$PWD/eq.log
  # Pass only if Yosys got through equiv_status and proved every $equiv cell
  unproven=$(sed -nE 's/.*Of those cells [0-9]+ are proven and ([0-9]+) are unproven.*/\1/p' eq.log | tail -1)
  [ $rc -eq 0 ] && [ -n "$unproven" ] && [ "$unproven" -eq 0 ]
}

hier() {
  local HREAD="${READ/read_slang /read_slang --keep-hierarchy }"
  local HPREP="hierarchy -check -top $TOP; proc; memory -nomap; memory_map t:\$mem_v2 r:SIZE<=64 %i; async2sync; opt_clean"
  local EVERT='expose -evert c:* t:$* %d; opt_clean'
  local m mods
  for v in gold gate; do  # the modules, by their instance path names
    local d=$GOLD; [ $v = gate ] && d=$GATE
    "$YOSYS" $YOSYS_ARGS -q -p "$HREAD $(files $d $v); $HPREP; tee -q -o mods_$v.txt ls" >/dev/null
    sed -n 's/^  //p' mods_$v.txt | sort > mods_$v.lst
  done
  if ! cmp -s mods_gold.lst mods_gate.lst; then
    echo "modules only in gold or only in gate (the hierarchy changed; use LEQ_MODE=flat):"
    comm -3 mods_gold.lst mods_gate.lst | head -20
    return 1
  fi
  mods=$(grep -v -x -F -f <(printf '%s\n' $PRIMS) mods_gold.lst)
  {
    echo "$HREAD $(files $GOLD gold)"; echo "$HPREP"; echo "$EVERT"; echo "design -stash gold"
    echo "$HREAD $(files $GATE gate)"; echo "$HPREP"; echo "$EVERT"; echo "design -stash gate"
    for m in $mods; do
      echo "log LEQ-MODULE $m"
      echo "design -reset"
      echo "design -copy-from gold -as gold \\$m"
      echo "design -copy-from gate -as gate \\$m"
      echo "equiv_make gold gate eq"
      echo "hierarchy -top eq"
      echo "equiv_struct"
      echo "equiv_simple -seq 3"
      echo "equiv_induct -ignore-unknown-cells -seq 3"
      echo "equiv_status"
    done
  } > hier.ys
  rc=0
  "$YOSYS" $YOSYS_ARGS -q -l hier.log hier.ys >/dev/null || rc=$?
  # per module: proven, or its unproven signals
  awk '/LEQ-MODULE/ {m=$NF} /are unproven/ && !/ 0 are unproven/ {print "  " m ": " $0}
       /Unproven \$equiv/ {sub(/.*: /, ""); print "    " $0}' hier.log
  local n proven
  n=$(echo "$mods" | wc -l)
  proven=$(grep -c "Equivalence successfully proven" hier.log)
  echo "modules proven: $proven of $n"
  grep -m3 "^ERROR" hier.log || true
  LOG=$PWD/hier.log
  [ $rc -eq 0 ] && [ "$proven" -eq "$n" ]
}

LOG=""  # the log of the last proof tried, printed when it fails
MODE=${LEQ_MODE:-auto}
case $MODE in
  flat) flat && ok=1 || ok=0 ;;
  hier) hier && ok=1 || ok=0 ;;
  auto)
    if flat; then
      MODE=flat
      ok=1
    elif grep -q "No SAT model available for cell .*\$mem" eq.log; then
      echo "flat: failed, the design has memories: module by module"
      MODE=hier
      hier && ok=1 || ok=0
    else
      ok=0
    fi ;;
  *) echo "LEQ_MODE must be auto, flat or hier (got \"$MODE\")"; exit 2 ;;
esac
[ $ok -eq 1 ] || echo "log: ${LOG:-$PWD}"
RESULT="$RESULT
  $ENTRY: $([ $ok -eq 1 ] && echo PASS || echo FAILED) ($MODE)"
[ $ok -eq 1 ]
}

RESULT=""; fail=0
for ENTRY in $TOPS; do  # top[@NAME=VALUE,...]
  TOP=${ENTRY%%@*}
  PAR=""
  [[ $ENTRY == *@* ]] && PAR=$(echo "${ENTRY#*@}" | tr ',' '\n' | sed 's/^/-G /' | tr '\n' ' ')
  DIR=$(echo "$ENTRY" | tr -c 'A-Za-z0-9_\n' '_')
  echo "== $ENTRY"
  prove || fail=1
  cd "$W"
done
echo "LEQ:$RESULT"
if [ $fail -ne 0 ]; then
  echo "LEQ: FAILED"
  exit 1
fi
LEQ_PASSED=1
echo "LEQ: PASS"

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Ported from: wireguard-fpga (3.build/hw_build.openXC7), openPCIE (4.build)
# -----------------------------------------------------------------------------
