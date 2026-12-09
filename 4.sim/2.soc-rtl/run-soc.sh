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
#   hdmi    HDMI 1280x720: video, tetris
#   i2c400  I2C at 400 kHz (fast mode): edid
#   fcapz   the LCD, FCAPZ=1 (the on-chip debug): fcapz, main.c with the
#           bench as the debugger at the JTAG pins. Not in the default
#           APPS: APPS=fcapz (make soc-fcapz); eduBOS5 only (CPU=rtl)
# After a change to the firmware: make -C 5.build sw_all apps.
#
# usage: [SEED=<n>|off] [APPS="main video ..."] [CPU=rtl|native|iss]
#        [PNG=<frames> [MARKERS=1]] [WAV=1 [MELODY_MS=<ms>]] [LIVE=1]
#        bash run-soc.sh
#   SEED  the random start values of the registers (default: a random seed,
#         printed); off: they start at 0
#   APPS  the programs to run (default: all but fcapz, tetris and synth_clocks,
#         the slow ones: make soc-fcapz, soc-tetris, soc-clocks)
#   CPU   rtl: eduBOS5 (default); native or iss: VProc in its place, the
#         firmware for the PC or on the rv32 ISS (4.sim/4.soc-vproc)
#   PNG   video: that many frames of the screen to PNG files, in the work
#         folder's png/<build>/ (OVERSCAN=0: without the blanking;
#         MARKERS=1: the timing's edges marked and labelled, the porches
#         black, as measured at the pins: 4.sim/0.models/video_png.sv)
#   WAV   1: the speaker to <program>.wav in the work folder's wav/ (PLAY=1:
#         then played, with aplay if there is one); melody:
#         MELODY_MS more of it, then its notes checked (wav_notes.py)
#   LIVE  1: the speaker also to a player while it is simulated, in chunks
#         (WAV=1 implied; the player: I2S_WAV_PLAYER, 4.sim/0.models/i2s_wav.cpp)
# Exits 1 if a build fails or a run does not print PASS.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$HERE/../.." && pwd)
. "$R/5.build/hw_build.lint/sources.sh"
SRC=($(cd "$R" && top_rtl 2.rtl eduSOC_top && ls 4.sim/0.models/*.sv) 4.sim/2.soc-rtl/tb_soc.sv)
SRC_FCAPZ=($(cd "$R" && top_rtl 2.rtl edusoc_fcapz && ls 4.sim/0.models/*.sv) 4.sim/2.soc-rtl/tb_soc.sv)
APPS=${APPS:-main edid flash rainbow gamepad melody sdcard hspi video rtc}
SEED=${SEED:-$((RANDOM + 1))}
CPU=${CPU:-rtl}
PNG=${PNG:-0}
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
[ "$SEED" = off ] && VSEED=()
echo "SEED=$SEED CPU=$CPU"
command -v verilator > /dev/null || { echo "run-soc: verilator not found"; exit 1; }
W=$(mktemp -d "${TMPDIR:-/tmp}/soc_edusoc.XXXX")
# the work folder goes when the run passes and made no PNG or WAV files; when
# it fails or is stopped, it stays and its path is printed
PASSED=0
leave() {
  if [ $PASSED = 0 ]; then echo "work folder kept: $W"
  elif [ "$PNG" != 0 ] || [ "${WAV:-0}" = 1 ]; then echo "work folder (PNG, WAV): $W"
  else rm -rf "$W"; fi
}
trap leave EXIT
trap 'echo; echo "run-soc: stopped"; exit 130' INT TERM

cd "$R"
fails=0

# the CPU: eduBOS5's RTL, or VProc (4.sim/4.soc-vproc) in its place, with
# the C side built first
COSIM=()
case $CPU in
  rtl) ;;
  native | iss)
    bash 4.sim/4.soc-vproc/cosim-build.sh "$CPU" "$W/cosim" $APPS
    mapfile -t COSIM < "$W/cosim/verilator.args"
    for i in "${!SRC[@]}"; do
      [ "${SRC[$i]}" != 2.rtl/3.eduSOC/soc_cpu.sv ] || SRC[$i]=4.sim/4.soc-vproc/soc_cpu.VPROC.sv
    done
    ;;
  *) echo "run-soc: CPU=rtl, native or iss, not $CPU"; exit 1 ;;
esac
# the speaker to .wav files (<program>.wav in $W/wav); the melody's notes
# then checked (wav_notes.py), after MELODY_MS more of it
WAV=${WAV:-0}
LIVE=${LIVE:-0}
[ "$LIVE" = 1 ] && WAV=1
MELODY_MS=${MELODY_MS:-0}
TIMEOUT_US=$((150000 + 1000 * MELODY_MS))
# tetris plays a short game: about 0.5 s of the board's time
case " $APPS " in *" tetris "*) TIMEOUT_US=$((TIMEOUT_US + 600000)) ;; esac
WAV_ARGS=()
if [ "$WAV" = 1 ]; then
  mkdir -p "$W/wav"
  WAV_ARGS=(-GWAV=1 -GMELODY_MS="$MELODY_MS")
fi
# a build: its name, its parameters, the programs it runs
bench() {
  local name=$1 params=$2 progs=() a
  shift 2
  for a in "$@"; do
    case " $APPS " in *" $a "*) progs+=("$a") ;; esac
  done
  [ ${#progs[@]} -gt 0 ] || return 0
  # the RTL: with fCAPZ's files for the fcapz build
  local src=("${SRC[@]}")
  [ "$name" != fcapz ] || src=("${SRC_FCAPZ[@]}")
  # the screen to PNG files (the video program): into $W/png/<build>
  local png=()
  if [ "$PNG" -gt 0 ]; then
    mkdir -p "$W/png/$name"
    png=(-GPNG_FRAMES="$PNG" -GPNG_DIR="\"$W/png/$name\"" -GOVERSCAN="${OVERSCAN:-1}")
  fi
  # --timescale-override: fCAPZ's files set `timescale 1ns/1ps, which would
  # carry over to the models and the bench after them
  echo "== Verilator build $name: $params (log: $W/$name.build.log)"
  verilator --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal -Wno-lint \
    -Wno-style -Wno-MULTIDRIVEN --timescale-override 1ns/10ps -I5.build/sw_build \
    -I2.rtl/1.lib/fpgacapZero --top-module tb_soc \
    -Mdir "$W/$name" -GTIMEOUT_US=$TIMEOUT_US $params "${png[@]}" "${WAV_ARGS[@]}" "${COSIM[@]}" \
    "${src[@]}" \
    4.sim/0.models/video_png.cpp 4.sim/0.models/i2s_wav.cpp -LDFLAGS -lz 4.sim/1.core/vmain.cpp \
    > "$W/$name.build.log" 2>&1 || { tail -30 "$W/$name.build.log"; fails=$((fails + 1)); return 0; }
  for a in "${progs[@]}"; do
    local t0=$SECONDS
    echo "== run $name, APP=$a (log: $W/$name.$a.log)"
    "$W/$name/Vtb" "${VSEED[@]}" "+APP=$a" "+WAV=$W/wav/$a.wav" $([ "${PLAY:-0}" = 1 ] && echo +WAV_PLAY) \
      $([ "$LIVE" = 1 ] && echo +WAV_LIVE) $([ "${MARKERS:-0}" = 1 ] && echo +PNG_MARKERS) \
      > "$W/$name.$a.log" 2>&1 || true
    grep -aE ' (ok  |FAIL): |^(PASS|FAIL)|^(video_png|i2s_wav): ' "$W/$name.$a.log" |
      grep -av '^i2s_wav: live: [0-9.]* s of sound' | tail -40
    echo "   $((SECONDS - t0)) s"
    grep -aq '^PASS' "$W/$name.$a.log" || fails=$((fails + 1))
    if [ "$WAV" = 1 ] && [ "$a" = melody ]; then
      python3 4.sim/0.models/wav_notes.py "$W/wav/$a.wav" 5.build/sw/examples/melody.c ||
        fails=$((fails + 1))
    fi
  done
}

bench lcd "-GVIDEO_OUT=0 -GSD_BUS=0" main edid flash rainbow gamepad melody synth_clocks sdcard hspi video rtc \
  tetris
bench sdbus "-GVIDEO_OUT=0 -GSD_BUS=1" sdcard
bench hdmi "-GVIDEO_OUT=1 -GSD_BUS=0" video tetris
bench i2c400 "-GVIDEO_OUT=0 -GSD_BUS=0 -GI2C_KHZ=400" edid
if [ "$CPU" = rtl ]; then
  bench fcapz "-GVIDEO_OUT=0 -GSD_BUS=0 -GFCAPZ=1" fcapz
fi

echo "run-soc: $fails failed"
[ $fails = 0 ]
PASSED=1

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
