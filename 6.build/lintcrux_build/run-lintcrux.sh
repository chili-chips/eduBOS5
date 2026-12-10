#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# LintCrux (https://lintcrux.app) over our RTL: four engines in one run, their
# findings in one table, gated by a committed baseline.
#
#   verilator  Verilator --lint-only -Wall, with the waivers of run-lint.sh
#              (lintcrux.vlt)
#   verible    Verible with our rules (run-lint.verible, copied to
#              2.rtl/.rules.verible_lint, which Verible finds)
#   slang      slang elaboration: strict IEEE 1800
#   svlint     the functional rules in .svlint.toml, no style rules
#
# What is linted: the project eduBOS5.lintcrux at the repository root, the
# chip view of eduBOS5 (lintcrux_rtl in sources.sh), the vendor primitives as
# black boxes, as in run-lint.sh. The baseline, .lintcrux-baseline.json (the
# root too), is empty: the design has no findings, so with
# --fail-on-new-violations any finding fails the run (exit 2). Fix it, or
# waive it with its reason in lintcrux.vlt, lintcrux.slang.toml or
# .svlint.toml; do not baseline it. (Writing a baseline takes LintCrux Pro,
# which CI cannot run; the free lintcrux only reads one.)
#
# usage:  bash run-lintcrux.sh [lintcrux options]
#           (no options)                      the table, exit 0
#           --fail-on-new-violations          the CI gate
#           --sarif lint.sarif                SARIF 2.1.0 report
#           --engine slang                    one engine only (repeatable)
#
# Exit status is lintcrux's: 0 clean or no gate failed, 1 findings with
# --exit-code, 2 new findings with --fail-on-new-violations, 3 the run failed
# (an engine missing or broken, or the sourceFiles of eduBOS5.lintcrux not
# those of sources.sh: never a clean result), 64 a usage error.
#
# Tools: LINTCRUX (default lintcrux, the free open-core CLI), VERILATOR,
# VERIBLE (verible-verilog-lint), SLANG, SVLINT, YOSYS_CONFIG (for the
# primitive stubs) and PYTHON. CI pins the versions
# (.github/workflows/lintcrux.yml): the baseline matches messages, so a
# different engine release can word a finding differently and make it new.
# Run with the same versions.
#
# Generated inputs go to 6.build/lintcrux_build/generated (not tracked).

set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
GEN=$HERE/generated
PROJECT=$REPO/eduBOS5.lintcrux

LINTCRUX=${LINTCRUX:-lintcrux}
VERILATOR=${VERILATOR:-verilator}
VERIBLE=${VERIBLE:-verible-verilog-lint}
SLANG=${SLANG:-slang}
SVLINT=${SVLINT:-svlint}
YOSYS_CONFIG=${YOSYS_CONFIG:-yosys-config}
PYTHON=${PYTHON:-python3}

# LintCrux starts an engine by path: resolve each tool to an absolute one
abs() {
  local p
  p=$(command -v "$1" 2>/dev/null) || { echo "run-lintcrux.sh: $1 not found (set $2)" >&2; exit 3; }
  (cd "$(dirname "$p")" && echo "$(pwd -P)/$(basename "$p")")
}
LINTCRUX=$(abs "$LINTCRUX" LINTCRUX)
VERILATOR=$(abs "$VERILATOR" VERILATOR)
VERIBLE=$(abs "$VERIBLE" VERIBLE)
SLANG=$(abs "$SLANG" SLANG)
SVLINT=$(abs "$SVLINT" SVLINT)

# ---- the project's sources are those of sources.sh -----------------------------
# eduBOS5.lintcrux lists the RTL files by hand: they must be lintcrux_rtl of
# sources.sh (eduBOS5; eduSOC is linted by run-lint.sh), or a new file would
# go unlinted
. "$REPO/6.build/hw_build.lint/sources.sh"
want=$(cd "$REPO" && lintcrux_rtl 2.rtl | sort -u)
have=$("$PYTHON" -c 'import json, sys
for f in json.load(open(sys.argv[1]))["sourceFiles"]:
    if not f.startswith("6.build/lintcrux_build/generated/"):
        print(f)' "$PROJECT" | sort -u)
if [ "$want" != "$have" ]; then
  echo "run-lintcrux.sh: the sourceFiles of eduBOS5.lintcrux differ from lintcrux_rtl (sources.sh)" \
    "(< missing, > extra):" >&2
  diff <(echo "$want") <(echo "$have") | grep '^[<>]' >&2
  exit 3
fi

rm -rf "$GEN"
mkdir -p "$GEN/bin"
# Verible finds the .rules.verible_lint nearest to each file: our rules for
# 2.rtl, copied rather than linked (a Windows checkout turns a link into a
# text file); not tracked
cp "$REPO/6.build/hw_build.lint/run-lint.verible" "$REPO/2.rtl/.rules.verible_lint"

# ---- black boxes: the vendor primitives -----------------------------------------
: > "$GEN/bb.sv"
if [ -n "${XILINX_PRIMS// /}" ]; then
  "$PYTHON" "$REPO/6.build/hw_build.lint/gen_xilinx_bb.py" \
    "$("$YOSYS_CONFIG" --datdir)/xilinx" "$GEN/bb.x.sv" $XILINX_PRIMS >/dev/null
  cat "$GEN/bb.x.sv" >> "$GEN/bb.sv"
fi
if [ -n "${LINTCRUX_GOWIN_PRIMS// /}" ]; then
  "$PYTHON" "$REPO/6.build/hw_build.lint/gen_gowin_bb.py" \
    "$("$YOSYS_CONFIG" --datdir)/gowin" "$GOWIN_FAMILY" "$GEN/bb.g.sv" $LINTCRUX_GOWIN_PRIMS >/dev/null
  cat "$GEN/bb.g.sv" >> "$GEN/bb.sv"
fi
rm -f "$GEN/bb.x.sv" "$GEN/bb.g.sv"
# generated stubs: Verible's style rules do not apply (it reads the
# .rules.verible_lint nearest to each file)
printf '%s\n' -explicit-parameter-storage-type -line-length -module-filename \
  -no-trailing-spaces > "$GEN/.rules.verible_lint"

# ---- what LintCrux 1.2 cannot take from the project file yet ------------------
# (https://github.com/Ferrite-Engineering/lintcrux/issues/55 and
# https://github.com/Ferrite-Engineering/lintcrux/issues/56)
# slang: absolute paths in its findings: slang runs in the folder of the
# first source, and a finding it reports as ../<file> would be dropped; and
# its waivers (lintcrux.slang.toml), which the project file cannot name
cat > "$GEN/bin/slang" <<EOF
#!/bin/sh
[ "\$1" = --version ] && exec "$SLANG" "\$@"
exec "$SLANG" --diag-abs-paths --waiver-file "$HERE/lintcrux.slang.toml" "\$@"
EOF
chmod +x "$GEN/bin/slang"
# Verilator's waiver file by its absolute path: a relative one is looked up
# from the folder of the first source, not from the project's
"$PYTHON" - "$PROJECT" "$GEN/paths.lintcrux" <<'EOF'
import json, os, sys
project, dest = sys.argv[1:3]
opts = json.load(open(project))['perEngineOptions']
root = os.path.dirname(os.path.abspath(project))
vl = opts['verilator']
vl['waiverFiles'] = [os.path.join(root, f) for f in vl.get('waiverFiles', [])]
json.dump({'perEngineOptions': opts}, open(dest, 'w'), indent=2)
EOF

ENGINES="--verilator-path=$VERILATOR --verible-path=$VERIBLE --slang-path=$GEN/bin/slang
  --svlint-path=$SVLINT --config=$GEN/paths.lintcrux"

cd "$REPO"
if [ "${1:-}" = baseline ]; then
  shift
  exec "$LINTCRUX" baseline "$@" $ENGINES "$PROJECT"
fi
exec "$LINTCRUX" $ENGINES "$@" "$PROJECT"

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Ported from: wireguard-fpga (3.build/lintcrux_build)
# -----------------------------------------------------------------------------
