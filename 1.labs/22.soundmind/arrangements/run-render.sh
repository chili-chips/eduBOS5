#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22 listening test: rebuild the sample bank and the 30 arrangements.
#
#   run-render.sh [step...]   default: sf2 midi render
#     sf2      prep.py, build.py, credits.py, measure.py: the SF2 and its reports
#     midi     arrange.py midi: tunes/*.mid -> the 30 arrangements (MIDI)
#     render   arrange.py render: the MIDI -> FLAC and levels.txt
#     check    midi into build/midi, notecheck.py against the MIDI here
# Work files go to build/ (not in git). Needs fluidsynth and fluid-soundfont-gm.

set -eu
cd "$(dirname "$0")"
GM=/usr/share/sounds/sf2/FluidR3_GM.sf2
ROLES=clarinet,violin,saz,sazlead,clar2,bass,drums,def2
[ -f "$GM" ] || { echo "run-render.sh: needs $GM (apt install fluid-soundfont-gm)" >&2; exit 1; }
[ $# -gt 0 ] || set -- sf2 midi render
mkdir -p build

for step in "$@"; do
  case $step in
    sf2)
      python3 prep.py build/prep > prep-log.txt
      python3 build.py build/prep lab22-sevdah.sf2
      python3 credits.py build/prep/manifest.json > /dev/null
      python3 measure.py build measure.txt ;;
    midi)   python3 arrange.py midi tunes . --sb "$ROLES" ;;
    render) python3 arrange.py render . "$GM" lab22-sevdah.sf2 ;;
    check)
      python3 arrange.py midi tunes build/midi --sb "$ROLES" > /dev/null
      python3 notecheck.py . build/midi ;;
    *) echo "run-render.sh: unknown step $step" >&2; exit 1 ;;
  esac
done
