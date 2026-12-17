#!/bin/bash
#==========================================================================
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Build a Gowin EDA project with open-source tools only, for the Tang Nano
# 20K (GW2AR-LV18QN88C8/I7): Yosys (read_slang, synth_gowin), nextpnr
# (nextpnr-himbaechel, the Gowin arch) and Apicula (gowin_pack).
#
#   usage:  run-apicula.sh <project.gprj> <top> [out_dir]
#
# The sources and pins come from the Gowin project (its file.verilog and
# file.cst entries), so both flows build the same files. Of its .sdc, only
# create_clock is kept; the PLL and CLKDIV outputs come from pll-clocks.py.
# nextpnr checks every clock against them.
#
# INC: include directories; DEFS: -D defines; PARAMS: NAME=VALUE overrides
# of the top's parameters (all three space-separated).
# SLANG_OPTS: more read_slang options (--ignore-assertions: a third-party
# core with SVA). SYNTH_OPTS: more synth_gowin options (-nowidelut). SEED:
# nextpnr's placer seed (default 1), so a build repeats; another can meet a
# tight clock.
# out_dir (default: build): <top>.json, <top>.pnr.json, <top>.fs (load it
# with openFPGALoader -b tangnano20k), the logs.
# It fails when synthesis, place and route or packing fails, or when a
# clock misses its frequency.
#
# Tools: the OSS CAD Suite (yosys with its slang plugin, nextpnr-himbaechel,
# gowin_pack) on PATH, or YOSYS, NEXTPNR, GOWIN_PACK set.
#==========================================================================
set -euo pipefail

[ $# -ge 2 ] || { sed -n '11p' "$0"; exit 2; }
GPRJ=$(realpath "$1"); TOP=$2; OUT=$(realpath -m "${3:-build}")
HERE=$(dirname "$(realpath "$0")")
YOSYS=${YOSYS:-yosys}; YOSYS_CONFIG=${YOSYS_CONFIG:-yosys-config}
NEXTPNR=${NEXTPNR:-nextpnr-himbaechel}; GOWIN_PACK=${GOWIN_PACK:-gowin_pack}
DEVICE=GW2AR-LV18QN88C8/I7; FAMILY=GW2A-18C

PDIR=$(dirname "$GPRJ")
files() { grep -o "<File path=\"[^\"]*\" type=\"$1\"" "$GPRJ" | sed 's/<File path="\([^"]*\)".*/\1/' |
          while read -r f; do realpath -m "$PDIR/$f"; done; }
SRC=$(files file.verilog); CST=$(files file.cst | head -1); SDC=$(files file.sdc | head -1)
[ -n "$SRC" ] || { echo "run-apicula.sh: no sources in $GPRJ"; exit 2; }
[ -n "$CST" ] || { echo "run-apicula.sh: no .cst in $GPRJ"; exit 2; }
mkdir -p "$OUT"

# the pins: a pair "x_p[n]" P,N on a bus bit leaves its N side unconstrained
# in nextpnr (YosysHQ/nextpnr#1988): split it into a P and an N line
sed -E 's/^([[:space:]]*IO_LOC[[:space:]]+"([^"]*)_p(\[[0-9]+\])")[[:space:]]+([0-9]+),([0-9]+);/\1 \4;\nIO_LOC "\2_n\3" \5;/' \
  "$CST" > "$OUT/pins.cst"
CST="$OUT/pins.cst"

# the clocks: create_clock lines of the .sdc, without -waveform
CLK="$OUT/clocks.sdc"; : > "$CLK"
[ -n "$SDC" ] && grep -E '^[[:space:]]*create_clock' "$SDC" |
  sed -E 's/-waveform[[:space:]]*\{[^}]*\}//' >> "$CLK" || true

# nextpnr puts the .sdc clock on the pad net, but times the net after the
# input buffer: --freq gives that one the first clock's frequency too
FREQ=$(awk '/create_clock/ { for (i = 1; i < NF; i++) if ($i == "-period") { printf "%.3f", 1000 / $(i+1); exit } }' "$CLK")

inc=""; for d in ${INC:-}; do inc="$inc -I$(realpath "$d")"; done
def=""; for d in ${DEFS:-}; do def="$def -D$d"; done
for p in ${PARAMS:-}; do def="$def -G $p"; done

# the Gowin cells (rPLL, OSER10, ...): Yosys's cell library, read as library
# files, every cell in it a black box, so that synth_gowin keeps them as cells.
# A cell whose name the sources define too (a lab's own ROM) is left out.
GL=$("$YOSYS_CONFIG" --datdir)/gowin
mods() { sed -nE 's/^[[:space:]]*module[[:space:]]+([A-Za-z0-9_]+).*/\1/p' "$@" | sort -u; }
OWN=$(mods $SRC)
awk -v own=" $(echo $OWN) " '/^[[:space:]]*module[[:space:]]/ { m = $2; sub(/[^A-Za-z0-9_].*/, "", m); skip = index(own, " " m " ") > 0 }
     !skip { print } /^[[:space:]]*endmodule/ { skip = 0 }' "$GL/cells_sim.v" "$GL/cells_xtra_gw2a.v" > "$OUT/gowin_cells.v"
LIB="-v $OUT/gowin_cells.v"
BB=$(mods "$OUT/gowin_cells.v" | sed 's/^/--blackboxed-module /' | tr '\n' ' ')

# yosys-slang (sv-elab) reads a defparam string as bits, "27" as 16'h3237
# (YosysHQ/apicula#710): a Verilog file with defparam (a Gowin IP wrapper)
# goes to Yosys's own reader instead
DP=""; SV=""
for f in $SRC; do if grep -q '^[[:space:]]*defparam' "$f"; then DP="$DP $f"; else SV="$SV $f"; fi; done

echo "== yosys: $TOP"
"$YOSYS" -q -m slang -l "$OUT/yosys.log" -p "$( [ -n "$DP" ] && echo "read_verilog $DP;" )
  read_slang --top $TOP ${SLANG_OPTS:-} $LIB $BB $inc $def $SV;
  synth_gowin ${SYNTH_OPTS:-} -top $TOP -json $OUT/$TOP.json" >/dev/null

# the PLL and CLKDIV outputs, at their own frequencies: nextpnr does not
# derive them (YosysHQ/nextpnr#1863)
python3 "$HERE/pll-clocks.py" "$OUT/$TOP.json" "$TOP" >> "$CLK"

# pin flops into the I/O blocks (IOLOGIC), as Gowin EDA's -ioreg_in_iob:
# an input flop fed only by its pin, an output or enable flop that drives
# only its pin (ireg: input pins, oreg: output pins, ioreg: both ways);
# IOB=0 leaves them in the fabric
IOB_OPTS=""
[ "${IOB:-1}" = 1 ] && IOB_OPTS="--vopt ireg_in_iob --vopt oreg_in_iob --vopt ioreg_in_iob"

echo "== nextpnr-himbaechel: $DEVICE"
# shellcheck disable=SC2086  # IOB_OPTS: several words
"$NEXTPNR" --json "$OUT/$TOP.json" --write "$OUT/$TOP.pnr.json" \
  --device "$DEVICE" --vopt family=$FAMILY --vopt cst="$CST" $IOB_OPTS \
  $( [ -s "$CLK" ] && echo --sdc "$CLK" ) $( [ -n "$FREQ" ] && echo --freq "$FREQ" ) --seed "${SEED:-1}" --log "$OUT/nextpnr.log" --quiet

echo "== gowin_pack"
"$GOWIN_PACK" -d $FAMILY -o "$OUT/$TOP.fs" "$OUT/$TOP.pnr.json"

# the clocks met: nextpnr's "Max frequency for clock" lines after routing,
# PASS or FAIL (the ones after placement are only an estimate)
ROUTED=$(sed -n '/Routing complete/,$p' "$OUT/nextpnr.log" | grep -E "Max frequency for clock" | sed 's/^Info: *//')
echo "$ROUTED"
if echo "$ROUTED" | grep -q FAIL; then
  echo "TIMING CHECK FAILED: see $OUT/nextpnr.log"; exit 5
fi
echo "OK: $OUT/$TOP.fs"
