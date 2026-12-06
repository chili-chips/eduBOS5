#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The eduSOC bench (tb_soc.sv) in Verilator: the whole SoC runs the base
# firmware (main: 5.build/sw_build/imem.INIT.vh) and each example
# (5.build/sw_build/<name>/imem.hex), with a model of every device. The RTL
# file list is sources.sh's (eduSOC_top), the same as for the lint; the
# models are in 4.sim/0.models.
#
# Four builds of the bench, each run with its programs:
#   lcd     the RGB LCD, microSD in SPI mode (FAT16), I2C at 100 kHz: every
#           program
#   sdbus   microSD on the 4-bit SD bus (FAT32): sdcard
#   hdmi    HDMI 1280x720: video
#   i2c400  I2C at 400 kHz (fast mode): edid
# After a change to the firmware: make -C 5.build sw_all apps.
#
# usage: [SEED=<n>|off] [APPS="main video ..."] bash run-soc.sh
#   SEED  the random start values of the registers (default: a random seed,
#         printed); off: they start at 0
#   APPS  the programs to run (default: all)
# Exits 1 if a build fails or a run does not print PASS.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$HERE/../.." && pwd)
. "$R/5.build/hw_build.lint/sources.sh"
SRC=($(cd "$R" && top_rtl 2.rtl eduSOC_top && ls 4.sim/0.models/*.sv) 4.sim/2.soc-rtl/tb_soc.sv)
APPS=${APPS:-main edid flash rainbow gamepad melody sdcard hspi video rtc}
SEED=${SEED:-$((RANDOM + 1))}
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
[ "$SEED" = off ] && VSEED=()
echo "SEED=$SEED"
command -v verilator > /dev/null || { echo "run-soc: verilator not found"; exit 1; }
W=$(mktemp -d /tmp/soc_edusoc.XXXX)

cd "$R"
fails=0
# a build: its name, its parameters, the programs it runs
bench() {
  local name=$1 params=$2 progs=() a
  shift 2
  for a in "$@"; do
    case " $APPS " in *" $a "*) progs+=("$a") ;; esac
  done
  [ ${#progs[@]} -gt 0 ] || return 0
  echo "== Verilator build $name: $params (log: $W/$name.build.log)"
  verilator --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint \
    -Wno-style -Wno-MULTIDRIVEN -I5.build/sw_build --top-module tb_soc -Mdir "$W/$name" \
    -GTIMEOUT_US=150000 $params "${SRC[@]}" 4.sim/1.core/vmain.cpp > "$W/$name.build.log" 2>&1 ||
    { tail -30 "$W/$name.build.log"; fails=$((fails + 1)); return 0; }
  for a in "${progs[@]}"; do
    echo "== run $name, APP=$a (log: $W/$name.$a.log)"
    "$W/$name/Vtb" "${VSEED[@]}" "+APP=$a" > "$W/$name.$a.log" 2>&1 || true
    grep -aE ' (ok  |FAIL): |^(PASS|FAIL)' "$W/$name.$a.log" | tail -40
    grep -aq '^PASS' "$W/$name.$a.log" || fails=$((fails + 1))
  done
}

bench lcd "-GVIDEO_OUT=0 -GSD_BUS=0" main edid flash rainbow gamepad melody sdcard hspi video rtc
bench sdbus "-GVIDEO_OUT=0 -GSD_BUS=1" sdcard
bench hdmi "-GVIDEO_OUT=1 -GSD_BUS=0" video
bench i2c400 "-GVIDEO_OUT=0 -GSD_BUS=0 -GI2C_KHZ=400" edid

echo "work folder: $W"
echo "run-soc: $fails failed"
[ $fails = 0 ]

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
