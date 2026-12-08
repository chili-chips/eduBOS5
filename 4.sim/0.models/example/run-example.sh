#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The models' example (README.md in 4.sim/0.models, "Quick start"): builds
# tb_example.sv with video_png and i2s_wav, runs it, then checks the files:
#   bars_0001.png, bars_0002.png  80x54 (the picture 64x48 and the blanking),
#                                 the eight bars, a porch, the syncs
#   tone.wav                      15625 Hz, its pitch 781 Hz (wav_notes.py)
# Each simulator in SIMS that is on PATH: Verilator (DPI-C: the .cpp files
# in the build), JanusHDL (DPI-C: the .cpp files as a library, --sv-lib).
# The files stay in work/<simulator>/ next to this script.
#
# usage: [SIMS="verilator janushdl"] [SEED=<n>|off] bash run-example.sh
#   SEED  Verilator's random start values of the registers (default: a
#         random seed, printed); off: they start at 0
# Exits 1 if a build, a run or a check fails.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
M=$(cd "$HERE/.." && pwd)  # the models
SIMS=${SIMS:-verilator janushdl}
SEED=${SEED:-$((RANDOM + 1))}
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
[ "$SEED" = off ] && VSEED=()
echo "SEED=$SEED"

SV=("$HERE/pattern_gen.sv" "$HERE/tone_i2s.sv" "$HERE/tb_example.sv" "$M/video_png.sv"
    "$M/i2s_wav.sv")
CPP=("$M/video_png.cpp" "$M/i2s_wav.cpp")
fails=0
ran=0

# the files of a run, in the current folder
check() {
  python3 -B - << 'EOF' || return 1
import struct, sys, zlib

def png(path):  # (width, height, rows of 0xRRGGBB): 8-bit RGB, no filter
    b = open(path, "rb").read()
    pos, w, h, z = 8, 0, 0, b""
    while pos < len(b):
        n, t = struct.unpack(">I4s", b[pos:pos + 8])
        d = b[pos + 8:pos + 8 + n]
        if t == b"IHDR":
            w, h = struct.unpack(">II", d[:8])
        elif t == b"IDAT":
            z += d
        pos += 12 + n
    raw = zlib.decompress(z)
    rows = []
    for y in range(h):
        r = raw[y * (3 * w + 1) + 1:(y + 1) * (3 * w + 1)]
        rows.append([int.from_bytes(r[3 * x:3 * x + 3], "big") for x in range(w)])
    return w, h, rows

BARS = [0xffffff, 0xffff00, 0x00ffff, 0x00ff00, 0xff00ff, 0xff0000, 0x0000ff, 0x000000]
want = [((4 + 8 * i, 10), c, f"bar {i}") for i, c in enumerate(BARS)]
want += [((66, 10), 0x303030, "front porch"), ((72, 10), 0x2050c0, "horizontal sync"),
         ((4, 50), 0xc03090, "vertical sync")]
bad = 0
for f in ("bars_0001.png", "bars_0002.png"):
    bad0 = bad
    w, h, rows = png(f)
    if (w, h) != (80, 54):
        print(f"check: {f}: {w}x{h}, not 80x54")
        bad += 1
        continue
    for (x, y), c, what in want:
        if rows[y][x] != c:
            print(f"check: {f}: {what} at ({x}, {y}): {rows[y][x]:06x}, not {c:06x}")
            bad += 1
    print(f"check: {f}: {w}x{h}, {'ok' if bad == bad0 else 'FAIL'}")
sys.exit(1 if bad else 0)
EOF
  # the tone, as wav_notes.py reads a note table: {Hz, ms}
  echo 'static const struct { int hz, ms; } tone[] = {{781, 40}};' > tone.c
  python3 -B "$M/wav_notes.py" tone.wav tone.c
}

# a simulator: its name, then the commands it needs
use() {
  local s=$1 t
  case " $SIMS " in *" $s "*) ;; *) return 1 ;; esac
  shift
  for t; do
    command -v "$t" > /dev/null || { echo "== $s: skipped, $t not found"; return 1; }
  done
  ran=$((ran + 1))
  rm -rf "$HERE/work/$s"
  mkdir -p "$HERE/work/$s"
  cd "$HERE/work/$s"
  echo "== $s, in $PWD"
}

result() {  # a simulator's run and checks: the PASS line, then the files
  if grep -aq '^PASS' run.log && check; then
    echo "== $1: PASS"
  else
    echo "== $1: FAIL (logs: $PWD)"
    fails=$((fails + 1))
  fi
}

if use verilator verilator python3; then
  if verilator --binary -j 0 --timescale 1ns/1ps -Wno-lint -Wno-style --top-module tb_example \
    -Mdir obj "${SV[@]}" "${CPP[@]}" -LDFLAGS -lz > build.log 2>&1; then
    ./obj/Vtb_example "${VSEED[@]}" > run.log 2>&1 || true
    grep -aE '^(video_png|i2s_wav|PASS|FAIL)' run.log
    result verilator
  else
    tail -20 build.log
    echo "== verilator: FAIL, the build (log: $PWD/build.log)"
    fails=$((fails + 1))
  fi
fi

if use janushdl jhdl g++ python3; then
  . "$M/../jhdl-flags.sh"
  if g++ -shared -fPIC -O2 "${CPP[@]}" -lz -o libmodels.so > build.log 2>&1; then
    jhdl --top tb_example --timescale 1ns/1ps "${JHDL_FLAGS[@]}" --sv-lib ./libmodels.so \
      "${SV[@]}" > run.log 2>&1 || true
    grep -aE '^(video_png|i2s_wav|PASS|FAIL)|error' run.log | head -20
    result janushdl
  else
    tail -20 build.log
    echo "== janushdl: FAIL, the library (log: $PWD/build.log)"
    fails=$((fails + 1))
  fi
fi

[ $ran -gt 0 ] || { echo "run-example: no simulator in SIMS on PATH"; exit 1; }
echo "run-example: $fails failed"
[ $fails = 0 ]

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
