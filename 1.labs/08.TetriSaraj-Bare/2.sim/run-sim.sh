#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 8, TetriSaraj on bare metal, in JanusHDL (Verilator the backup): the
# eduSOC bench (5.sim/2.soc-rtl/tb_soc.sv, APP=tetris) runs tetris.c and plays
# a scripted game with the fixed seed (0 on the console), reading the screen
# from the frame buffer. HDMI (1280x720, the main screen): the title, piece 1
# and its fall, the status line. The LCD (800x480, several times faster to
# simulate): the whole game:
#   - the short game (JanusHDL; the LCD only): its layout, the title in
#     blocks; a rocker key held at power-up is never driven
#   - the full game (Verilator; JanusHDL with FULL=1): the console's lines:
#     the game (started with the rocker's RST), its seed (2026edb5), its
#     song, each piece's shape, side and row; piece 1 (gamepad, after g):
#     moved, then 5 steps toward the wall: 5 columns; the status line: SCORE
#     000000, LINES 000, three hearts (lives), NEXT; g again: the rocker;
#     piece 4 on the rocker, the rest on the console; 14 pieces stacked and piece 15: 60
#     blocks, the middle wall whole; piece 15 fills column 18: it flashes
#     (22 white blocks), "lines 1: score 55" (15 pieces + 40), 38 blocks
#     left, moved to the wall, row 1 exact; the status line: SCORE 000055,
#     LINES 001, three hearts; no life lost; the sound of the clear at the
#     amplifier, the music mixed under it; S2: the volume a step up, the
#     next click louder; RST pauses
# JanusHDL runs the short game (to the title, TETRIS_SHORT): the full one,
# about 0.5 s of the board's time, would take it many hours (eduBOS5 issue
# #10). The whole game on HDMI would take Verilator hours too.
#
# env:  SIMS   the simulators: janushdl (default; 4-state, --strict,
#              --xprop merge), verilator (the backup), or both:
#              "janushdl verilator"
#       FULL   1: the full game in JanusHDL too (hours)
#       SEED   default 1: Verilator's random register start values
#       PICS   1: also two frames of each screen to PNG files (HDMI: the title,
#              piece 1; the LCD: the title, the field after the clear;
#              output/<simulator>/png/<build>), and the
#              field pictures of 0.doc (draw-sim.py; Python 3 with
#              matplotlib), from the first simulator of SIMS that ran the
#              full game
#       JHDL   default jhdl
#       APP    default tetris; tetris_rtos: the same game on FreeRTOS (lab 9)
#       CPU    default rtl, eduBOS5; femtorv: FemtoRV in its place (the
#              bonus; Verilator only, so SIMS defaults to verilator: JanusHDL
#              refuses FemtoRV's signals used before they are declared)
#       OUT    default 2.sim/output; CPU=femtorv: 2.sim/output.femtorv
# Output in 2.sim/output; exit 0 only when all pass.

set -eu
cd "$(dirname "$0")"
SIM=$(pwd)
LAB=$(cd .. && pwd)
REPO=$(cd ../../.. && pwd)
CPU=${CPU:-rtl}
case $CPU in rtl) SIMS=${SIMS:-janushdl} ;; femtorv) SIMS=${SIMS:-verilator} ;;
  *) echo "CPU: rtl or femtorv"; exit 1 ;;
esac
SEED=${SEED:-1}
FULL=${FULL:-0}
PICS=${PICS:-0}
has() { case " $SIMS " in *" $1 "*) ;; *) return 1 ;; esac; }
has janushdl || has verilator || { echo "SIMS: janushdl, verilator or both"; exit 1; }

APP=${APP:-tetris}
OUT=${OUT:-$SIM/output$([ $CPU = rtl ] || echo ".$CPU")}
rm -rf "$OUT"
mkdir -p "$OUT"

rc=0
full_log=""
for s in janushdl verilator; do
  has $s || continue
  short=0
  [ $s = janushdl ] && [ "$FULL" != 1 ] && short=1
  png=0
  [ "$PICS" = 1 ] && [ $short = 0 ] && png=2
  # the builds: HDMI (the title, piece 1 and its fall) and the LCD (the
  # whole game); the short game: the LCD only
  builds="hdmi lcd"
  [ $short = 1 ] && builds=lcd
  echo "== sim: tb_soc APP=$APP CPU=$CPU, $s, $([ $short = 1 ] && echo "the LCD, the short game" ||
    echo "HDMI: piece 1; the LCD: the whole game")"
  t0=$SECONDS
  WORK=$OUT/$s SIMS=$s SEED=$SEED APPS=$APP BUILDS="$builds" CPU=$CPU PNG=$png \
    TB_PARAMS="-GTETRIS_SHORT=$short" bash "$REPO/5.sim/2.soc-rtl/run-soc.sh" > "$OUT/$s.log" 2>&1 ||
    true
  echo "   $((SECONDS - t0)) s"
  for b in $builds; do
    log=$OUT/$s/$b.$APP.$s.log
    if [ -f "$log" ]; then
      grep -aoE '(ok  |FAIL): .*|^(PASS|FAIL).*' "$log" || true
    else
      tail -20 "$OUT/$s.log"
    fi
    # the checks the run must have made: HDMI's, the short game's or the full one's
    if [ $b = hdmi ]; then
      want=("tetris: TetriSaraj, 160x45 cells, HDMI" "the title on the screen"
        "piece 1 falls 5 steps" "the status line: \" SCORE 000000")
    else
      want=("tetris: TetriSaraj, 100x30 cells, LCD" "the title on the screen")
      [ $short = 1 ] || want+=("piece 1 falls 5 steps" "the status line: \" SCORE 000000"
        "14 pieces stacked" "column 18 full, it flashes" "lines 1: score 55"
        "the column cleared" "row 1 after the clear" "the status line: \" SCORE 000055"
        "no life lost" "the music under it" "tetris: gamepad on, pins 17-20"
        "tetris: gamepad off: the rocker" "the volume up a step" "RST pauses")
    fi
    ok=1
    [ -f "$log" ] && grep -aq '^PASS' "$log" || ok=0
    for w in "${want[@]}"; do
      grep -aqF "ok  : tetris: $w" "$log" 2> /dev/null ||
        grep -aqF "ok  : console: \"$w" "$log" 2> /dev/null || { echo "missing ($b): $w"; ok=0; }
    done
    if [ $ok = 1 ]; then
      [ $b = hdmi ] || [ -n "$full_log" ] || [ $short = 1 ] || full_log=$log
    else
      echo "FAIL: $OUT/$s.log"
      rc=1
    fi
  done
done

if [ "$PICS" = 1 ] && [ $rc = 0 ] && [ -n "$full_log" ]; then
  python3 "$SIM/draw-sim.py" "$full_log" "$LAB/0.doc"
fi

[ $rc = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $rc
