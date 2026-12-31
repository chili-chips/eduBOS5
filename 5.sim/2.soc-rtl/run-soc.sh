#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The eduSOC bench (tb_soc.sv) in Verilator, JanusHDL or both (SIMS): the
# whole SoC runs the base firmware (main: 6.build/sw_build/imem.INIT.vh) and
# each example (6.build/sw_build/<name>/imem.hex), with a model of every
# device. The RTL
# file list is sources.sh's (eduSOC_top), the same as for the lint; the
# models are in 5.sim/0.models.
#
# Five builds of the bench, each run with its programs:
#   lcd     the RGB LCD, microSD in SPI mode (FAT16), I2C at 100 kHz: every
#           program (PLUS_RTOS: irq, the timer and UART interrupts; freertos,
#           freertos_full, FreeRTOS)
#   sdbus   microSD on the 4-bit SD bus (FAT32): sdcard
#   hdmi    HDMI 1280x720: video, tetris
#   i2c400  I2C at 400 kHz (fast mode): edid
#   fcapz   the LCD, FCAPZ=1 (the on-chip debug): fcapz, main.c with the
#           bench as the debugger at the JTAG pins. Not in the default
#           APPS: APPS=fcapz (make soc-fcapz); eduBOS5 only (CPU=rtl)
# After a change to the firmware: make -C 6.build sw_all apps.
#
# usage: [SIMS="janushdl verilator"] [SEED=<n>|off] [APPS="main video ..."]
#        [CPU=rtl|native|iss] [PNG=<frames> [MARKERS=1]] [WAV=1 [MELODY_MS=<ms>]]
#        [LIVE=1] [TB_PARAMS=<-G...>] [WORK=<dir>] bash run-soc.sh
#   SIMS  the simulators: verilator (default), janushdl (4-state, --strict,
#         --xprop merge; the C/C++ models and VProc through DPI-C, --sv-lib),
#         or both. JanusHDL is the primary simulator elsewhere, but here it
#         takes about 100 times as long as Verilator: an hour or more a
#         program (5.sim/2.soc-rtl/README.md). One listed but not on PATH
#         fails the run
#   SEED  the random stimulus, and in Verilator the random start values of
#         the registers (default: a random seed, printed); off: they start at 0
#   APPS  the programs to run (default: all but fcapz, tetris, tetris_rtos and
#         synth_clocks, the slow ones: make soc-fcapz, soc-tetris, soc-clocks; and irq, freertos,
#         freertos_full only with CPU=rtl: VProc and FemtoRV take no interrupts)
#   CPU   rtl: eduBOS5 (default); femtorv: FemtoRV in its place (lab 8's
#         bonus: sources.sh's edusoc_femtorv, FemtoRV's BENCH view); native
#         or iss: VProc in its place, the firmware for the PC or on the rv32
#         ISS (5.sim/4.soc-vproc)
#   PNG   video: that many frames of the screen to PNG files, in the work
#         folder's png/<build>/ (OVERSCAN=0: without the blanking;
#         MARKERS=1: the timing's edges marked and labelled, the porches
#         black, as measured at the pins: 5.sim/0.models/video_png.sv)
#   WAV   1: the speaker to <program>.wav in the work folder's wav/ (PLAY=1:
#         then played, with aplay if there is one); melody:
#         MELODY_MS more of it, then its notes checked (wav_notes.py); beeps
#         (the hardware synth, lab 15) and sid (its filter, lab 16) the same;
#         organ (lab 17's partials): its drawbar levels checked by the bench
#   LIVE  1: the speaker also to a player while it is simulated, in chunks
#         (WAV=1 implied; the player: I2S_WAV_PLAYER, 5.sim/0.models/i2s_wav.cpp)
#   BUILDS  the builds to run (default: all, as APPS needs them), e.g. lcd
#   TB_PARAMS  more of tb_soc's parameters, -G<name>=<value> (e.g.
#         -GTETRIS_SHORT=1)
#   SW    the programs' images from another build folder (default
#         6.build/sw_build); with code in the SDRAM (CPU123 lab 18):
#         make -C 6.build app APP=tetris SDRAM_CODE=1 SW_BLD=<dir>, then
#         SW=<dir> TB_PARAMS=-GPLUS_ICACHE=1 APPS=tetris
#   ICACHE_TRACE  with PLUS_ICACHE: each fetch from the SDRAM to this file
#         (the lab's sweep, LAB_18---ICache/2.sim/run-sweep.sh)
#   WORK  the work folder (default: a new one in TMPDIR, deleted when the run
#         passes and made no PNG or WAV files); one given is always kept: a
#         lab bench reads its logs ($WORK/<build>.<program>.<simulator>.log)
# Exits 1 if a build fails or a run does not print PASS.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$HERE/../.." && pwd)
. "$R/6.build/hw_build.lint/sources.sh"
SRC=($(cd "$R" && top_rtl 2.rtl eduSOC_top && ls 5.sim/0.models/*.sv) 5.sim/2.soc-rtl/tb_soc.sv)
SRC_FCAPZ=($(cd "$R" && top_rtl 2.rtl edusoc_fcapz && ls 5.sim/0.models/*.sv) 5.sim/2.soc-rtl/tb_soc.sv)
# irq, freertos, freertos_full: eduBOS5's interrupts (PLUS_RTOS); VProc (CPU=native, iss) takes none
APPS=${APPS:-main edid flash rainbow gamepad melody beeps sid organ rules markov composer voice sdcard hspi video rtc$([ "${CPU:-rtl}" = rtl ] && echo " irq freertos freertos_full")}
SEED=${SEED:-$((RANDOM + 1))}
CPU=${CPU:-rtl}
PNG=${PNG:-0}
SIMS=${SIMS:-verilator}
JHDL=${JHDL:-jhdl}
. "$HERE/../jhdl-flags.sh"
VSEED=(+verilator+rand+reset+2 "+verilator+seed+$SEED")
JSEED=(--seed "$SEED")
[ "$SEED" = off ] && VSEED=() && JSEED=(--seed 1)
echo "SEED=$SEED CPU=$CPU SIMS=$SIMS"
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "run-soc: SIMS: janushdl, verilator or both"; exit 1; }
! has janushdl || command -v "$JHDL" > /dev/null || { echo "run-soc: $JHDL not found"; exit 1; }
! has verilator || command -v verilator > /dev/null || { echo "run-soc: verilator not found"; exit 1; }
if [ -n "${WORK:-}" ]; then
  W=$WORK
  mkdir -p "$W"
else
  W=$(mktemp -d "${TMPDIR:-/tmp}/soc_edusoc.XXXX")
fi
# the work folder goes when the run passes and made no PNG or WAV files; when
# it fails or is stopped, it stays and its path is printed
PASSED=0
leave() {
  if [ $PASSED = 0 ]; then echo "work folder kept: $W"
  elif [ "$PNG" != 0 ] || [ "${WAV:-0}" = 1 ]; then echo "work folder (PNG, WAV): $W"
  elif [ -z "${WORK:-}" ]; then rm -rf "$W"; fi
}
trap leave EXIT
trap 'echo; echo "run-soc: stopped"; exit 130' INT TERM

cd "$R"
fails=0

# the CPU: eduBOS5's RTL or FemtoRV's, or VProc (5.sim/4.soc-vproc) in its
# place, with the C side built first. JanusHDL: the C/C++ as one shared library
# (--sv-lib): the models' (rtl, femtorv), or cosim-build.sh's (native, iss)
COSIM=()
JCOSIM=()
case $CPU in
  rtl | femtorv)
    if has janushdl; then
      g++ -shared -fPIC -O2 -o "$W/libmodels.so" 5.sim/0.models/video_png.cpp \
        5.sim/0.models/i2s_wav.cpp -lz > "$W/libmodels.log" 2>&1 ||
        { cat "$W/libmodels.log"; exit 1; }
      JCOSIM=(--sv-lib "$W/libmodels.so")
    fi
    # FemtoRV: its BENCH view starts x0 and its cycle counter at 0, as the
    # FPGA's configuration does (2.rtl/3.eduSOC/soc_cpu.FEMTORV.sv). It
    # uses signals above their declarations (IEEE 1800-2023 6.5 forbids it):
    # Verilator takes it without USEBEFOREDECL; JanusHDL refuses it
    if [ $CPU = femtorv ]; then
      SRC=($(top_rtl 2.rtl edusoc_femtorv && ls 5.sim/0.models/*.sv) 5.sim/2.soc-rtl/tb_soc.sv)
      COSIM=(-DBENCH -DSOC_CPU_MODEL -Wno-USEBEFOREDECL)
      JCOSIM+=(+define+BENCH +define+SOC_CPU_MODEL)
    fi
    ;;
  native | iss)
    bash 5.sim/4.soc-vproc/cosim-build.sh "$CPU" "$W/cosim" $APPS
    mapfile -t COSIM < "$W/cosim/verilator.args"
    mapfile -t JCOSIM < "$W/cosim/jhdl.args"
    COSIM+=(-DSOC_CPU_MODEL)    # tb_soc: no eduBOS5 fetch to count
    JCOSIM+=(+define+SOC_CPU_MODEL)
    for i in "${!SRC[@]}"; do
      [ "${SRC[$i]}" != 2.rtl/3.eduSOC/soc_cpu.EDUBOS5.sv ] || SRC[$i]=5.sim/4.soc-vproc/soc_cpu.VPROC.sv
    done
    ;;
  *) echo "run-soc: CPU=rtl, femtorv, native or iss, not $CPU"; exit 1 ;;
esac
# the speaker to .wav files (<program>.wav in $W/wav); the melody's notes
# then checked (wav_notes.py), after MELODY_MS more of it
WAV=${WAV:-0}
LIVE=${LIVE:-0}
[ "$LIVE" = 1 ] && WAV=1
MELODY_MS=${MELODY_MS:-0}
TIMEOUT_US=$((150000 + 1000 * MELODY_MS))
# tetris (and tetris_rtos) plays a short game: about 0.5 s of the board's time
case " $APPS " in *" tetris "* | *" tetris_rtos "*) TIMEOUT_US=$((TIMEOUT_US + 600000)) ;; esac
# sid measures its first note 166 to 330 ms in, after the swept cutoff has passed it
case " $APPS " in *" sid "*) TIMEOUT_US=$((TIMEOUT_US + 400000)) ;; esac
# organ measures its first note 40 to 210 ms in, after 1000 samples of it
case " $APPS " in *" organ "*) TIMEOUT_US=$((TIMEOUT_US + 300000)) ;; esac
# composer: four tunes, about 200 notes of some 46,000 clocks (the int8 layers on RV32M)
case " $APPS " in *" composer "*) TIMEOUT_US=$((TIMEOUT_US + 300000)) ;; esac
# voice: 21 lines of 32 gains on the console, about 7.5 ms each
case " $APPS " in *" voice "*) TIMEOUT_US=$((TIMEOUT_US + 100000)) ;; esac
# voice_aot: voice's 21 lines, compiled ahead (lab 22, part 2); composer_aot's one tune needs no more
case " $APPS " in *" voice_aot "*) TIMEOUT_US=$((TIMEOUT_US + 100000)) ;; esac
WAV_ARGS=()
if [ "$WAV" = 1 ]; then
  mkdir -p "$W/wav"
  WAV_ARGS=(-GWAV=1 -GMELODY_MS="$MELODY_MS")
fi
# a build: its name, its parameters, the programs it runs
bench() {
  local name=$1 params=$2 progs=() a
  params="$params ${TB_PARAMS:-}"  # the bench's own options, as -G<name>=<value>
  shift 2
  case " ${BUILDS:-$name} " in *" $name "*) ;; *) return 0 ;; esac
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
  local plus=()
  [ -z "${SW:-}" ] || plus+=("+SW=$SW")
  [ -z "${ICACHE_TRACE:-}" ] || plus+=("+ICACHE_TRACE=$ICACHE_TRACE")
  [ "${PLAY:-0}" = 1 ] && plus+=(+WAV_PLAY)
  [ "$LIVE" = 1 ] && plus+=(+WAV_LIVE)
  [ "${MARKERS:-0}" = 1 ] && plus+=(+PNG_MARKERS)
  local s cmd
  for s in janushdl verilator; do
    has $s || continue
    if [ $s = janushdl ]; then
      # --unit-per-file: fCAPZ's files set `timescale 1ns/1ps, which would
      # carry over to the models and the bench after them
      cmd=("$JHDL" --top tb_soc --timescale 1ns/10ps --unit-per-file "${JHDL_FLAGS[@]}"
           "${JSEED[@]}" +incdir+6.build/sw_build +incdir+2.rtl/1.lib/fpgacapZero
           -gTIMEOUT_US=$TIMEOUT_US ${params//-G/-g} "${png[@]//-G/-g}" "${WAV_ARGS[@]//-G/-g}"
           "${JCOSIM[@]}" "${src[@]}")
    else
      # --timescale-override: as above
      # -O3 -march=native: runs 1.3x faster for ~6 s more build; --threads ran
      # slower (one clock, --timing), so the model stays single-threaded
      echo "== Verilator build $name: $params (log: $W/$name.build.log)"
      verilator --cc --exe --build -j 4 --prefix Vtb --timing --timescale 1ns/10ps -Wno-fatal \
        -MAKEFLAGS OPT_FAST=-O3 -CFLAGS -march=native \
        -Wno-lint -Wno-style -Wno-MULTIDRIVEN --timescale-override 1ns/10ps -I6.build/sw_build \
        -I2.rtl/1.lib/fpgacapZero --top-module tb_soc \
        -Mdir "$W/$name" -GTIMEOUT_US=$TIMEOUT_US $params "${png[@]}" "${WAV_ARGS[@]}" \
        "${COSIM[@]}" "${src[@]}" \
        5.sim/0.models/video_png.cpp 5.sim/0.models/i2s_wav.cpp -LDFLAGS -lz 5.sim/1.core/vmain.cpp \
        > "$W/$name.build.log" 2>&1 || { tail -30 "$W/$name.build.log"; fails=$((fails + 1)); continue; }
      cmd=("$W/$name/Vtb" "${VSEED[@]}")
    fi
    for a in "${progs[@]}"; do
      local t0=$SECONDS log=$W/$name.$a.$s.log
      echo "== run $name, APP=$a, $s (log: $log)"
      "${cmd[@]}" "+APP=$a" "+WAV=$W/wav/$a.wav" "${plus[@]}" > "$log" 2>&1 || true
      grep -aE ' (ok  |FAIL): |^(PASS|FAIL)|^(video_png|i2s_wav): |^error' "$log" |
        grep -av '^i2s_wav: live: [0-9.]* s of sound' | tail -40
      echo "   $((SECONDS - t0)) s"
      grep -aq '^PASS' "$log" || fails=$((fails + 1))
      if [ "$WAV" = 1 ] && [ "$a" = melody ]; then
        python3 5.sim/0.models/wav_notes.py "$W/wav/$a.wav" 4.sw/examples/melody.c ||
          fails=$((fails + 1))
      fi
      if [ "$WAV" = 1 ] && { [ "$a" = beeps ] || [ "$a" = sid ]; }; then
        python3 5.sim/0.models/wav_notes.py "$W/wav/$a.wav" "4.sw/examples/$a.c" --midi \
          --max-cents 2 || fails=$((fails + 1))
      fi
    done
  done
}

bench lcd "-GVIDEO_OUT=0 -GSD_BUS=0" main edid flash rainbow gamepad melody beeps sid organ synth_clocks rules markov composer voice composer_aot voice_aot sdcard hspi video rtc \
  irq freertos freertos_full tetris tetris_rtos
bench sdbus "-GVIDEO_OUT=0 -GSD_BUS=1" sdcard
bench hdmi "-GVIDEO_OUT=1 -GSD_BUS=0" video tetris tetris_rtos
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
