#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Regression tests for run-lint.sh (and one for run-leq.sh): each case runs it
# with a fake tool or a broken setup and checks that it fails, not passes.
# The lint workflow runs them. Run from any directory:
#   bash 6.build/hw_build.lint/tests/run-tests.sh
# Requires bash, awk, grep, flock, stat, readlink and python3 (run-lint uses them).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
LINT="$HERE/../run-lint.sh"
REPO=$(cd "$HERE/../../.." && pwd)
BASE=$(mktemp -d /tmp/run-lint-tests.XXXXXX) || exit 1
PASS=0
FAIL=0
SKIP=0
REAL_AWK=$(command -v awk)
trap 'rm -rf "$BASE"' EXIT

pass() { PASS=$((PASS + 1)); echo "ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "FAIL $1"; shift; for line in "$@"; do echo "     $line"; done; }
skip() { SKIP=$((SKIP + 1)); echo "skip $1 ($2)"; }

new_work() { rm -rf "$1"; mkdir -p "$1"; }
mark_work() { new_work "$1"; printf '%s\n' "run-lint.sh work directory v1" > "$1/.run-lint-work"; }

# fake tools
F="$BASE/fixtures"
mkdir -p "$F"
cat > "$F/verible-style" <<'EOF'
#!/bin/bash
printf '%s\n' "2.rtl/2.eduBOS5/edubos5.sv:10:3-8: A fixture style finding [Style: test] [line-length]"
exit 1
EOF
cat > "$F/verible-ok" <<'EOF'
#!/bin/bash
exit 0
EOF
cat > "$F/verible-message" <<'EOF'
#!/bin/bash
printf '%s\n' "startup failed"
exit 0
EOF
cat > "$F/verible-rc2" <<'EOF'
#!/bin/bash
printf '%s\n' "2.rtl/2.eduBOS5/edubos5.sv:10:3-8: A fixture style finding [Style: test] [line-length]"
exit 2
EOF
cat > "$F/verible-slow" <<'EOF'
#!/bin/bash
sleep 2
printf '%s\n' "2.rtl/2.eduBOS5/edubos5.sv:10:3-8: A fixture style finding [Style: test] [line-length]"
exit 1
EOF
cat > "$F/vl-exit3" <<'EOF'
#!/bin/bash
printf '%s\n' "%Warning: fixture verilator finding"
exit 3
EOF
chmod +x "$F"/*

mkdir -p "$BASE/bin"
cat > "$BASE/bin/awk" <<EOF
#!/bin/bash
# fails found()'s dedup only (awk '!seen[\$0]++'), not the file-list awk
[ "\$*" = '!seen[\$0]++' ] && exit 1
exec "$REAL_AWK" "\$@"
EOF
chmod +x "$BASE/bin/awk"

run_case() {  # name expected work command...
  local name=$1 expected=$2 work=$3
  shift 3
  ( cd "$REPO" && LINT_WORK="$work" "$@" ) > "$BASE/$name.log" 2>&1
  local rc=$?
  if [ "$rc" -eq "$expected" ]; then
    pass "$name"
  else
    fail "$name" "expected exit $expected, got $rc" "$(tail -3 "$BASE/$name.log")"
  fi
}

expect_log() {  # name pattern
  if grep -qE "$2" "$BASE/$1.log"; then pass "$1-log"; else fail "$1-log" "missing /$2/"; fi
}

# D1
W="$BASE/w/D1"; new_work "$W"
run_case D1-skip 1 "$W" env VERIBLE=/nonexistent bash "$LINT" verible
run_case D1-partial 0 "$W" env -u CI LINT_ALLOW_SKIP=1 VERIBLE=/nonexistent bash "$LINT" verible
run_case D1-ci 1 "$W" env CI=true LINT_ALLOW_SKIP=1 VERIBLE=/nonexistent bash "$LINT" verible

# D2a / D2b / trailing-regex
printf 'verible   \n' > "$BASE/waiver-space"
printf 'verible\n' > "$BASE/waiver-bare"
printf 'verible [\n' > "$BASE/waiver-bad-regex"
printf 'verible line-length] \n' > "$BASE/waiver-trailing-space"
W="$BASE/w/D2a-space"; new_work "$W"
run_case D2a-space 1 "$W" env LINT_WAIVERS="$BASE/waiver-space" VERIBLE="$F/verible-style" bash "$LINT" verible
W="$BASE/w/D2a-bare"; new_work "$W"
run_case D2a-bare 1 "$W" env LINT_WAIVERS="$BASE/waiver-bare" VERIBLE="$F/verible-style" bash "$LINT" verible
W="$BASE/w/D2b"; new_work "$W"
run_case D2b 1 "$W" env LINT_WAIVERS="$BASE/waiver-bad-regex" VERIBLE="$F/verible-style" bash "$LINT" verible
W="$BASE/w/trailing"; new_work "$W"
run_case D2-trailing 1 "$W" env LINT_WAIVERS="$BASE/waiver-trailing-space" VERIBLE="$F/verible-style" bash "$LINT" verible

# D4
W="$BASE/w/D4"; new_work "$W"
run_case D4-nonfinding 1 "$W" env VERIBLE="$F/verible-message" bash "$LINT" verible
run_case D4-rc2 1 "$W" env VERIBLE="$F/verible-rc2" bash "$LINT" verible

# High: output collision / processing failure
W="$BASE/w/all-dir"; mark_work "$W"; mkdir "$W/verible.all"
run_case false-green-all-dir 2 "$W" env VERIBLE="$F/verible-ok" bash "$LINT" verible
W="$BASE/w/awk-fail"; new_work "$W"
run_case false-green-awk 1 "$W" env PATH="$BASE/bin:$PATH" VERIBLE="$F/verible-style" bash "$LINT" verible
expect_log false-green-awk 'FAILED|cannot write'

# High: symlinks / marker / input collision
W="$BASE/w/symlink"; mark_work "$W"
OUT="$BASE/outside-verible.log"; printf 'sentinel\n' > "$OUT"
ln -s "$OUT" "$W/verible.log"
run_case symlink-log 0 "$W" env VERIBLE="$F/verible-ok" bash "$LINT" verible
if [ "$(cat "$OUT")" = "sentinel" ]; then pass "symlink-outside-preserved"; else fail "symlink-outside-preserved" "outside file changed"; fi

W="$BASE/w/out-symlink"; mark_work "$W"
for out in reset init ram iob strobe; do
  OUT="$BASE/outside-$out.out"; printf 'sentinel\n' > "$OUT"; ln -s "$OUT" "$W/$out.out"
done
run_case out-symlink-cleanup 0 "$W" env VERIBLE="$F/verible-ok" bash "$LINT" verible
for out in reset init ram iob strobe; do
  if [ "$(cat "$BASE/outside-$out.out")" = "sentinel" ] && [ ! -e "$W/$out.out" ] && [ ! -L "$W/$out.out" ]; then
    pass "out-symlink-$out-cleaned"
  else
    fail "out-symlink-$out-cleaned" "outside target changed or stale symlink remains"
  fi
done

W="$BASE/w/marker"; new_work "$W"; printf 'foreign\n' > "$W/.run-lint-work"; printf 'keep\n' > "$W/bld"
run_case marker-wrong 2 "$W" env VERIBLE="$F/verible-ok" bash "$LINT" verible
if [ "$(cat "$W/bld")" = "keep" ]; then pass "marker-sentinel-preserved"; else fail "marker-sentinel-preserved" "bld sentinel changed"; fi

W="$BASE/w/waiver-inside"; mark_work "$W"; printf 'keep\n' > "$W/verible.waivers"
run_case waiver-inside 2 "$W" env LINT_WAIVERS="$W/verible.waivers" VERIBLE="$F/verible-ok" bash "$LINT" verible
if [ "$(cat "$W/verible.waivers")" = "keep" ]; then pass "waiver-inside-preserved"; else fail "waiver-inside-preserved" "waiver file changed"; fi

REAL="$BASE/w/link-real"; mark_work "$REAL"
LINK="$BASE/w/link"; rm -f "$LINK"; ln -s "$REAL" "$LINK"
printf 'verible line-length\n' > "$REAL/verible.waivers"
run_case waiver-via-work-symlink 2 "$LINK" env LINT_WAIVERS="$LINK/verible.waivers" VERIBLE="$F/verible-ok" bash "$LINT" verible
expect_log waiver-via-work-symlink 'outside LINT_WORK'
if [ "$(cat "$REAL/verible.waivers")" = "verible line-length" ]; then
  pass "waiver-via-work-symlink-preserved"
else
  fail "waiver-via-work-symlink-preserved" "selected waiver was changed"
fi

# Empty lists / missing input
W="$BASE/w/empty-phase"; new_work "$W"
run_case empty-phase 2 "$W" bash "$LINT" " "
W="$BASE/w/blank-top"; new_work "$W"
run_case blank-top 2 "$W" env LINT_TOPS=" " VERIBLE="$F/verible-ok" bash "$LINT" verible
W="$BASE/w/missing-waiver"; new_work "$W"
run_case missing-waiver 2 "$W" env LINT_WAIVERS="$BASE/does-not-exist" VERIBLE="$F/verible-ok" bash "$LINT" verible

# Applicability precedes tool availability
W="$BASE/w/na-missing"; new_work "$W"
run_case na-missing-yosys 0 "$W" env VIEW=sim YOSYS=/nonexistent bash "$LINT" yosys reset init ram iob strobe checkrtl

# D6
W="$BASE/w/foreign"; new_work "$W"; printf 'keep\n' > "$W/notes.txt"
run_case D6-foreign 2 "$W" env VERIBLE="$F/verible-ok" bash "$LINT" verible
if [ "$(cat "$W/notes.txt")" = "keep" ]; then pass "D6-foreign-preserved"; else fail "D6-foreign-preserved" "notes file changed"; fi

W="$BASE/w/concurrent"; new_work "$W"
( cd "$REPO" && LINT_WORK="$W" VERIBLE="$F/verible-slow" bash "$LINT" verible ) > "$BASE/concurrent-first.log" 2>&1 &
FIRST=$!
sleep 1
( cd "$REPO" && LINT_WORK="$W" VERIBLE="$F/verible-ok" bash "$LINT" verible ) > "$BASE/concurrent-second.log" 2>&1
SECOND=$?
wait "$FIRST"
if [ "$SECOND" -eq 2 ]; then pass "D6-concurrent"; else fail "D6-concurrent" "expected second exit 2, got $SECOND"; fi
expect_log concurrent-second 'in use'

# Relative waiver is resolved before cd; keep the file entirely in the temp dir.
REL="$BASE/relative"; mkdir -p "$REL"; printf 'verible line-length\n' > "$REL/waivers.txt"
W="$BASE/w/relative"; new_work "$W"
( cd "$REL" && LINT_WORK="$W" LINT_WAIVERS=waivers.txt VERIBLE="$F/verible-style" bash "$LINT" verible ) > "$BASE/relative-waiver.log" 2>&1
if [ $? -eq 0 ]; then pass "relative-waiver"; else fail "relative-waiver" "expected exit 0"; fi

W="$BASE/w/reuse"; new_work "$W"
run_case reuse-first 0 "$W" env VERIBLE="$F/verible-ok" bash "$LINT" verible
run_case reuse-second 0 "$W" env VERIBLE="$F/verible-ok" bash "$LINT" verible

# run-lint-iob.py on a pad buffer (Gowin IOBUF): pad, enable, data in.
# Pin a: its enable flop also feeds logic (a finding); its input goes into a
# flop (fine). Pin b: its enable flop drives the pin only (fine); its input
# goes into logic first (a finding). Both outputs are a constant 0
cat > "$BASE/iob-iobuf.json" <<'EOF'
{"modules": {"top": {"attributes": {"top": 1, "src": "top.sv:1"},
 "ports": {"a": {"direction": "inout", "bits": [2]}, "b": {"direction": "inout", "bits": [3]},
           "clk": {"direction": "input", "bits": [4]}},
 "cells": {
  "buf_a": {"type": "IOBUF", "port_directions": {"I": "input", "OEN": "input", "O": "output", "IO": "inout"},
            "connections": {"I": ["0"], "OEN": [10], "O": [11], "IO": [2]}},
  "buf_b": {"type": "IOBUF", "port_directions": {"I": "input", "OEN": "input", "O": "output", "IO": "inout"},
            "connections": {"I": ["0"], "OEN": [20], "O": [21], "IO": [3]}},
  "en_a": {"type": "$dff", "attributes": {"src": "top.sv:10"}, "port_directions": {"CLK": "input", "D": "input", "Q": "output"},
           "connections": {"CLK": [4], "D": [12], "Q": [10]}},
  "use_a": {"type": "$not", "attributes": {"src": "top.sv:11"}, "port_directions": {"A": "input", "Y": "output"},
            "connections": {"A": [10], "Y": [12]}},
  "in_a": {"type": "$dff", "attributes": {"src": "top.sv:12"}, "port_directions": {"CLK": "input", "D": "input", "Q": "output"},
           "connections": {"CLK": [4], "D": [11], "Q": [13]}},
  "en_b": {"type": "$dff", "attributes": {"src": "top.sv:20"}, "port_directions": {"CLK": "input", "D": "input", "Q": "output"},
           "connections": {"CLK": [4], "D": [13], "Q": [20]}},
  "use_b": {"type": "$not", "attributes": {"src": "top.sv:21"}, "port_directions": {"A": "input", "Y": "output"},
            "connections": {"A": [21], "Y": [22]}}
 }}}}
EOF
python3 "$HERE/../../../qa-kit/lint/run-lint-iob.py" "$BASE/iob-iobuf.json" > "$BASE/iob-iobuf.out" 2>&1
want="top.sv:10: 'a' inout, enable (buf_a.OEN): its flop en_a also drives 1 cell(s) inside; an IOB flop drives the pin only
top.sv:21: 'b' inout, data in (buf_b.O): no flop takes it directly; first cell \$not (use_b.A)"
if [ "$(cat "$BASE/iob-iobuf.out")" = "$want" ]; then
  pass "iob-iobuf"
else
  fail "iob-iobuf" "got:" "$(cat "$BASE/iob-iobuf.out")" "want:" "$want"
fi

# run-lint-ram.py, memory sizes: depth decides, LUT RAM up to 64 words on
# Gowin and 256 on Xilinx. Gowin: 64x19 in LUT RAM (fine), 65x8 in LUT RAM
# (deep: a finding), 64x200 in block RAM (shallow, however wide: a finding).
# Xilinx: 128x32 in LUT RAM (fine), 257x8 in LUT RAM (a finding). A 1024x8
# ROM in block RAM, and a 32x32 one in block RAM with no LUT RAM candidate
# (GateMate): fine
cat > "$BASE/ram-size.log" <<'EOF'
Memory top.g64 mapping candidates (post-geometry):
- $__GOWIN_LUTRAM_:
  - cost: 40.000000
- $__GOWIN_SDP_:
  - cost: 10.000000
mapping memory top.g64 via $__GOWIN_LUTRAM_
Memory top.g65 mapping candidates (post-geometry):
- $__GOWIN_LUTRAM_:
  - cost: 60.000000
- $__GOWIN_SDP_:
  - cost: 10.000000
mapping memory top.g65 via $__GOWIN_LUTRAM_
Memory top.wide mapping candidates (post-geometry):
- $__GOWIN_LUTRAM_:
  - cost: 400.000000
- $__GOWIN_SDP_:
  - cost: 70.000000
mapping memory top.wide via $__GOWIN_SDP_
Memory top.x128 mapping candidates (post-geometry):
- $__XILINX_LUTRAM_SDP_:
  - cost: 64.000000
- $__XILINX_BLOCKRAM_:
  - cost: 70.000000
mapping memory top.x128 via $__XILINX_LUTRAM_SDP_
Memory top.x257 mapping candidates (post-geometry):
- $__XILINX_LUTRAM_SDP_:
  - cost: 40.000000
- $__XILINX_BLOCKRAM_:
  - cost: 70.000000
mapping memory top.x257 via $__XILINX_LUTRAM_SDP_
Memory top.cc_rf mapping candidates (post-geometry):
- $__CC_BRAM_SDP_:
  - cost: 10.000000
mapping memory top.cc_rf via $__CC_BRAM_SDP_
Memory top.$auto$proc_rom.cc:155:do_switch$6 mapping candidates (post-geometry):
- $__GOWIN_SP_:
  - cost: 20.000000
mapping memory top.$auto$proc_rom.cc:155:do_switch$6 via $__GOWIN_SP_
EOF
cat > "$BASE/ram-size.json" <<'EOF'
{"modules": {"top": {"attributes": {"top": 1}, "cells": {
 "r1": {"type": "$memrd_v2", "parameters": {"MEMID": "\\g64"}, "attributes": {"src": "top.sv:10.3-10.9"}},
 "r2": {"type": "$memrd_v2", "parameters": {"MEMID": "\\g65"}, "attributes": {"src": "top.sv:20.3-20.9"}},
 "r3": {"type": "$memrd_v2", "parameters": {"MEMID": "\\wide"}, "attributes": {"src": "top.sv:30.3-30.9"}},
 "r4": {"type": "$memrd_v2", "parameters": {"MEMID": "\\x128"}, "attributes": {"src": "top.sv:60.3-60.9"}},
 "r5": {"type": "$memrd_v2", "parameters": {"MEMID": "\\x257"}, "attributes": {"src": "top.sv:70.3-70.9"}}
 }}}}
EOF
mem_cell() {  # src memid depth width
  printf '  attribute \\src "%s"\n  cell $mem_v2 $m  # \\x\n    parameter \\MEMID "%s"\n    parameter \\WIDTH %s\n    parameter \\SIZE %s\n  end\n' "$1" "$2" "$4" "$3"
}
{ mem_cell top.sv:9.15 '\\g64' 64 19; mem_cell top.sv:19.15 '\\g65' 65 8
  mem_cell top.sv:29.15 '\\wide' 64 200; mem_cell top.sv:49.15 '\\cc_rf' 32 32
  mem_cell top.sv:59.15 '\\x128' 128 32; mem_cell top.sv:69.15 '\\x257' 257 8
  mem_cell 'top.sv:40.5-60.12' '$auto$proc_rom.cc:155:do_switch$6' 1024 8
} > "$BASE/ram-size.mem"
python3 "$HERE/../../../qa-kit/lint/run-lint-ram.py" "$BASE/ram-size.log" "$BASE/ram-size.json" "$BASE/ram-size.mem" > "$BASE/ram-size.out" 2>&1
want="top.sv:20: memory top.g65 (65x8) mapped to \$__GOWIN_LUTRAM_: deep memory in LUT RAM: use block RAM
top.sv:30: memory top.wide (64x200) mapped to \$__GOWIN_SDP_: shallow memory in block RAM: use LUT RAM
top.sv:70: memory top.x257 (257x8) mapped to \$__XILINX_LUTRAM_SDP_: deep memory in LUT RAM: use block RAM"
if [ "$(cat "$BASE/ram-size.out")" = "$want" ]; then
  pass "ram-size"
else
  fail "ram-size" "got:" "$(cat "$BASE/ram-size.out")" "want:" "$want"
fi

# check-gowin-ram.py: a Gowin netlist against Yosys. A 64x19 memory Gowin put
# in an SDPB, Yosys in LUT RAM (a finding, and shallow: rule LUTRAM); a 1024x8
# one Gowin put in a DPB, Yosys in flops (a finding); a FIFO in LUT RAM on
# both (fine); a case ROM in a pROM on both (fine; the dump escapes its
# name's backslash, the log does not); a shift register in a RAM16 (a note);
# a ROM in Gowin's ROM16 LUTs that Yosys made logic of too (a note).
# Then both waived
cat > "$BASE/gw.vg" <<'EOF'
module ph (clk);
  input clk;
  SDPB acc_acc_0_0_s (
    .CLKA(clk)
  );
endmodule
module sine_rom (clk);
  input clk;
  pROM q_0_s1 (
    .CLK(clk)
  );
endmodule
module top (clk);
  input clk;
  sine_rom u_rom (
    .clk(clk)
  );
  ph u_ph (
    .clk(clk)
  );
  DPB dm_dm_0_0_s (
    .CLKA(clk)
  );
  RAM16SDP4 fifo_fifo_0_0_s (
    .CLK(clk)
  );
  RAM16SDP4 \out[2]_0_s1 (
    .CLK(clk)
  );
  ROM16 n148_n148_0_1_s (
    .AD(clk)
  );
endmodule
EOF
printf '%s\n' 'mapping memory top.u_ph.acc via $__GOWIN_LUTRAM_' \
  'using FF mapping for memory top.dm' 'mapping memory top.fifo via $__GOWIN_LUTRAM_' \
  'mapping memory top.$flatten\u_rom.$auto$proc_rom.cc:155:do_switch$1 via $__GOWIN_SP_' > "$BASE/gw.log"
{ mem_cell top.sv:9.15 '\\dm' 1024 8; mem_cell top.sv:19.15 '\\u_ph.acc' 64 19
  mem_cell top.sv:29.15 '\\fifo' 16 8
  mem_cell '2.rtl/1.lib/audio/sine_rom.sv:30.5-287.12' '$flatten\\u_rom.$auto$proc_rom.cc:155:do_switch$1' 256 15
} > "$BASE/gw.mem"
: > "$BASE/gw.none"
GW=(python3 "$HERE/../check-gowin-ram.py" --vg "$BASE/gw.vg" --ylog "$BASE/gw.log" --ymem "$BASE/gw.mem")
"${GW[@]}" --waivers "$BASE/gw.none" > "$BASE/gw.out" 2>&1
rc=$?
want="  note: out[2]: Gowin RAM16SDP4 with no RTL memory (a shift register or logic)
  note: n148: Gowin logic (1 ROM16), Yosys logic
top.sv:9: memory dm (1024x8): Gowin BSRAM, Yosys logic
top.sv:19: memory u_ph.acc (64x19): Gowin BSRAM, Yosys LUTRAM, rule LUTRAM"
if [ $rc -eq 1 ] && [ "$(cat "$BASE/gw.out")" = "$want" ]; then
  pass "gowin-ram"
else
  fail "gowin-ram" "exit $rc, want 1; got:" "$(cat "$BASE/gw.out")" "want:" "$want"
fi
printf '%s\n' '# fixture' 'gowin-ram memory (dm|u_ph\.acc) \(' > "$BASE/gw.waive"
if "${GW[@]}" --waivers "$BASE/gw.waive" > "$BASE/gw-waived.out" 2>&1; then
  pass "gowin-ram-waived"
else
  fail "gowin-ram-waived" "$(cat "$BASE/gw-waived.out")"
fi

# check-gowin-ram.py, counts: a 256x32 RAM with a byte write enable that
# Gowin splits into 4 SDPB, one a byte lane, where Yosys and the geometry need
# 1 (a finding, with the byte-lane hint); a 1024x36 one in 3 SDPB, Yosys and
# the minimum 2 (a finding); a 256x30 one with whole-word writes in 1 (fine); a
# 16x8 LUT RAM in 3 RAM16, Yosys 2 (a note). Then the same build unsplit: clean
mem_port() {  # src memid depth width wr_en
  printf '  attribute \\src "%s"\n  cell $mem_v2 $m  # \\x\n    parameter \\MEMID "%s"\n    parameter \\WIDTH %s\n    parameter \\SIZE %s\n    parameter \\RD_PORTS 1\n    parameter \\WR_PORTS 1\n    connect \\WR_EN %s\n  end\n' "$1" "$2" "$4" "$3" "$5"
}
rep() { for _ in $(seq "$1"); do printf ' %s' "$2"; done; }  # n token
vg_cell() { printf '  %s %s (\n    .clk(clk)\n  );\n' "$1" "$2"; }  # type name
gw_count_vg() {  # split|whole, cells of big, of fifo
  printf 'module regs (clk);\n  input clk;\n'
  if [ "$1" = split ]; then  # Gowin's names: mem_<lane>, each a memory
    for i in 0 1 2 3; do vg_cell SDPB "mem_${i}_mem_${i}_0_0_s"; done
  else
    vg_cell SDPB mem_mem_0_0_s
  fi
  printf 'endmodule\nmodule top (clk);\n  input clk;\n'
  vg_cell regs u_regs
  for i in $(seq 0 $(($2 - 1))); do vg_cell SDPB "big_big_0_${i}_s"; done
  vg_cell SDPB st_st_0_0_s
  for i in $(seq 0 $(($3 - 1))); do vg_cell RAM16SDP4 "fifo_fifo_0_${i}_s"; done
  printf 'endmodule\n'
}
gw_count_vg split 3 3 > "$BASE/gwc.vg"
gw_count_vg whole 2 2 > "$BASE/gwc-clean.vg"
printf '%s\n' 'mapping memory top.u_regs.mem via $__GOWIN_SDP_' \
  'mapping memory top.big via $__GOWIN_SDP_' 'mapping memory top.st via $__GOWIN_SDP_' \
  'mapping memory top.fifo via $__GOWIN_LUTRAM_' > "$BASE/gwc.log"
# WR_EN as the dump writes it: MSB first, the public names again after a #
be="$(rep 8 '$we [3]')$(rep 8 '$we [2]')$(rep 8 '$we [1]')$(rep 8 '$we [0]')"
{ mem_port regs.sv:9.15 '\\u_regs.mem' 256 32 "{$be }  # {$(rep 32 '\\we [0]') }"
  mem_port top.sv:19.15 '\\big' 1024 36 "36'$(printf '1%.0s' $(seq 36))"
  mem_port top.sv:29.15 '\\st' 256 30 "{$(rep 30 '$w [0]') }"
  mem_port top.sv:39.15 '\\fifo' 16 8 '$f [0]'
} > "$BASE/gwc.mem"
printf '%s\n' '@RAM16SDP4' 'top/fifo.0.0' 'top/fifo.0.1' '@SDPX9B' 'top/\u_regs.mem.0.0' \
  'top/big.0.0' 'top/big.0.1' 'top/st.0.0' > "$BASE/gwc.cells"
GWC=(python3 "$HERE/../check-gowin-ram.py" --ylog "$BASE/gwc.log" --ymem "$BASE/gwc.mem"
     --ycells "$BASE/gwc.cells" --waivers "$BASE/gw.none")
"${GWC[@]}" --vg "$BASE/gwc.vg" > "$BASE/gwc.out" 2>&1
rc=$?
want="  block RAMs: Gowin 8, Yosys 4; RAM16: Gowin 3, Yosys 2
  note: top.sv:39: memory fifo (16x8): Gowin 3 RAM16, Yosys 2
top.sv:19: memory big (1024x36): Gowin 3 block RAMs, Yosys 2, minimum 2
regs.sv:9: memory u_regs.mem (256x32): Gowin 4 block RAMs, Yosys 1, minimum 1; 4 write lanes (byte enables), a block RAM each: write whole words (read-modify-write) or give it a real clock enable"
if [ $rc -eq 1 ] && [ "$(cat "$BASE/gwc.out")" = "$want" ]; then
  pass "gowin-ram-count"
else
  fail "gowin-ram-count" "exit $rc, want 1; got:" "$(cat "$BASE/gwc.out")" "want:" "$want"
fi
want="  block RAMs: Gowin 4, Yosys 4; RAM16: Gowin 2, Yosys 2"
if "${GWC[@]}" --vg "$BASE/gwc-clean.vg" > "$BASE/gwc-clean.out" 2>&1 \
   && [ "$(cat "$BASE/gwc-clean.out")" = "$want" ]; then
  pass "gowin-ram-count-clean"
else
  fail "gowin-ram-count-clean" "got:" "$(cat "$BASE/gwc-clean.out")" "want:" "$want"
fi

# Optional: real-tool-dependent checks
if command -v yosys-config >/dev/null 2>&1 && command -v yosys >/dev/null 2>&1; then
  W="$BASE/w/D3"; new_work "$W"
  run_case D3-exit3 1 "$W" env VERILATOR="$F/vl-exit3" bash "$LINT" verilator
  expect_log D3-exit3 'FAILED.*exit 3'

  # an eduBOS5 with no logic: nothing to compare must fail, not pass
  G="$BASE/leq/g/2.rtl"; H="$BASE/leq/h/2.rtl"; rm -rf "$BASE/leq"
  mkdir -p "$G/2.eduBOS5" "$BASE/tmp"
  printf 'package edubos5_pkg;\nendpackage\n' > "$G/2.eduBOS5/edubos5_pkg.sv"
  printf 'module edubos5_rf;\nendmodule\n' > "$G/2.eduBOS5/edubos5_rf.sv"
  printf 'module edubos5_alu;\nendmodule\n' > "$G/2.eduBOS5/edubos5_alu.sv"
  printf 'module edubos5 (input logic a);\nendmodule\n' > "$G/2.eduBOS5/edubos5.sv"
  mkdir -p "$BASE/leq/h"; cp -r "$G" "$H"
  ( cd "$REPO" && TMPDIR="$BASE/tmp" LEQ_TOPS=edubos5 bash "$HERE/../run-leq.sh" "$G" "$H" ) > "$BASE/D7-empty-leq.log" 2>&1
  if [ $? -eq 1 ]; then pass "D7-empty-leq"; else fail "D7-empty-leq" "expected exit 1"; fi
  expect_log D7-empty-leq 'No .equiv cells found|LEQ: FAILED'

  # run-lint-init.py: an output port initializer, a variable initializer and
  # an initial block are findings; ROM contents ($readmemh, an array
  # initializer), a net declaration and automatic locals are not
  I="$BASE/init"; mkdir -p "$I"
  cat > "$I/plant.sv" <<'EOF'
module plant (input logic clk, input logic rst, input logic [3:0] a,
              output logic q = 1'b0, output logic [7:0] d, output logic [3:0] fo);
  logic [3:0] cnt = '0;
  logic       flag;
  logic [3:0] ok;
  logic [7:0] rom [16];
  logic [7:0] rom2 [4] = '{8'h1, 8'h2, 8'h3, 8'h4};
  wire  [3:0] w = a + 4'd1;
  initial flag = 1'b1;
  initial $readmemh("rom.hex", rom);
  function automatic logic [3:0] f(input logic [3:0] x);
    logic [3:0] t = 4'd1;
    return t + x;
  endfunction
  always @(posedge clk) begin
    cnt  <= cnt + 4'd1;
    q    <= cnt[3];
    flag <= ~flag;
    if (rst) ok <= '0; else ok <= w;
    d    <= rom[cnt] ^ rom2[cnt[1:0]];
  end
  always_comb begin
    automatic logic [3:0] u = 4'd2;
    fo = f(u ^ ok);
  end
endmodule
EOF
  printf '00\n01\n' > "$I/rom.hex"
  SLANG_M=""; yosys -p 'help read_slang' 2>/dev/null | grep -q 'read_slang \[' || SLANG_M="-m slang"
  ( cd "$I" && yosys $SLANG_M -q -p 'read_slang --top plant plant.sv; hierarchy -top plant; proc; write_json plant.json' &&
    python3 "$HERE/../../../qa-kit/lint/run-lint-init.py" plant.json ) > "$I/init.out" 2>&1
  want="plant.sv:2: 'q' output port has an initial value (initializer or initial block): give it a reset
plant.sv:3: 'cnt' signal has an initial value (initializer or initial block): give it a reset
plant.sv:4: 'flag' signal has an initial value (initializer or initial block): give it a reset"
  if [ "$(cat "$I/init.out")" = "$want" ]; then
    pass "init-plant"
  else
    fail "init-plant" "got:" "$(cat "$I/init.out")" "want:" "$want"
  fi

  # run-lint-strobe.py: a tick from a flop (also through a port), a top
  # input and a product at the point of use are fine (plant_ok). A tick
  # from a compare, a named product and a clock enable from logic are
  # findings (plant_bad); a counter of ticks is no tick
  S="$BASE/strobe"; mkdir -p "$S"
  cat > "$S/plant.sv" <<'EOF'
module sub (input logic clk, input logic rst_n, input logic tick, output logic [3:0] n);
  always_ff @(negedge rst_n or posedge clk)
    if (!rst_n) n <= '0; else if (tick) n <= n + 4'd1;
endmodule
module plant_ok (input logic clk, input logic rst_n, input logic run, input logic ext_stb,
                 output logic [3:0] n1, output logic [3:0] n2, output logic [3:0] n3);
  logic [3:0] tick_cnt;
  logic       tick_1us;
  always_ff @(negedge rst_n or posedge clk)
    if (!rst_n) begin tick_cnt <= '0; tick_1us <= 1'b0; n3 <= '0; end
    else begin
      tick_cnt <= (tick_cnt == 4'd9) ? '0 : tick_cnt + 4'd1;
      tick_1us <= tick_cnt == 4'd8;
      if (tick_1us & run) n3 <= n3 + 4'd1;
    end
  sub u1 (.clk, .rst_n, .tick(tick_1us), .n(n1));
  sub u2 (.clk, .rst_n, .tick(ext_stb), .n(n2));
endmodule
module plant_bad (input logic clk, input logic rst_n, input logic run, input logic stall,
                  output logic [3:0] n1, output logic [3:0] n2, output logic [3:0] n3);
  logic [3:0] tick_cnt;
  logic       bad_tick, tick_run, mul_ce;
  always_ff @(negedge rst_n or posedge clk)
    if (!rst_n) tick_cnt <= '0; else tick_cnt <= bad_tick ? '0 : tick_cnt + 4'd1;
  assign bad_tick = tick_cnt == 4'd9;
  assign tick_run = bad_tick & run;
  assign mul_ce   = ~stall;
  sub u1 (.clk, .rst_n, .tick(bad_tick), .n(n1));
  sub u2 (.clk, .rst_n, .tick(tick_run), .n(n2));
  sub u3 (.clk, .rst_n, .tick(mul_ce), .n(n3));
endmodule
EOF
  for p in plant_ok plant_bad; do
    ( cd "$S" && yosys $SLANG_M -q -p "read_slang --top $p plant.sv; hierarchy -top $p; proc; flatten; \
        opt_expr; opt_clean; opt_dff; opt_clean; write_json $p.json" &&
      python3 "$HERE/../../../qa-kit/lint/run-lint-strobe.py" $p.json ) > "$S/$p.out" 2>&1
  done
  if [ -f "$S/plant_ok.json" ] && [ ! -s "$S/plant_ok.out" ]; then
    pass "strobe-ok"
  else
    fail "strobe-ok" "got:" "$(cat "$S/plant_ok.out")" "want nothing"
  fi
  want="plant.sv:25: 'bad_tick' tick or strobe: driven by \$eq, not a flop
plant.sv:26: 'tick_run' tick or strobe: driven by \$and, not a flop
plant.sv:27: 'mul_ce' clock enable: driven by \$not, not a flop"
  if [ "$(cat "$S/plant_bad.out")" = "$want" ]; then
    pass "strobe-bad"
  else
    fail "strobe-bad" "got:" "$(cat "$S/plant_bad.out")" "want:" "$want"
  fi
else
  skip D3-exit3 "yosys-config/yosys not on PATH"
  skip D7-empty-leq "yosys not on PATH"
  skip init-plant "yosys not on PATH"
  skip strobe-ok "yosys not on PATH"
  skip strobe-bad "yosys not on PATH"
fi

echo "PASS=$PASS FAIL=$FAIL SKIP=$SKIP"
[ "$FAIL" -eq 0 ]
