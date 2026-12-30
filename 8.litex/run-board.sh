#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# A litex-boards target with eduBOS5 as its CPU.
#
#   bash 8.litex/run-board.sh <target> [variant] [target options]
#
# target: a litex_boards.targets module, as sipeed_tang_nano_20k.
# variant: standard (default), minimal, lite, bram. Output in
# 8.litex/build/<target>.<variant> (OUT overrides it). Example, synthesis
# and place and route with the open tools:
#
#   bash 8.litex/run-board.sh sipeed_tang_nano_20k standard --toolchain apicula --build

set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
target=$1
shift
variant=${1:-standard}
[ $# -gt 0 ] && shift
out=${OUT:-$here/build/$target.$variant}

# LiteX collects CPUs from its working directory: litex/edubos5
cd "$here/litex"
exec python3 -m "litex_boards.targets.$target" --cpu-type edubos5 \
    --cpu-variant "$variant" --output-dir "$out" "$@"
