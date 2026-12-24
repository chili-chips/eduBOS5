#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22: the recordings as the lab uses them. Each original from Freesound or
# VocalSet (WAV, AIFF, MP3, Ogg: not in git, see .gitignore) becomes a FLAC
# beside it: mono, 24 kHz (the synth's rate), 16 bits. Only the FLACs are in
# git: everything the voice can use, a tenth of the size.
#
#   prep.sh [folder...]   default: every folder here
# env:  FORCE=1   remake FLACs that are already there
# Needs ffmpeg.

set -eu
cd "$(dirname "$0")"
command -v ffmpeg > /dev/null || { echo "prep.sh: needs ffmpeg" >&2; exit 1; }
[ $# -gt 0 ] || set -- */

n=0
for dir in "$@"; do
  for f in "${dir%/}"/*.wav "${dir%/}"/*.aiff "${dir%/}"/*.mp3 "${dir%/}"/*.ogg; do
    [ -f "$f" ] || continue
    out=${f%.*}.flac
    [ -f "$out" ] && [ "${FORCE:-0}" != 1 ] && continue
    # soxr: a clean resampler; triangular dither on the way to 16 bits
    ffmpeg -v error -y -i "$f" -ac 1 -af aresample=resampler=soxr:precision=28 -ar 24000 \
      -sample_fmt s16 -dither_method triangular -compression_level 8 "$out"
    chmod 666 "$out"
    n=$((n + 1))
  done
done
echo "prep.sh: $n FLACs made; $(du -ch ./*/*.flac 2> /dev/null | tail -1 | cut -f1) in all"

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
