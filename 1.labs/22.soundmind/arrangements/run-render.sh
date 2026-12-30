#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22 listening test: rebuild the sample bank and the 36 arrangements.
#
#   run-render.sh [step...]   default: sf2 midi render
#     sf2      prep.py, build.py, credits.py, measure.py: the SF2 and its reports
#     midi     arrange.py midi: tunes/*.mid -> the 36 arrangements (MIDI)
#     render   arrange.py render: the MIDI -> build/flac and levels.txt
#     check    midi into build/midi, notecheck.py against the MIDI here
# Work files go to build/ (not in git), the FLACs to build/flac. Needs fluidsynth;
# fluid-soundfont-gm only for measure.py's comparison with General MIDI.

set -eu
cd "$(dirname "$0")"
ROLES=clarinet,cello,female,male,saz,sazlead,clar2,drone,bass,drums,def2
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
    render) python3 arrange.py render . lab22-sevdah.sf2 ;;
    check)
      python3 arrange.py midi tunes build/midi --sb "$ROLES" > /dev/null
      python3 notecheck.py . build/midi ;;
    *) echo "run-render.sh: unknown step $step" >&2; exit 1 ;;
  esac
done
