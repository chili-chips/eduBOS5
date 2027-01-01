#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Format our RTL (own_rtl in sources.sh) in the project style. The steps and
# rules are qa-kit's (qa-kit/format/format-lib.sh, the same in every repo):
# begin/end bodies, struct bit slices, Verible format with every alignment,
# wrapped assignments, connection spacing, aligned declarations and ports,
# blank lines between typedefs; reported: expressions in port connections,
# && || outside conditions, package imports, code macros. This file is
# eduBOS5's configuration of it.
#
# usage:  bash run-format.sh            format every RTL file in place
#         bash run-format.sh --check    only report the files that are not
#                                       formatted; exit 1 if there are any
#
# The files are own_rtl in sources.sh (eduBOS5, eduSOC, the labs); the CR
# and TAB check also covers the formal harnesses and the benches (3.formal,
# 5.sim). Test benches keep their own layout otherwise.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
# ---- this repository: paths are shown relative to ROOT -----------------------
ROOT=$(cd "$HERE/../.." && pwd)
. "$HERE/sources.sh"
FILES=($(own_rtl "$ROOT/2.rtl"))
HDL=($(find "$ROOT/2.rtl/2.eduBOS5" "$ROOT/2.rtl/3.eduSOC" "$ROOT/3.formal" "$ROOT/5.sim" \( -name '*.sv' -o -name '*.v' -o -name '*.svh' -o -name '*.vh' \)) "${FILES[@]}")
# eduBOS5's instruction formats keep the RISC-V instruction bit positions
SLICE_OK_FILES=${SLICE_OK_FILES:-/edubos5_pkg\.sv$}
# eduBOS5 keeps its own code macros
MACRO_OK_FILES=${MACRO_OK_FILES:-/2.eduBOS5/}
# ------------------------------------------------------------------------------
. "${QA_KIT:-$ROOT/qa-kit}/format/format-lib.sh" "$@"

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Ported from: wireguard-fpga (3.build/hw_build.openXC7), openPCIE (4.build)
# -----------------------------------------------------------------------------
