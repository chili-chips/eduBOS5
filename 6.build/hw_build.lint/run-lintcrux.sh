#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# LintCrux (https://lintcrux.app) over our RTL: four engines in one run, their
# findings in one table, gated by a committed baseline; for the labs a fifth.
#
#   verilator    Verilator --lint-only -Wall, with the waivers of run-lint.sh
#                (lintcrux.vlt)
#   verible      Verible with our rules (run-lint.verible, copied to
#                2.rtl/.rules.verible_lint and 1.labs/.rules.verible_lint,
#                which Verible finds)
#   slang        slang elaboration: strict IEEE 1800
#   svlint       the functional rules in .svlint.toml, no style rules
#   constraints  the labs: the pin constraints (.cst) of the lab's Gowin
#                project against the ports of its top (top_cst in sources.sh)
#
# What is linted, one LintCrux project each (LINTCRUX_TOPS, default eduBOS5
# and LINTCRUX_LAB_TOPS of sources.sh):
#   eduBOS5      the project eduBOS5.lintcrux at the repository root, the
#                chip view of eduBOS5 (lintcrux_rtl in sources.sh)
#   a lab top    label:top as in LINT_TOPS, e.g. gpio_lab0:lab_0: a project
#                this script writes from top_rtl (sources.sh), so it holds the
#                files run-lint.sh elaborates for that top, to
#                6.build/hw_build.lint/generated/<label>.lintcrux (open it in
#                the LintCrux app too). The labs share module names (top, ROM,
#                edubos5_pkg), so each is a project of its own. Gowin IP Core
#                Generator files (gowin_*/) and the PeakRDL CSR package are
#                copied into generated/: generated code, linted as the black
#                boxes are (slang still elaborates it)
# The vendor primitives are black boxes, as in run-lint.sh (a lab: those its
# files instantiate). The baseline, .lintcrux-baseline.json (the root), is
# empty and serves every project: the design has no findings, so with
# --fail-on-new-violations any finding fails the run (exit 2). Fix it, or
# waive it with its reason in lintcrux.vlt, lintcrux.slang.toml or
# .svlint.toml; do not baseline it. (Writing a baseline takes LintCrux Pro,
# which CI cannot run; the free lintcrux only reads one.)
#
# usage:  bash run-lintcrux.sh [lintcrux options]
#           (no options)                      the tables, exit 0
#           --fail-on-new-violations          the CI gate
#           --sarif lint.sarif                SARIF 2.1.0 report, the runs of
#                                             all projects in one file
#           --engine slang                    one engine only (repeatable)
#         LINTCRUX_TOPS="gpio_lab0:lab_0" bash run-lintcrux.sh   one project
#
# Exit status is lintcrux's, the worst of the projects: 0 clean or no gate
# failed, 1 findings with --exit-code, 2 new findings with
# --fail-on-new-violations, 3 the run failed (a step of this script, an engine
# missing or broken, or the sourceFiles of eduBOS5.lintcrux not those of
# sources.sh: never a clean result), 64 a usage error.
#
# Tools: LINTCRUX (default lintcrux, the free open-core CLI), VERILATOR,
# VERIBLE (verible-verilog-lint), SLANG, SVLINT, YOSYS (the constraints
# engine), YOSYS_CONFIG (for the primitive stubs) and PYTHON. CI pins the
# versions (.github/workflows/lintcrux.yml): the baseline matches messages, so
# a different engine release can word a finding differently and make it new.
# Run with the same versions.
#
# Generated inputs go to 6.build/hw_build.lint/generated (not tracked).

set -eEu
# a step of this script that fails (set -e) is a failed run, 3, never
# lintcrux's 2 (new findings); off around the lintcrux calls themselves
on_err() { trap 'echo "run-lintcrux.sh: line $LINENO failed" >&2; exit 3' ERR; }
on_err
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
GEN=$HERE/generated
PROJECT=$REPO/eduBOS5.lintcrux
BASELINE=$REPO/.lintcrux-baseline.json

LINTCRUX=${LINTCRUX:-lintcrux}
VERILATOR=${VERILATOR:-verilator}
VERIBLE=${VERIBLE:-verible-verilog-lint}
SLANG=${SLANG:-slang}
SVLINT=${SVLINT:-svlint}
YOSYS=${YOSYS:-yosys}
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
YOSYS=$(abs "$YOSYS" YOSYS)

. "$REPO/6.build/hw_build.lint/sources.sh"
TOPS=$(echo ${LINTCRUX_TOPS:-eduBOS5 $LINTCRUX_LAB_TOPS})

# ---- the options: --sarif is per project, merged at the end -------------------
SARIF=""
OPTS=()
while [ $# -gt 0 ]; do
  case $1 in
    --sarif) [ $# -ge 2 ] || { echo "run-lintcrux.sh: --sarif needs a file" >&2; exit 64; }
             SARIF=$2; shift 2 ;;
    --sarif=*) SARIF=${1#--sarif=}; shift ;;
    *) OPTS+=("$1"); shift ;;
  esac
done
[ -z "$SARIF" ] || SARIF=$(realpath -m -- "$SARIF")

# ---- eduBOS5.lintcrux's sources are those of sources.sh -----------------------
# eduBOS5.lintcrux lists the RTL files by hand: they must be lintcrux_rtl of
# sources.sh (eduBOS5; eduSOC is linted by run-lint.sh), or a new file would
# go unlinted
case " $TOPS " in *" eduBOS5 "*)
  want=$(cd "$REPO" && lintcrux_rtl 2.rtl | sort -u)
  have=$("$PYTHON" -c 'import json, sys
for f in json.load(open(sys.argv[1]))["sourceFiles"]:
    if not f.startswith("6.build/hw_build.lint/generated/"):
        print(f)' "$PROJECT" | sort -u)
  if [ "$want" != "$have" ]; then
    echo "run-lintcrux.sh: the sourceFiles of eduBOS5.lintcrux differ from lintcrux_rtl (sources.sh)" \
      "(< missing, > extra):" >&2
    diff <(echo "$want") <(echo "$have") | grep '^[<>]' >&2
    exit 3
  fi ;;
esac

rm -rf "$GEN"
mkdir -p "$GEN/bin"
# Verible finds the .rules.verible_lint nearest to each file: our rules for
# 2.rtl and 1.labs, copied rather than linked (a Windows checkout turns a
# link into a text file); not tracked
cp "$REPO/6.build/hw_build.lint/run-lint.verible" "$REPO/2.rtl/.rules.verible_lint"
cp "$REPO/6.build/hw_build.lint/run-lint.verible" "$REPO/1.labs/.rules.verible_lint"
# generated stubs and copied Gowin IP: Verible's style rules do not apply (it
# reads the .rules.verible_lint nearest to each file)
printf '%s\n' -explicit-parameter-storage-type -line-length -module-filename \
  -no-trailing-spaces -forbid-defparam -parameter-name-style > "$GEN/.rules.verible_lint"

# ---- black boxes: the vendor primitives -----------------------------------------
# bb <out.sv> <Xilinx primitives> <Gowin primitives>
bb() {
  : > "$1"
  if [ -n "${2// /}" ]; then
    "$PYTHON" "$REPO/6.build/hw_build.lint/gen_xilinx_bb.py" \
      "$("$YOSYS_CONFIG" --datdir)/xilinx" "$1.x" $2 >/dev/null
    cat "$1.x" >> "$1"
  fi
  if [ -n "${3// /}" ]; then
    "$PYTHON" "$REPO/6.build/hw_build.lint/gen_gowin_bb.py" \
      "$("$YOSYS_CONFIG" --datdir)/gowin" "$GOWIN_FAMILY" "$1.g" $3 >/dev/null
    cat "$1.g" >> "$1"
  fi
  rm -f "$1.x" "$1.g"
}
bb "$GEN/bb.sv" "$XILINX_PRIMS" "$LINTCRUX_GOWIN_PRIMS"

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
# svlint: the include paths (INC_DIRS: the wall clock's pieces ROM) by their
# absolute path: svlint too runs in the folder of the first source, where a
# relative one does not resolve
inc=""
for d in $INC_DIRS; do inc="$inc -i $REPO/$d"; done
cat > "$GEN/bin/svlint" <<EOF
#!/bin/sh
[ "\$1" = --version ] && exec "$SVLINT" "\$@"
exec "$SVLINT"$inc "\$@"
EOF
# yosys (the constraints engine): read_slang, the synthesis front end of
# run-lint.sh, for the read_verilog -sv that LintCrux runs: Yosys' own parser
# does not take the SystemVerilog of our packages (a function returning a
# struct, hdmi_pkg.sv). read_slang takes the quotes around the file names as
# part of them: they go (our paths have no spaces)
{ echo '#!/bin/bash'; echo "YOSYS='$YOSYS'"; cat <<'EOF'
a=()
for x in "$@"; do
  case $x in
    "read_verilog -sv "*)
      r=${x%%;*}
      rest=${x#"$r"}
      r=${r#read_verilog -sv }
      x="read_slang ${r//\"/}$rest" ;;
  esac
  a+=("$x")
done
exec "$YOSYS" "${a[@]}"
EOF
} > "$GEN/bin/yosys"
chmod +x "$GEN/bin/slang" "$GEN/bin/svlint" "$GEN/bin/yosys"

# ---- a project per lab top ------------------------------------------------------
# lab_project <label:top>: writes $GEN/<label>.lintcrux from top_rtl, its black
# boxes and its pin constraints
lab_project() {
  local label=${1%%:*} top=${1##*:} d f cst prims="" files=""
  d=$GEN/$label
  mkdir -p "$d/ip"
  for f in $(cd "$REPO" && top_rtl 2.rtl "$label"); do
    f=$(realpath -m --relative-to="$REPO" "$REPO/$f")
    case $f in  # generated: Gowin's IP, the PeakRDL CSR package
      */gowin_*/* | 6.build/csr_build/generated-files/*)
        cp "$REPO/$f" "$d/ip/"; f=${d#"$REPO/"}/ip/$(basename "$f") ;;
    esac
    files="$files $f"
  done
  # the Gowin primitives its files instantiate: a stub no file instantiates
  # would be a second top
  for f in $GOWIN_PRIMS; do
    (cd "$REPO" && grep -qE "^[[:space:]]*$f[[:space:]]*(#|[A-Za-z_])" $files) && prims="$prims $f"
  done
  bb "$d/bb.sv" "" "$prims"
  [ -s "$d/bb.sv" ] && files="${d#"$REPO/"}/bb.sv $files"
  # the pin constraints, with the negative pin of each differential pair
  # spelled out: Gowin places a pair from its positive port,
  # IO_LOC "hdmi_clk_p" 33,34, and the _n port takes the second pin; LintCrux
  # reads only the first and reports the _n port as unconstrained. And the
  # SDRAM pins in the package, which have no IO_LOC
  cst=$(cd "$REPO" && top_cst . "$1")
  "$PYTHON" - "$REPO/$cst" "$d/$(basename "$cst")" <<'EOF'
import re, sys
src, dest = sys.argv[1:3]
out = []
for line in open(src):
    out.append(line)
    m = re.match(r'\s*IO_LOC\s+"(\w+)_p(\[\d+\])?"\s+(\w+)\s*,\s*(\w+)\s*;', line)
    if m:
        out.append('IO_LOC "%s_n%s" %s;  // run-lintcrux.sh: the pair\'s second pin\n'
                   % (m.group(1), m.group(2) or '', m.group(4)))
    # the SDRAM inside the GW2AR-18 package (lab 12): no IO_LOC, Gowin and
    # Apicula place O_sdram_* and IO_sdram_dq by name; LintCrux wants a pin
    m = re.match(r'\s*IO_PORT\s+"((?:O|IO)_sdram_\w+(?:\[\d+\])?)"', line)
    if m:
        out.append('IO_LOC "%s" pkg_%s;  // run-lintcrux.sh: placed by its name\n'
                   % (m.group(1), re.sub(r'\W', '_', m.group(1))))
open(dest, 'w').write(''.join(out))
EOF
  "$PYTHON" - "$PROJECT" "$GEN/$label.lintcrux" "$label" "$top" \
    "${d#"$REPO/"}/$(basename "$cst")" "$INC_DIRS" $files <<'EOF'
import json, os, sys
project, dest, label, top, cst, inc = sys.argv[1:7]
p = json.load(open(project))
root = os.path.dirname(os.path.abspath(project))
# LintCrux takes the paths relative to the folder of the project file
rel = lambda f: os.path.relpath(os.path.join(root, f), os.path.dirname(os.path.abspath(dest)))
p.update({
    'name': label, 'projectId': 'eduBOS5-' + label,
    'sourceFiles': [rel(f) for f in sys.argv[7:]], 'includePaths': [rel(f) for f in inc.split()],
    'topModule': top, 'constraintFiles': [rel(cst)],
})
p['enabledEngineIds'] = p['enabledEngineIds'] + ['constraints']
vl = p['perEngineOptions']['verilator']
vl['waiverFiles'] = [os.path.join(root, f) for f in vl.get('waiverFiles', [])]
json.dump(p, open(dest, 'w'), indent=2)
EOF
}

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
  --svlint-path=$GEN/bin/svlint --yosys-path=$GEN/bin/yosys"

cd "$REPO"
if [ "${OPTS[0]:-}" = baseline ]; then
  exec "$LINTCRUX" baseline "${OPTS[@]:1}" $ENGINES --config="$GEN/paths.lintcrux" "$PROJECT"
fi

# ---- run each project -----------------------------------------------------------
status=0 summary="" sarifs=()
for t in $TOPS; do
  if [ "$t" = eduBOS5 ]; then
    name=eduBOS5 proj=$PROJECT cfg=(--config="$GEN/paths.lintcrux")
  else
    name=${t%%:*} proj=$GEN/$name.lintcrux cfg=()
    lab_project "$t"
  fi
  s=()
  [ -z "$SARIF" ] || { s=(--sarif "$GEN/$name.sarif"); sarifs+=("$GEN/$name.sarif"); }
  echo "== $name"
  set +e
  trap - ERR
  "$LINTCRUX" $ENGINES "${cfg[@]}" --baseline "$BASELINE" "${s[@]}" "${OPTS[@]}" "$proj"
  rc=$?
  set -e
  on_err
  summary="$summary  $name: exit $rc"$'\n'
  # the worst: a failed run (3, 64, ...) over new findings (2) over findings (1)
  case $rc in
    0|1|2) case $status in 0|1|2) [ $rc -le $status ] || status=$rc ;; esac ;;
    *) case $status in 0|1|2) status=$rc ;; esac ;;
  esac
done

if [ -n "$SARIF" ]; then
  # LintCrux 1.2's constraints engine writes its file paths relative to the
  # project file (../../../1.labs/...), the other engines relative to the
  # repository: all relative to the repository, as code scanning needs them
  "$PYTHON" - "$SARIF" "${GEN#"$REPO/"}" "${sarifs[@]}" <<'EOF'
import json, os, sys
dest, gen, parts = sys.argv[1], sys.argv[2], sys.argv[3:]
out = None
for f in parts:
    if not os.path.exists(f):
        continue
    s = json.load(open(f))
    for run in s.get('runs', []):
        for r in run.get('results', []):
            for loc in r.get('locations', []):
                a = loc.get('physicalLocation', {}).get('artifactLocation', {})
                if a.get('uri', '').startswith('../'):
                    a['uri'] = os.path.normpath(os.path.join(gen, a['uri']))
    if out is None:
        out = s
    else:
        out['runs'] += s.get('runs', [])
json.dump(out or {'version': '2.1.0', 'runs': []}, open(dest, 'w'), indent=2)
EOF
fi
printf '\n== summary\n%s' "$summary"
exit $status

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Ported from: wireguard-fpga (3.build/lintcrux_build)
# -----------------------------------------------------------------------------
