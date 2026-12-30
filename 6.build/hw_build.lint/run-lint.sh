#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lint of our RTL (LINT_TOPS and own_rtl in sources.sh): eduBOS5 in each
# configuration a user can build, and eduSOC in both its tops (eduSOC_top, eduSOC_fcapz_top). Syntax and limited semantic checks with a
# set of opensource tools, run in this order:
#
#   tags       every /*LINT:OK*/ sits on an output port, every unique and
#              priority case of our RTL has a default, and our RTL has no
#              `timescale, timeunit or timeprecision (no tool needed)
#   verilator  Verilator --lint-only -Wall: unused/undriven signals, widths,
#              implicit nets, multiple drivers, blocking vs non-blocking, case
#   yosys      Yosys check on the read_slang netlist: combinational loops,
#              conflicting drivers, used-but-undriven wires, latches
#   reset      Yosys netlist and run-lint-reset.py: a control flop or flag with
#              no reset (data and address flops need none: waived by name)
#   init       Yosys netlist after proc and run-lint-init.py: an initial value
#              on an output port or a signal (initializer or initial block);
#              start values come from the reset. Memory contents are allowed
#   ram        Yosys memory_libmap of each family in RAM_FAMILIES (synth_xilinx,
#              synth_gowin, synth_gatemate; a Gowin design, GOWIN_TOPS, Gowin
#              only) and run-lint-ram.py: a memory mapped to block or LUT RAM
#              with read-first or transparency logic built in fabric; a
#              shallow memory in block RAM or a deep one in LUT RAM (LUT RAM
#              up to 64 words on Gowin, 256 on Xilinx; RAM_LUT_MAX_DEPTH_*)
#   iob        the same netlist as reset, and run-lint-iob.py, on each chip
#              top (CHIP_TOPS: both eduSOC tops, the labs): every data pin reaches its flop
#              directly (input: pin to D; output: Q to pin and nothing else),
#              so the flop can sit in the I/O block
#   strobe     the same netlist as reset, and run-lint-strobe.py: every tick,
#              strobe and clock enable (by name: tick, *_tick, strobe_*,
#              *_stb, *_pulse, *_ce, clk_en, ...) is a flop's output, not
#              logic
#   checkrtl   Yosys plugin checkrtl (chipsalliance/uhdm2rtlil) on the netlist
#              of each top: clock and reset domain crossings, reset
#              synchronizers, logic on asynchronous resets, clocks used as
#              data, gated clocks, registers with no reset that steer
#              themselves or control (xctrl), and the clocks of the top's timing
#              constraints (rule sdc; top_sdc in sources.sh)
#              (run-lint-checkrtl.py). A black box with a model in
#              checkrtl_models (CLKDIV, OSER10, ...) is that RTL here
#   slang      slang -Wextra: strict IEEE parse and elaboration, second
#              opinion; every error is a finding. The chip view through
#              read_slang (the synthesis front end), the simulation view
#              through standalone slang: read_slang rejects simulation-only
#              constructs ($value$plusargs, strings, reals, SVA action blocks)
#   verible    Verible style rules (run-lint.verible) on our own RTL: our case
#              rule -- signals and ports lower case, constants UPPER case --
#              and Verible's defaults
#
# The phase names and helpers are those of openPCIE, openCologne-PCIE and
# wireguard-fpga (run-lint-ram.py, run-lint-iob.py, run-lint-reset.py,
# run-lint-checkrtl.py: the same files). Their Vivado phases (cdc,
# check-timing, methodology) do not apply here: they are for AMD parts, eduSOC
# is a Gowin one.
#
# usage:  bash run-lint.sh [phase ...]    default: all phases
#         VIEW=sim bash run-lint.sh        lint the simulation view: RVFI
#                                          (RISCV_FORMAL) and the SVA checks
#                                          (EDUBOS5_CHECK) compiled in;
#                                          default chip: SYNTHESIS
#         LINT_TOPS="top[@P=V,...] ..." bash run-lint.sh
#                                          the tops (and parameters) to
#                                          elaborate (default: sources.sh)
#
# A phase whose tool is not found is skipped, and a skipped phase fails the run;
# only LINT_ALLOW_SKIP=1, outside CI, accepts it, for a partial local check. A
# phase that does not apply to the selected view or tops is reported not
# applicable and does not fail. The tool commands can be overridden:
# VERILATOR, YOSYS (+ YOSYS_ARGS), YOSYS_CONFIG, SLANG, PYTHON, VERIBLE, and
# CHECKRTL, the checkrtl plugin: a .so built for this Yosys (a Yosys plugin
# runs only in the Yosys it was built for), default checkrtl, the one in
# Yosys' plugins directory. Not there: the phase is skipped; there but does
# not load, or CHECKRTL set and not there: it fails.
# read_slang is built into the OSS CAD Suite and openXC7 Yosys (a plugin in
# older ones): when YOSYS_ARGS is not set, it is "" if the Yosys has
# read_slang, else "-m slang". Standalone slang (SLANG, default slang) is in
# the OSS CAD Suite. The vendor primitives come from the Yosys library
# (yosys-config --datdir), as blackboxes (gen_xilinx_bb.py, gen_gowin_bb.py).
#
# Sources are copied into a work directory (LINT_WORK, default mktemp -d) and
# every tool gets relative paths. Logs stay there: <phase>.log is the tool
# output, <phase>.findings the findings left after the waivers. A mktemp
# directory is removed when the run passes, and kept, its path printed, when
# the run fails or is stopped; a LINT_WORK one is always kept.
#
# Accepted findings are waived in two ways, each one reviewed:
#   - inline, on an unused output of an instance:  .PIN (/*LINT:OK*/)
#     waives the findings about that pin, from any phase; the tags phase flags
#     a /*LINT:OK*/ on an input, so it cannot hide a floating input
#   - run-lint-waivers.txt (or LINT_WAIVERS=<file>), for findings without a
#     source line of ours (generated code, ...)
# Exit status is non-zero when any phase has findings that are not waived, when
# its tool exits with a status that is not one of its normal ones, or when it
# stops before the step it reports on (FAILED in the summary): "0 finding(s)"
# always means the phase really ran and the tool exited normally.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$HERE/../..
. "$HERE/sources.sh"
TOPS=$(echo ${LINT_TOPS})  # one line, one space between the tops
[ -n "${TOPS//[[:space:]]/}" ] || { echo "run-lint.sh: LINT_TOPS is empty" >&2; exit 2; }
VERILATOR=${VERILATOR:-verilator}
YOSYS=${YOSYS:-yosys}
YOSYS_CONFIG=${YOSYS_CONFIG:-yosys-config}
PYTHON=${PYTHON:-python3}
if [ -z "${YOSYS_ARGS+set}" ]; then
  if "$YOSYS" -p 'help read_slang' 2>/dev/null | grep -q 'read_slang \['; then
    YOSYS_ARGS=""
  else
    YOSYS_ARGS="-m slang"
  fi
fi
SLANG=${SLANG:-slang}
# a phase fails on a plugin that was asked for (CHECKRTL set) and is not there
CHECKRTL_SET=${CHECKRTL:+1}
CHECKRTL=${CHECKRTL:-checkrtl}
case $CHECKRTL in */*) CHECKRTL=$(realpath -m "$CHECKRTL") ;; esac
VERIBLE=${VERIBLE:-verible-verilog-lint}
VIEW=${VIEW:-chip}
case $VIEW in
  chip) VL_DEFS="-DSYNTHESIS"; SL_DEFS="-D SYNTHESIS" ;;
  sim)  VL_DEFS="-DRISCV_FORMAL -DEDUBOS5_CHECK"
        SL_DEFS="-D RISCV_FORMAL -D EDUBOS5_CHECK" ;;
  *) echo "VIEW must be chip or sim, got \"$VIEW\""; exit 1 ;;
esac

WAIVERS=${LINT_WAIVERS:-$HERE/run-lint-waivers.txt}
# absolute now: the script changes into the work directory later, where a
# relative LINT_WAIVERS would point elsewhere (and drop every waiver)
WAIVERS=$(readlink -m -- "$WAIVERS") || { echo "run-lint.sh: cannot resolve LINT_WAIVERS" >&2; exit 2; }
if [ -n "${LINT_WAIVERS:-}" ] && [ ! -f "$WAIVERS" ]; then
  echo "run-lint.sh: cannot read LINT_WAIVERS=$WAIVERS" >&2; exit 2
fi
PHASE_NAMES="tags verilator yosys reset init ram iob strobe checkrtl slang verible"
PHASES=${*:-$PHASE_NAMES}
[ -n "${PHASES//[[:space:]]/}" ] || { echo "run-lint.sh: no phases selected" >&2; exit 2; }
for ph in $PHASES; do
  case " $PHASE_NAMES " in *" $ph "*) ;; *) echo "unknown phase: $ph ($PHASE_NAMES)"; exit 2 ;; esac
done

# A skipped phase (tool not found) fails the run; only LINT_ALLOW_SKIP=1, outside
# CI, accepts it, for a partial local check (printed PARTIAL). A not-applicable
# phase (the view does not use it) does not fail.
ALLOW_SKIP=0
if [ "${LINT_ALLOW_SKIP:-}" = 1 ]; then
  if [ -n "${CI:-}" ] && [ "${CI}" != false ]; then
    echo "LINT_ALLOW_SKIP=1 is ignored under CI (CI=$CI): every phase must run"
  else
    ALLOW_SKIP=1
  fi
fi

# A work directory is ours only with our marker; the marker and the lock must be
# plain files (no symlink, no hard link), so opening them can never touch a file
# elsewhere. A non-empty directory the script did not make is refused, and a
# second run on the same directory is refused too (flock).
W=${LINT_WORK:-$(mktemp -d)}
# a mktemp work directory goes when the run passes; when it fails or is
# stopped, the work directory stays and its path is printed
LINT_PASSED=0
lint_leave() {
  if [ $LINT_PASSED = 0 ]; then echo "run-lint.sh: work directory kept: $W"
  elif [ -z "${LINT_WORK:-}" ]; then rm -rf "$W"; fi
}
trap lint_leave EXIT
trap 'echo; echo "run-lint.sh: stopped"; exit 130' INT TERM
mkdir -p "$W" || { echo "run-lint.sh: cannot create the work directory $W" >&2; exit 2; }
W=$(cd "$W" && pwd -P) || exit 2
MARK=.run-lint-work
LOCK=.run-lint.lock
MARK_TOKEN="run-lint.sh work directory v1"
for own in "$MARK" "$LOCK"; do
  if [ -L "$W/$own" ] || { [ -e "$W/$own" ] && { [ ! -f "$W/$own" ] || [ "$(stat -c %h -- "$W/$own")" != 1 ]; }; }; then
    echo "run-lint.sh: $W/$own is a link or not a plain file: not a work directory" >&2; exit 2
  fi
done
if [ -e "$W/$MARK" ] && [ "$(cat "$W/$MARK" 2>/dev/null)" != "$MARK_TOKEN" ]; then
  echo "run-lint.sh: $W/$MARK is not a run-lint.sh marker; give a new directory" >&2; exit 2
fi
if [ ! -e "$W/$MARK" ] && [ -n "$(ls -A "$W")" ]; then
  echo "run-lint.sh: LINT_WORK=$W is not empty and was not made by run-lint.sh; give an empty or new directory" >&2; exit 2
fi
case "$WAIVERS" in "$W"/*)
  echo "run-lint.sh: LINT_WAIVERS must be outside LINT_WORK ($W)" >&2; exit 2 ;;
esac
command -v flock >/dev/null 2>&1 || { echo "run-lint.sh: flock (util-linux) is needed to lock the work directory" >&2; exit 2; }
exec 9>>"$W/$LOCK" || { echo "run-lint.sh: cannot create $W/$LOCK" >&2; exit 2; }
flock -n 9 || { echo "run-lint.sh: LINT_WORK=$W is in use by another run-lint.sh; wait or give another directory" >&2; exit 2; }
printf '%s\n' "$MARK_TOKEN" > "$W/$MARK" || { echo "run-lint.sh: cannot write $W/$MARK" >&2; exit 2; }

clean_outputs() {
  local f
  for f in "$W"/*.log "$W"/*.out "$W"/*.findings "$W"/*.all "$W"/*.inline "$W"/*.waivers \
           "$W"/*.raw "$W"/*.hard "$W"/*.json "$W"/*.mem "$W"/*.lat "$W"/*.sdc "$W"/bb.sv "$W"/bb.tmp \
           "$W"/lint_ok.txt "$W"/tops_per_file.txt "$W"/waive.vlt "$W"/run-lint.verible; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    if [ -d "$f" ] && [ ! -L "$f" ]; then
      echo "run-lint.sh: output path $f is a directory; give a new work directory" >&2; exit 2
    fi
    rm -f -- "$f" || { echo "run-lint.sh: cannot remove stale $f" >&2; exit 2; }
  done
}

# ---- work copy ----------------------------------------------------------------
# a reused LINT_WORK keeps no stale sources, stubs or netlists (iob reads
# reset's netlist when both run)
rm -rf "$W/2.rtl" "$W/bb.sv" "$W"/reset*.json "$W"/init*.json "$W"/ram*.json || exit 2
cp -r "$REPO/2.rtl" "$W/" || { echo "run-lint.sh: cannot copy the RTL sources" >&2; exit 2; }
# the HDMI labs: their tops (their core is in 2.rtl/1.lib/video/hdmi)
rm -rf "$W/1.labs" || exit 2
mkdir -p "$W/1.labs/02.HDMI123" &&
  for d in "$REPO"/1.labs/02.HDMI123/LAB_*/; do
    mkdir -p "$W/1.labs/02.HDMI123/$(basename "$d")/1.gowin" &&
      cp -r "$d/1.gowin/src" "$W/1.labs/02.HDMI123/$(basename "$d")/1.gowin/" || exit 2
  done || { echo "run-lint.sh: cannot copy the HDMI labs" >&2; exit 2; }
# lab 3, the fake frame buffer: its IP core and its top
mkdir -p "$W/1.labs/03.fake-frame-buffer/1.gowin" &&
  cp -r "$REPO/1.labs/03.fake-frame-buffer/0.ffb-core" "$W/1.labs/03.fake-frame-buffer/" &&
  cp -r "$REPO/1.labs/03.fake-frame-buffer/1.gowin/src" "$W/1.labs/03.fake-frame-buffer/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 3 (fake frame buffer)" >&2; exit 2; }
# lab 20, videosprites: the parts' tops and blocks (they use lab 3's, above);
# a part with no RTL of its own (5: a program on part 4's) has no src
for d in "$REPO"/1.labs/20.videosprites/LAB_[1-9]---*/; do
  [ -d "$d/1.gowin/src" ] || continue
  mkdir -p "$W/1.labs/20.videosprites/$(basename "$d")/1.gowin" &&
    cp -r "$d/1.gowin/src" "$W/1.labs/20.videosprites/$(basename "$d")/1.gowin/" || exit 2
done || { echo "run-lint.sh: cannot copy lab 20 (videosprites)" >&2; exit 2; }
# the GPIO labs: the blinkers (0 to 2), LED patterns and buttons (3): their
# tops and blocks
for G in "$REPO"/1.labs/00.GPIO-LED-PushButton/LAB_[0-3]---*/; do
  G=${G#"$REPO"/}
  mkdir -p "$W/$G/1.gowin" && cp -r "$REPO/$G/1.gowin/src" "$W/$G/1.gowin/" ||
    { echo "run-lint.sh: cannot copy $G" >&2; exit 2; }
done
# lab 4, the wall clock: its top, blocks and pieces ROM (INC_DIRS)
mkdir -p "$W/1.labs/04.wall-clock/1.gowin" &&
  cp -r "$REPO/1.labs/04.wall-clock/1.gowin/src" "$W/1.labs/04.wall-clock/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 4 (wall clock)" >&2; exit 2; }
# lab 7, UART: its top and blocks
mkdir -p "$W/1.labs/07.UART/1.gowin" &&
  cp -r "$REPO/1.labs/07.UART/1.gowin/src" "$W/1.labs/07.UART/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 7 (UART)" >&2; exit 2; }
# lab 10, SPI master: its top and blocks (it uses lab 7's uart_tx)
mkdir -p "$W/1.labs/10.SPI_master/1.gowin" &&
  cp -r "$REPO/1.labs/10.SPI_master/1.gowin/src" "$W/1.labs/10.SPI_master/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 10 (SPI master)" >&2; exit 2; }
# lab 11, I2C master: its top and blocks (it uses lab 7's uart_tx)
mkdir -p "$W/1.labs/11.I2C_master/1.gowin" &&
  cp -r "$REPO/1.labs/11.I2C_master/1.gowin/src" "$W/1.labs/11.I2C_master/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 11 (I2C master)" >&2; exit 2; }
# lab 12, SDRAM: its top and blocks (it uses lab 7's uart_tx)
mkdir -p "$W/1.labs/12.SDRAM/1.gowin" &&
  cp -r "$REPO/1.labs/12.SDRAM/1.gowin/src" "$W/1.labs/12.SDRAM/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 12 (SDRAM)" >&2; exit 2; }
# lab 13, solid storage: each part's top and blocks, and the text_printer
# they share (0.common; both use lab 7's uart_tx)
mkdir -p "$W/1.labs/13.solid-storage" &&
  cp -r "$REPO/1.labs/13.solid-storage/0.common" "$W/1.labs/13.solid-storage/" ||
  { echo "run-lint.sh: cannot copy lab 13 (solid storage)" >&2; exit 2; }
for d in "$REPO"/1.labs/13.solid-storage/LAB_[12]---*/; do
  mkdir -p "$W/1.labs/13.solid-storage/$(basename "$d")/1.gowin" &&
    cp -r "$d/1.gowin/src" "$W/1.labs/13.solid-storage/$(basename "$d")/1.gowin/" ||
    { echo "run-lint.sh: cannot copy lab 13 ($d)" >&2; exit 2; }
done
# lab 14, I2S master: its top and blocks
mkdir -p "$W/1.labs/14.I2S_master/1.gowin" &&
  cp -r "$REPO/1.labs/14.I2S_master/1.gowin/src" "$W/1.labs/14.I2S_master/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 14 (I2S master)" >&2; exit 2; }
# lab 15, soundbeeps: its top, package and tune player
mkdir -p "$W/1.labs/15.soundbeeps/1.gowin" &&
  cp -r "$REPO/1.labs/15.soundbeeps/1.gowin/src" "$W/1.labs/15.soundbeeps/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 15 (soundbeeps)" >&2; exit 2; }
# lab 16, soundmath-minus: its top, package and player
mkdir -p "$W/1.labs/16.soundmath-minus/1.gowin" &&
  cp -r "$REPO/1.labs/16.soundmath-minus/1.gowin/src" "$W/1.labs/16.soundmath-minus/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 16 (soundmath-minus)" >&2; exit 2; }
# lab 17, soundmath-plus: its top, package and player
mkdir -p "$W/1.labs/17.soundmath-plus/1.gowin" &&
  cp -r "$REPO/1.labs/17.soundmath-plus/1.gowin/src" "$W/1.labs/17.soundmath-plus/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 17 (soundmath-plus)" >&2; exit 2; }
# lab 18, soundsprites: its top, package, recordings, memories and player
mkdir -p "$W/1.labs/18.soundsprites/1.gowin" &&
  cp -r "$REPO/1.labs/18.soundsprites/1.gowin/src" "$W/1.labs/18.soundsprites/1.gowin/" &&
  for d in "$REPO"/1.labs/18.soundsprites/LAB_[3-5]---*/; do
    p=$W/1.labs/18.soundsprites/$(basename "$d")/1.gowin
    mkdir -p "$p" && cp -r "$d/1.gowin/src" "$p/" && { cp "$d"/1.gowin/*.gprj "$p/" 2> /dev/null || true; } || exit 2
  done ||
  { echo "run-lint.sh: cannot copy lab 18 (soundsprites)" >&2; exit 2; }
# lab 19, OPL3: upstream opl3_fpga, our blocks and tables (0.common), and
# parts 2 to 7 and 11: their Gowin projects (the file lists), RTL and
# constraints; part 11's chip (0.common/opl3-small);
# part 8 (eduSOC): its RTL and constraints
O=1.labs/19.soundblaster
mkdir -p "$W/$O/0.common/opl3" "$W/$O/0.common/opl3-small" &&
  cp -r "$REPO/$O/opl3_fpga" "$W/$O/" &&
  cp "$REPO/$O"/0.common/*.sv "$REPO/$O"/0.common/*.vh "$W/$O/0.common/" &&
  cp "$REPO/$O"/0.common/opl3/*.sv "$W/$O/0.common/opl3/" &&
  cp "$REPO/$O"/0.common/opl3-small/*.sv "$W/$O/0.common/opl3-small/" &&
  for d in "$REPO/$O"/LAB_[2-7]---*/ "$REPO/$O"/LAB_11---*/; do
    mkdir -p "$W/$O/$(basename "$d")/1.gowin" &&
      cp -r "$d/1.gowin/src" "$d/1.gowin/constraints" "$d"/1.gowin/*.gprj \
        "$W/$O/$(basename "$d")/1.gowin/" || exit 2
  done &&
  for d in "$REPO/$O"/LAB_8---*/ "$REPO/$O"/LAB_10---*/; do
    mkdir -p "$W/$O/$(basename "$d")/1.gowin" &&
      cp -r "$d/1.gowin/src" "$d/1.gowin/constraints" "$W/$O/$(basename "$d")/1.gowin/" || exit 2
  done || { echo "run-lint.sh: cannot copy lab 19 (OPL3)" >&2; exit 2; }
# lab 21, the full game: its RTL (its registers generated, too)
mkdir -p "$W/1.labs/21.TetriSaraj-Full/1.gowin" &&
  cp -r "$REPO/1.labs/21.TetriSaraj-Full/1.gowin/src" "$W/1.labs/21.TetriSaraj-Full/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 21 (the full game)" >&2; exit 2; }
# lab 22, step 3: the MAC array (its registers generated, too)
mkdir -p "$W/1.labs/22.soundmind/LAB_3---MacArray/1.gowin" &&
  cp -r "$REPO/1.labs/22.soundmind/LAB_3---MacArray/1.gowin/src" \
    "$W/1.labs/22.soundmind/LAB_3---MacArray/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 22 (the MAC array)" >&2; exit 2; }
# lab 22, step 4: the MAC as an instruction
mkdir -p "$W/1.labs/22.soundmind/LAB_4---MacInstruction/1.gowin" &&
  cp -r "$REPO/1.labs/22.soundmind/LAB_4---MacInstruction/1.gowin/src" \
    "$W/1.labs/22.soundmind/LAB_4---MacInstruction/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 22 (the MAC instruction)" >&2; exit 2; }
# lab 22, step 6: X as a ring (its registers generated)
mkdir -p "$W/1.labs/22.soundmind/LAB_6---MacRing/1.gowin" &&
  cp -r "$REPO/1.labs/22.soundmind/LAB_6---MacRing/1.gowin/src" \
    "$W/1.labs/22.soundmind/LAB_6---MacRing/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 22 (the ring)" >&2; exit 2; }
mkdir -p "$W/1.labs/22.soundmind/LAB_7---GumbelDraw/1.gowin" &&
  cp -r "$REPO/1.labs/22.soundmind/LAB_7---GumbelDraw/1.gowin/src" \
    "$W/1.labs/22.soundmind/LAB_7---GumbelDraw/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 22 (the draw)" >&2; exit 2; }
# lab 22, step 9: the arranger's 16 voices (their registers generated)
mkdir -p "$W/1.labs/22.soundmind/LAB_9---Arranger/1.gowin" &&
  cp -r "$REPO/1.labs/22.soundmind/LAB_9---Arranger/1.gowin/src" \
    "$W/1.labs/22.soundmind/LAB_9---Arranger/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 22 (the arranger)" >&2; exit 2; }
# lab 22, bonus 3: the result queue (its registers generated)
mkdir -p "$W/1.labs/22.soundmind/BONUS_3---RingCounters/1.gowin" &&
  cp -r "$REPO/1.labs/22.soundmind/BONUS_3---RingCounters/1.gowin/src" \
    "$W/1.labs/22.soundmind/BONUS_3---RingCounters/1.gowin/" ||
  { echo "run-lint.sh: cannot copy lab 22 (the result queue)" >&2; exit 2; }
# the CPU123 labs: each lab's RTL (labs 1 to 9 and 13 to 15; labs 10 to 12
# own), and the RTL they share (0.common)
mkdir -p "$W/1.labs/06.CPU123/0.common" &&
  cp "$REPO"/1.labs/06.CPU123/0.common/*.sv "$W/1.labs/06.CPU123/0.common/" ||
  { echo "run-lint.sh: cannot copy the CPU123 labs" >&2; exit 2; }
for d in "$REPO"/1.labs/06.CPU123/LAB_0[1-9]---*/ "$REPO"/1.labs/06.CPU123/LAB_1[3-5]---*/; do
  mkdir -p "$W/1.labs/06.CPU123/$(basename "$d")/1.gowin" &&
    cp -r "$d/1.gowin/src" "$W/1.labs/06.CPU123/$(basename "$d")/1.gowin/" || exit 2
done || { echo "run-lint.sh: cannot copy the CPU123 labs" >&2; exit 2; }
# eduSOC's generated files: the PeakRDL CSR, the firmware image (INC_DIRS),
# the font (font_pkg)
rm -rf "$W/6.build" || exit 2
mkdir -p "$W/6.build/csr_build/generated-files" "$W/6.build/sw_build" &&
  cp "$REPO"/6.build/csr_build/generated-files/{csr_pkg,csr}.sv "$W/6.build/csr_build/generated-files/" &&
  cp "$REPO"/6.build/sw_build/{imem.INIT.vh,font_pkg.sv} "$W/6.build/sw_build/" ||
  { echo "run-lint.sh: cannot copy the generated CSR, firmware image and font (6.build)" >&2; exit 2; }
cd "$W"
clean_outputs

# A top is "module" or "module@NAME=VALUE,NAME=VALUE", with an optional
# "label:" first (its file list, when several tops share a module name): its
# module, its parameters (each tool its own way) and a name for its logs
t_lab() { echo "${1%%@*}"; }
t_mod() { local m=${1%%@*}; echo "${m##*:}"; }
t_par() { [[ $1 == *@* ]] && echo "${1#*@}" | tr ',' ' '; }
t_tag() { echo "$1" | tr -c 'A-Za-z0-9_\n' '_'; }
vl_par() { local p; for p in $(t_par "$1"); do echo -n "-G$p "; done; }
sl_par() { local p; for p in $(t_par "$1"); do echo -n "-G $p "; done; }
top_sv() { local l; l=$(t_lab "$1"); top_rtl 2.rtl "${l%%:*}" | tr '\n' ' '; }
for t in $TOPS; do
  top_sv "$t" > /dev/null || { echo "run-lint.sh: no file list for top $t" >&2; exit 2; }
done
ALL=$(for t in $TOPS; do top_sv "$t"; done | tr ' ' '\n' | awk 'NF && !seen[$0]++' | tr '\n' ' ')
OWN=$(own_rtl 2.rtl | tr '\n' ' ')
[ -n "${ALL//[[:space:]]/}" ] || { echo "run-lint.sh: the design file list is empty" >&2; exit 2; }
INC="${INC_DIRS:-2.rtl}"
VL_INC=$(for d in $INC; do printf -- '-I%s ' "$d"; done)   # each include directory
SL_INC=$(for d in $INC; do printf -- '-I %s ' "$d"; done)

have() { command -v "$1" >/dev/null 2>&1; }
declare -A RESULT
skip() { RESULT[$1]="skipped ($2)"; echo "-- $1: skipped, $2"; }
na() { RESULT[$1]="not applicable ($2)"; echo "-- $1: not applicable, $2"; }

# waiver regexes of one phase: the lines "<phase> <regex>" of the waivers file;
# a regex that never matches keeps grep -v -f from dropping every line when
# the phase has no waiver. A "<phase>" line with no regex is an error, not an
# empty regex that matches everything.
waivers() {
  echo '^$'
  [ -f "$WAIVERS" ] || return 0
  awk -v ph="$1" '{ sub(/\r$/, "") }
       $1 == ph { if (NF < 2) { print "waiver line " FNR " has no regex" > "/dev/stderr"; bad = 1; next }
                  sub(/^[ \t]*[^ \t]+[ \t]+/, ""); print }
       END { exit bad }' "$WAIVERS"
}

# inline waivers .PIN (/*LINT:OK*/), as file:line:PIN (the first line keeps
# awk's NR==FNR test working when there is none)
{ echo "#"
  grep -n -o -E '\.[A-Za-z_][A-Za-z0-9_]*[[:space:]]*\([[:space:]]*/\*LINT:OK\*/[[:space:]]*\)' $ALL |
    sed -E 's/^([^:]*:[0-9]+):\.([A-Za-z0-9_]*).*/\1:\2/'
} > lint_ok.txt

found() {  # $1 phase; one finding per line on stdin (not a pipe: RESULT must stay
           # in this shell); $2 optional file of hard findings (no waiver may remove)
  local phase=$1 hard=${2:-} err="" grc t i w n
  if ! awk '!seen[$0]++' > "$phase.all"; then  # dedup across tops
    failed "$phase" "cannot write $phase.all"; return 1
  fi
  # drop findings about a pin waived inline: file:line plus the 'PIN' the tools
  # quote (Windows tools print \ in paths)
  if ! awk 'NR == FNR { ok[$0] = 1; next }
       { l = $0; gsub(/\\/, "/", l)
         if (match(l, /[A-Za-z0-9_.\/&-]+\.s?v:[0-9]+/)) {  # & too: CPU123 lab folders
           k = substr(l, RSTART, RLENGTH)
           if (match(l, /\047[A-Za-z_][A-Za-z0-9_]*\047/) && (k ":" substr(l, RSTART + 1, RLENGTH - 2)) in ok) next
         }
         print }' lint_ok.txt "$phase.all" > "$phase.inline"; then
    failed "$phase" "cannot write $phase.inline"; return 1
  fi
  if ! waivers "$phase" > "$phase.waivers"; then err="$err waivers-file"; fi
  grep -E -v -f "$phase.waivers" "$phase.inline" > "$phase.findings"
  grc=$?
  [ $grc -le 1 ] || err="$err waiver-regex"
  if ! t=$(wc -l < "$phase.all"); then failed "$phase" "cannot read $phase.all"; return 1; fi
  if ! i=$(wc -l < "$phase.inline"); then failed "$phase" "cannot read $phase.inline"; return 1; fi
  if ! w=$(wc -l < "$phase.findings"); then failed "$phase" "cannot write $phase.findings"; return 1; fi
  # hard findings are added after the filters, so no waiver line can remove them
  if [ -n "$hard" ] && [ -s "$hard" ]; then
    if ! sed "s|^|$phase: |" "$hard" >> "$phase.findings"; then
      failed "$phase" "cannot read $hard"; return 1
    fi
  fi
  if [ -n "$err" ]; then
    if ! echo "$phase: filter step failed:$err (a bad regex in $WAIVERS?)" >> "$phase.findings"; then
      failed "$phase" "cannot write $phase.findings"; return 1
    fi
    RESULT[$phase]="FAILED (filter:$err), see $W/$phase.findings"
    echo "-- $phase: FAILED, filter:$err"
    return 1
  fi
  if ! n=$(wc -l < "$phase.findings"); then failed "$phase" "cannot read $phase.findings"; return 1; fi
  RESULT[$phase]="$n finding(s), $((t - w)) waived ($((t - i)) inline)"
  [ "$n" -eq 0 ] || RESULT[$phase]+=", see $W/$phase.findings"
  echo "-- $phase: $n finding(s), $((t - w)) waived ($((t - i)) inline)"
}

# Vendor primitive stubs as black boxes, for the tags, Verilator, Yosys and
# slang phases: Xilinx (XILINX_PRIMS) and Gowin (GOWIN_PRIMS) ones
bb() {
  [ -s bb.sv ] && return 0
  have "$YOSYS_CONFIG" || return 1
  local d
  d=$("$YOSYS_CONFIG" --datdir) || return 1
  : > bb.tmp
  if [ -n "${XILINX_PRIMS// /}" ]; then
    "$PYTHON" "$HERE/gen_xilinx_bb.py" "$d/xilinx" bb.x.tmp $XILINX_PRIMS >/dev/null &&
      cat bb.x.tmp >> bb.tmp || return 1
  fi
  if [ -n "${GOWIN_PRIMS// /}" ]; then
    "$PYTHON" "$HERE/gen_gowin_bb.py" "$d/gowin" "$GOWIN_FAMILY" bb.g.tmp $GOWIN_PRIMS >/dev/null &&
      cat bb.g.tmp >> bb.tmp || return 1
  fi
  rm -f bb.x.tmp bb.g.tmp
  mv bb.tmp bb.sv
}

# A tool that fails, or stops before the step its findings come from, fails its
# phase: "0 finding(s)" must not stand for "not checked"
failed() {  # $1 phase, $2 reason, $3 its log (default $W/<phase>.log)
  RESULT[$1]="FAILED ($2), see ${3:-$W/$1.log}"
  echo "-- $1: FAILED, $2"
}

# after found: a tool that exits non-zero must show why. By default the
# findings left after the waivers must hold an error (Verilator's %Error or a
# "file:line[:col]: error:"): a waived warning never stands for a failed run.
# "any" (Verible, which exits 1 on any rule violation, waived or not):
# something must have been reported
exit_check() {  # $1 phase, $2 exit status, $3 "any" (optional)
  [ "$2" -eq 0 ] && return 0
  if [ "${3:-}" = any ]; then
    [ -s "$1.all" ] || failed "$1" "exit $2, nothing reported"
  elif ! grep -q -E '^%Error|^error:|: ?error:' "$1.findings"; then
    failed "$1" "exit $2, no unwaived error reported"
  fi
}

# /*LINT:OK*/ on anything but an output port; the port directions come from the
# module headers of the design and the primitive stubs
run_tags() {
  bb || { failed tags "no vendor stubs (yosys-config)"; return; }
  CASE_RTL="$OWN" "$PYTHON" - -- bb.sv $ALL > tags.log <<'EOF'
import os, re, sys
files = list(dict.fromkeys(sys.argv[sys.argv.index('--') + 1:]))
text = {f: open(f).read() for f in files}
types = {'logic', 'wire', 'reg', 'signed', 'unsigned', 'var', 'bit', 'integer', 'tri'}
dirs = {}
for t in text.values():
    t = re.sub(r'//[^\n]*|/\*.*?\*/', '', t, flags=re.S)
    for m in re.finditer(r'\bmodule\s+(\w+)(.*?)\bendmodule', t, flags=re.S):
        d = dirs.setdefault(m.group(1), {})
        # ranges first: they can hold ( ), e.g. [$clog2(DEPTH):0]
        for p in re.finditer(r'\b(input|output|inout)\b(.*?)(?=\b(?:input|output|inout)\b|[;()]|$)',
                             re.sub(r'\[[^\]]*\]', ' ', m.group(2)), flags=re.S):
            for part in p.group(2).split(','):
                w = [x for x in re.findall(r'[A-Za-z_]\w*', part) if x not in types]
                if w:
                    d.setdefault(w[-1], p.group(1))
tag  = re.compile(r'\.(\w+)\s*\(\s*/\*LINT:OK\*/\s*\)')
inst = re.compile(r'\s*([A-Za-z_]\w*)\s*(#|\s\w+\s*\()')
kw   = {'if', 'else', 'for', 'begin', 'end', 'case', 'assign', 'module', 'always', 'always_ff',
        'always_comb', 'initial', 'function', 'task', 'return', 'generate'}
for f in files:
    lines = text[f].split('\n')
    for n, line in enumerate(lines, 1):
        for m in tag.finditer(line):
            typ = next((t.group(1) for i in range(n - 1, -1, -1)
                        for t in [inst.match(lines[i])] if t and t.group(1) not in kw), None)
            d = dirs.get(typ, {}).get(m.group(1))
            if d != 'output':
                print(f'{f}:{n}: LINT:OK on {d or "unknown"} port {typ}.{m.group(1)}')
# our RTL rule: every unique and priority case has a default, also a full one
# (no tool checks it: Verible's case-missing-default skips unique, Verilator
# and slang only flag values no item covers); unique0 has none
# (CASE_RTL: our own RTL, also the files no top reads)
third_party = re.compile(r"csr_build/|fpgacapZero/|femtorv/|opl3_fpga/")  # opl3_fpga: upstream kept as-is
tok = re.compile(r'\b(?:(unique0|unique|priority)\s+)?(case[zx]?|endcase|default)\b|([{}])')
blank = re.compile(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/', re.S)
for f in dict.fromkeys(files + os.environ.get('CASE_RTL', '').split()):
    if f == 'bb.sv' or third_party.search(f):
        continue
    # strings and comments blanked, newlines kept, so line numbers stay
    t = blank.sub(lambda m: re.sub(r'[^\n]', ' ', m.group(0)), text.get(f) or open(f).read())
    stack, braces = [], 0  # one [qualifier, line, brace depth, has default] per open case
    for m in tok.finditer(t):
        if m.group(3):
            braces += 1 if m.group(3) == '{' else -1
        elif m.group(2).startswith('case'):
            stack.append([m.group(1), t.count('\n', 0, m.start()) + 1, braces, False])
        elif m.group(2) == 'default':
            # a case label, not '{default: ...} in an assignment pattern
            if stack and stack[-1][2] == braces:
                stack[-1][3] = True
        elif stack:
            q, n, _, has = stack.pop()
            if q in ('unique', 'priority') and not has:
                print(f'{f}:{n}: {q} case without default')
    for q, n, _, _ in stack:
        print(f'{f}:{n}: case without endcase (an `ifdef around case or endcase?)')
    # our RTL rule: no `timescale, timeunit or timeprecision, also not under
    # an `ifdef: the simulator command line gives the timescale (2.rtl/README.md)
    for m in re.finditer(r'`timescale\b|\btime(?:unit|precision)\b', t):
        print(f'{f}:{t.count(chr(10), 0, m.start()) + 1}: {m.group(0)}: no timescale in our RTL')
EOF
  local rc=$?
  [ $rc -eq 0 ] || { failed tags "exit $rc"; return; }
  found tags < tags.log
}

run_verilator() {
  have "$VERILATOR" || { skip verilator "$VERILATOR not found"; return; }
  bb || { failed verilator "no vendor stubs (yosys-config)"; return; }
  cat > waive.vlt <<'VLT'
`verilator_config
lint_off -file "*bb.sv"
lint_off -rule USEBEFOREDECL -file "*/1.lib/femtorv/*"
VLT
  # --timescale: none of the RTL sets one (no delays)
  local t g rc=0
  for t in $TOPS; do
    g=$(t_tag "$t")
    "$VERILATOR" --lint-only -Wall -Wno-fatal --timing --timescale 1ns/1ns --top-module "$(t_mod "$t")" \
      $(vl_par "$t") $VL_DEFS $VL_INC waive.vlt bb.sv $(top_sv "$t") > verilator.$g.log 2>&1 || rc=$?
  done
  for t in $TOPS; do echo "-- top $t"; cat verilator.$(t_tag "$t").log; done > verilator.log
  # A package is compiled whole by every top that reads it, and each top
  # reports the package parameters it does not use: one is unused only when
  # every top that reads the package reports it
  for t in $TOPS; do top_sv "$t" | tr ' ' '\n'; done |
    awk 'NF { n[$0]++ } END { for (f in n) print n[f], f }' > tops_per_file.txt
  found verilator < <(for t in $TOPS; do grep -E '^%(Warning|Error)' verilator.$(t_tag "$t").log; done |
    awk 'NR == FNR { n[$2] = $1; next }
         /^%Warning-UNUSED[A-Z]*: [^ :]*_pkg\.sv:/ {
           f = $2; sub(/:.*/, "", f)
           if (++seen[$0] == n[f]) print
           next
         }
         { print }' tops_per_file.txt -)
  exit_check verilator $rc
}

# FemtoRV (2.rtl/1.lib/femtorv, third-party, unmodified) uses signals above
# their declarations, which IEEE 1800-2023 6.5 forbids. slang takes it only
# with --allow-use-before-declare: for the tops that read FemtoRV, no others.
# Verilator: a lint_off for its file (waive.vlt)
sl_compat() {
  case " $(top_sv "$1") " in *" 2.rtl/1.lib/femtorv/"*) echo "--allow-use-before-declare" ;; esac
}

# read_slang of one top: its module, parameters and files
slang_read() {  # $1 top
  echo "read_slang --allow-toplevel-iface-ports $SL_DEFS $(sl_compat "$1") $(sl_par "$1") --top $(t_mod "$1") $SL_INC \
        bb.sv $(top_sv "$1")"
}

run_yosys() {
  # the simulation-only code is behavioural: check the netlist of the chip view only
  [ $VIEW = sim ] && { na yosys "chip view only"; return; }
  have "$YOSYS" || { skip yosys "$YOSYS not found"; return; }
  bb || { failed yosys "no vendor stubs"; return; }
  local t g rc
  : > yosys.log
  for t in $TOPS; do
    g=$(t_tag "$t")
    "$YOSYS" $YOSYS_ARGS -q -l yosys.$g.log -p "$(slang_read "$t"); hierarchy -check -top $(t_mod "$t"); \
        proc; check -nolatches -initdrv; select -set lat t:\$dlatch t:\$adlatch t:\$dlatchsr; \
        tee -q -o yosys.$g.lat dump @lat" >/dev/null 2>&1
    rc=$?
    cat yosys.$g.log >> yosys.log
    if [ $rc -ne 0 ] || ! grep -q 'Executing CHECK pass' yosys.$g.log; then
      failed yosys "top $t: exit $rc, CHECK pass not reached"; return
    fi
  done
  # read_slang's own warnings are the slang phase's business; take check's.
  # check names a latch by its cell only: its source line (from a dump of the
  # latches, "cell <type> <name>", or "... # <name>" when the name is private)
  # follows it, so a waiver can name the file
  found yosys < <(for t in $TOPS; do
    g=$(t_tag "$t")
    awk 'FILENAME != "-" { if ($1 == "attribute" && $2 == "\\src") src = $3
                           if ($1 == "cell") { s[$(NF - 1) == "#" ? $NF : $3] = src; src = "" }
                           next }
         /Executing CHECK pass/ { c = 1 }
         c && /^Warning:/ { n = $3; sub(/^.*\./, "", n)
                            if ($0 ~ / is a latch / && (n in s)) $0 = $0 " (src " s[n] ")"
                            print }' yosys.$g.lat - < yosys.$g.log
  done)
}

# Our rule: every control flop and flag has a reset; data and address flops
# need none. A flop with no reset that reaches an enable, a select or a reset
# starts at X in a 4-state simulator and can lock the design up. One finding
# per flop, at its source line; the rules are in run-lint-reset.py.
run_reset() {
  [ $VIEW = sim ] && { na reset "chip view only"; return; }
  have "$YOSYS" || { skip reset "$YOSYS not found"; return; }
  bb || { failed reset "no vendor stubs"; return; }
  local t g rc
  : > reset.log; : > reset.out
  for t in $TOPS; do
    g=$(t_tag "$t")
    "$YOSYS" $YOSYS_ARGS -q -l reset.$g.log -p "$(slang_read "$t"); hierarchy -check -top $(t_mod "$t"); \
        proc; write_json init.$g.json; flatten; opt_expr; opt_clean; opt_dff; opt_clean; \
        write_json reset.$g.json" >/dev/null 2>&1
    rc=$?
    cat reset.$g.log >> reset.log
    [ $rc -eq 0 ] && [ -s reset.$g.json ] || { failed reset "top $t: exit $rc, no netlist"; return; }
    "$PYTHON" "$HERE/run-lint-reset.py" reset.$g.json >> reset.out 2>> reset.log
    rc=$?
    [ $rc -eq 0 ] || { failed reset "top $t: netlist check exit $rc"; return; }
  done
  # paths relative to the work directory, as in the slang phase
  found reset < <(sed -E 's#^(\.\./)+[^ ]*/(2\.rtl)/#\2/#' reset.out | sort -u)
}

# Our rule: no initial value on an output port or a signal; a flop starts from
# its reset. Gowin drops an output port's initial value (EX2478), so the chip
# and the simulation differ. Uses the netlist after proc that the reset phase
# writes when this run made one; the rules are in run-lint-init.py
run_init() {
  [ $VIEW = sim ] && { na init "chip view only"; return; }
  have "$YOSYS" || { skip init "$YOSYS not found"; return; }
  bb || { failed init "no vendor stubs"; return; }
  local t g rc
  : > init.log; : > init.out
  for t in $TOPS; do
    g=$(t_tag "$t")
    if [[ " $PHASES " != *" reset "* ]] || [ ! -s init.$g.json ]; then
      "$YOSYS" $YOSYS_ARGS -q -l init.$g.log -p "$(slang_read "$t"); hierarchy -check -top $(t_mod "$t"); \
          proc; write_json init.$g.json" >/dev/null 2>&1
      rc=$?
      cat init.$g.log >> init.log
      [ $rc -eq 0 ] && [ -s init.$g.json ] || { failed init "top $t: exit $rc, no netlist"; return; }
    fi
    "$PYTHON" "$HERE/run-lint-init.py" init.$g.json >> init.out 2>> init.log ||
      { failed init "top $t: netlist check failed"; return; }
  done
  found init < <(sed -E 's#^(\.\./)+[^ ]*/(2\.rtl)/#\2/#' init.out | sort -u)
}

# A memory mapped to block or LUT RAM must need no read-first or transparency
# logic in fabric: Yosys builds it there, saying so only in its debug log.
# For each family of RAM_FAMILIES, its synth script up to its memory mapping,
# then that step under debug, so the libraries and options are the family's
# own. The memories' source lines come from a netlist written before it, flat,
# so its memory names are the log's. One finding per memory, at its source
# line; the rules are in run-lint-ram.py.
# Also the size of each memory, from a dump of the memories just before the
# mapping: depth first, LUT RAM up to RAM_LUT_MAX_DEPTH_<FAMILY> words,
# block RAM deeper; width never decides (run-lint-ram.py)
ram_steps() {  # $1 family, $2 top module, $3 memory dump: the synth script up to the mapping, the mapping
  local mems="tee -q -o $3 dump t:\$mem_v2"
  case $1 in
    xilinx)   echo "synth_xilinx -family xc7 -top $2 -run begin:map_memory; $mems; debug synth_xilinx -family xc7 -top $2 -run map_memory:map_ffram" ;;
    gowin)    echo "synth_gowin -family $GOWIN_FAMILY -top $2 -run begin:map_ram; $mems; debug synth_gowin -family $GOWIN_FAMILY -top $2 -run map_ram:map_ffram" ;;
    gatemate) echo "synth_gatemate -top $2 -run begin:map_bram; $mems; debug synth_gatemate -top $2 -run map_bram:map_ffram" ;;
    *) return 1 ;;
  esac
}

run_ram() {
  [ $VIEW = sim ] && { na ram "chip view only"; return; }
  have "$YOSYS" || { skip ram "$YOSYS not found"; return; }
  bb || { failed ram "no vendor stubs"; return; }
  local t g f rc steps
  : > ram.log; : > ram.out
  for f in $RAM_FAMILIES; do
    for t in $TOPS; do
      # a Gowin design (GOWIN_TOPS: its I/O primitives) maps to Gowin only
      if [[ " $(echo $GOWIN_TOPS) " == *" $(t_mod "$t") "* ]] && [ "$f" != gowin ]; then continue; fi
      g=$f.$(t_tag "$t")
      steps=$(ram_steps "$f" "$(t_mod "$t")" ram.$g.mem) || { failed ram "unknown family $f (RAM_FAMILIES)"; return; }
      "$YOSYS" $YOSYS_ARGS -q -l ram.$g.log -p "$(slang_read "$t"); hierarchy -check -top $(t_mod "$t"); \
          proc; flatten; write_json ram.$g.json; $steps" >/dev/null 2>&1
      rc=$?
      cat ram.$g.log >> ram.log
      # a memory the RTL puts in LUT RAM (ram_style) on a family with none
      # (GateMate): that configuration is not for this family
      if [ $rc -ne 0 ] && grep -q "forced mapping to distributed RAM" ram.$g.log &&
         grep -q "ERROR: no valid mapping found for memory" ram.$g.log; then
        echo "-- ram: $f, top $t: LUT RAM asked for, $f has none: not mapped"
        continue
      fi
      [ $rc -eq 0 ] && [ -s ram.$g.json ] && [ -e ram.$g.mem ] && grep -q 'Executing MEMORY_LIBMAP' ram.$g.log ||
        { failed ram "$f, top $t: exit $rc, memory_libmap not reached"; return; }
      "$PYTHON" "$HERE/run-lint-ram.py" ram.$g.log ram.$g.json ram.$g.mem > ram.$g.out 2>> ram.log ||
        { failed ram "$f, top $t: log check failed"; return; }
      sed "s/\$/ [$f]/" ram.$g.out >> ram.out
    done
  done
  found ram < <(sed -E 's#^(\.\./)+[^ ]*/(2\.rtl)/#\2/#' ram.out | sort -u)
}

# IOB flops: every data pin of a chip top reaches its flop directly, so the
# flop can sit in the I/O block (run-lint-iob.py). Uses the reset phase's
# netlist of the top when this run made one
run_iob() {
  [ $VIEW = sim ] && { na iob "chip view only"; return; }
  [ -n "${CHIP_TOPS// /}" ] || { na iob "no chip top (CHIP_TOPS in sources.sh)"; return; }
  have "$YOSYS" || { skip iob "$YOSYS not found"; return; }
  bb || { failed iob "no vendor stubs"; return; }
  local t g rc n=0
  : > iob.out
  for t in $CHIP_TOPS; do
    [[ " $TOPS " == *" $t "* ]] || continue  # a chip top of this run (LINT_TOPS)
    n=$((n + 1))
    g=$(t_tag "$t")
    if [[ " $PHASES " != *" reset "* ]] || [ ! -s reset.$g.json ]; then
      "$YOSYS" $YOSYS_ARGS -q -l iob.$g.log -p "$(slang_read "$t"); hierarchy -check -top $(t_mod "$t"); \
          proc; flatten; opt_expr; opt_clean; opt_dff; opt_clean; write_json reset.$g.json" >/dev/null 2>&1
      rc=$?
      [ $rc -eq 0 ] && [ -s reset.$g.json ] || { failed iob "top $t: exit $rc, no netlist"; return; }
    fi
    "$PYTHON" "$HERE/run-lint-iob.py" reset.$g.json >> iob.out 2>> iob.log ||
      { failed iob "top $t: netlist check failed"; return; }
  done
  [ $n -gt 0 ] || { na iob "no chip top (CHIP_TOPS) among the tops"; return; }
  found iob < <(sed -E 's#^(\.\./)+[^ ]*/(2\.rtl)/#\2/#' iob.out | sort -u)
}

# Ticks, strobes and clock enables come straight from a flop: a compare in
# their place adds its fan-out to the path (run-lint-strobe.py). Uses the
# reset phase's netlist of the top when this run made one
run_strobe() {
  [ $VIEW = sim ] && { na strobe "chip view only"; return; }
  have "$YOSYS" || { skip strobe "$YOSYS not found"; return; }
  bb || { failed strobe "no vendor stubs"; return; }
  local t g rc
  : > strobe.log; : > strobe.out
  for t in $TOPS; do
    g=$(t_tag "$t")
    if [[ " $PHASES " != *" reset "* ]] || [ ! -s reset.$g.json ]; then
      "$YOSYS" $YOSYS_ARGS -q -l strobe.$g.log -p "$(slang_read "$t"); hierarchy -check -top $(t_mod "$t"); \
          proc; flatten; opt_expr; opt_clean; opt_dff; opt_clean; write_json reset.$g.json" >/dev/null 2>&1
      rc=$?
      cat strobe.$g.log >> strobe.log
      [ $rc -eq 0 ] && [ -s reset.$g.json ] || { failed strobe "top $t: exit $rc, no netlist"; return; }
    fi
    "$PYTHON" "$HERE/run-lint-strobe.py" reset.$g.json >> strobe.out 2>> strobe.log ||
      { failed strobe "top $t: netlist check failed"; return; }
  done
  found strobe < <(sed -E 's#^(\.\./)+[^ ]*/(2\.rtl)/#\2/#' strobe.out | sort -u)
}

# CDC, reset and clock checks with the checkrtl plugin, on the netlist of each
# top after opt_dff, as the reset phase makes it: read_slang gives a
# synchronous reset as a mux before a $dff, which the plugin would take for
# logic before a synchronizer; opt_dff makes it the flop's reset pin. Every
# top: eduBOS5 alone has one clock, which xctrl, rstsync, rstglitch and rdc
# check all the same; eduSOC and the labs have the PLL clocks too.
#   checkrtl_models the plugin's pass (8ce297e2 or newer): plain RTL in place of
#                   the black boxes that have a model in our checkrtl_models
#                   (<name>.sv, -dir, ahead of the plugin's own: CLKDIV,
#                   OSER10) or are listed in one-clock.txt (a clocked shell
#                   made from the ports: ODDR, DSP48E1). The checker follows
#                   clocks through them and sees what samples their pins.
#                   README.md there: the method, how to add one.
#                   NO_CHECKRTL_MODELS=1 runs without the pass, to compare.
#                   rPLL stays a black box: it makes clocks (the plugin's
#                   -clock-generators default has it)
#   (defaults)      the plugin's -clock-buffers (BUFG*, DCCA, CLKBUF*, ...)
#                   pass a clock on
#   -cdc-attr none  ASYNC_REG does not excuse a crossing: the plugin would
#                   accept a single marked flop with no second stage
#   -sdc            the top's timing constraints as the Gowin build gets them
#                   (top_sdc in sources.sh), the reference for rule sdc: every
#                   clock of the design declared, every declared clock on a
#                   real object, every crossing between two clocks declared
#                   asynchronous. Gowin names a primitive after synthesis with
#                   a suffix (u_pll_s1): taken off here, as the RTL has none.
#                   A top with no constraints has no rule sdc
# The rules are those on clocks and resets, sdc, and xctrl (17fbba4a or newer,
# uhdm2rtlil#1920): kind unreset_self (a register with no reset whose own
# value decides what it captures: X for ever) and kind unreset_control (a
# register with no reset whose X is taken by control) are findings. A data
# register the plugin cannot tell from control has (* checkrtl_data *) in
# the RTL.
# Then rstglitch once more with -all, in a run of its own (-all also widens
# cdc, rdc and cdcbus): kind gated, any logic on an asynchronous reset. No
# -testmode: the design has no scan test pin.
# Not rstmix: opt_dff makes a synchronous reset pin of any select that picks a
# constant, of either level. Widths, unused signals, latches and loops are the
# business of the verilator and yosys phases
CHECKRTL_RULES="cdc cdcbus cdcdup reconv rdc rstsync rstglitch rstclk clkdata clkgate clkedge looppath xctrl"
run_checkrtl() {
  [ $VIEW = sim ] && { na checkrtl "chip view only"; return; }
  have "$YOSYS" || { skip checkrtl "$YOSYS not found"; return; }
  bb || { failed checkrtl "no vendor stubs"; return; }
  if ! "$YOSYS" -m "$CHECKRTL" -p 'help checkrtl' > checkrtl.log 2>&1 ||
     ! grep -q '^ *checkrtl \[' checkrtl.log; then
    if [ -z "$CHECKRTL_SET" ] && grep -q 'checkrtl\.so: cannot open shared object file' checkrtl.log; then
      skip checkrtl "no checkrtl plugin in $YOSYS (set CHECKRTL=<checkrtl.so>)"
    else
      failed checkrtl "plugin $CHECKRTL does not load"
    fi
    return
  fi
  # older ones report every data register as unreset_control
  grep -q '^ *-data <pattern>' checkrtl.log ||
    { failed checkrtl "checkrtl plugin too old, need 17fbba4a or newer (no -data)"; return; }
  # a black box that has a model is that RTL here
  local t g rc sdc files models="checkrtl_models -dir $HERE/checkrtl_models -one-clock-file $HERE/checkrtl_models/one-clock.txt;"
  if [ -n "${NO_CHECKRTL_MODELS:-}" ]; then
    models=""
  elif ! "$YOSYS" -m "$CHECKRTL" -p 'help checkrtl_models' > checkrtl.log 2>&1 ||
       ! grep -q '^ *checkrtl_models \[' checkrtl.log; then
    failed checkrtl "checkrtl plugin too old, need 8ce297e2 or newer (no checkrtl_models pass)"
    return
  fi
  : > checkrtl.log; : > checkrtl.out
  for t in $TOPS; do
    g=$(t_tag "$t")
    sdc=""
    files=$(top_sdc "$REPO" "$t") || { failed checkrtl "top $t: no constraints file (top_sdc)"; return; }
    if [ -n "$files" ]; then
      # the paths as the build names them (top_sdc_cat)
      top_sdc_cat "$REPO" "$t" | sed -E 's#_s[0-9]+/#/#g' > checkrtl.$g.sdc ||
        { failed checkrtl "top $t: cannot read $files"; return; }
      sdc="-rule sdc -sdc checkrtl.$g.sdc"
    fi
    # CHECKRTL_MODELS_PATH unset: only our models and the plugin's
    env -u CHECKRTL_MODELS_PATH \
    "$YOSYS" $YOSYS_ARGS -m "$CHECKRTL" -q -l checkrtl.$g.log -p "$(slang_read "$t"); $models \
        hierarchy -check -top $(t_mod "$t"); \
        proc; flatten; opt_expr; opt_clean; opt_dff; opt_clean; write_json checkrtl.$g.net.json; \
        checkrtl $(printf -- '-rule %s ' $CHECKRTL_RULES) $sdc -cdc-attr none \
        -max-violations 0 -json checkrtl.$g.json; \
        checkrtl -rule rstglitch -all -cdc-attr none \
        -max-violations 0 -json checkrtl.$g.rstglitch.json" >/dev/null 2>&1
    rc=$?
    cat checkrtl.$g.log >> checkrtl.log
    [ $rc -eq 0 ] && [ "$(grep -c '^==== end of checkrtl report' checkrtl.$g.log)" -eq 2 ] &&
      [ -s checkrtl.$g.json ] && [ -s checkrtl.$g.rstglitch.json ] ||
      { failed checkrtl "top $t: exit $rc, no report"; return; }
    "$PYTHON" "$HERE/run-lint-checkrtl.py" checkrtl.$g.json checkrtl.$g.net.json \
      checkrtl.$g.rstglitch.json >> checkrtl.out 2>> checkrtl.log ||
      { failed checkrtl "top $t: report check failed"; return; }
  done
  # paths relative to the work directory, as in the slang phase; the models
  # by their folder
  found checkrtl < <(sed -E -e 's#^(\.\./)+[^ ]*/(2\.rtl)/#\2/#' -e 's#^2\.rtl/\.\./##' \
    -e 's#^[^ :]*/hw_build\.lint/(checkrtl_models/)#\1#' checkrtl.out | sort -u)
}

# The chip view through read_slang, the front end the yosys, reset, init, ram and
# iob phases use; the simulation view through standalone slang, a full IEEE
# compiler: read_slang rejects the simulation-only constructs a synthesis
# front end has no use for
run_slang() {
  bb || { failed slang "no vendor stubs"; return; }
  local t g rc=0
  if [ $VIEW = sim ]; then
    have "$SLANG" || { skip slang "$SLANG not found (standalone slang, OSS CAD Suite)"; return; }
    # --timescale: our RTL sets none, third-party RTL (fCAPZ) does, and slang
    # wants one for all or none (as the Verilator phase)
    for t in $TOPS; do
      "$SLANG" -q --timescale 1ns/1ns --allow-toplevel-iface-ports $SL_DEFS $(sl_compat "$t") $(sl_par "$t") \
        --top "$(t_mod "$t")" $SL_INC -Wextra \
        bb.sv $(top_sv "$t") > slang.$(t_tag "$t").log 2>&1 || rc=$?
    done
  else
    have "$YOSYS" || { skip slang "$YOSYS not found"; return; }
    for t in $TOPS; do
      "$YOSYS" $YOSYS_ARGS -q -l slang.$(t_tag "$t").log -p "$(slang_read "$t") -Wextra" >/dev/null 2>&1 || rc=$?
    done
  fi
  for t in $TOPS; do echo "-- top $t"; cat slang.$(t_tag "$t").log; done > slang.log
  # slang and the built-in read_slang print "file:line:col: warning:" and
  # "error:"; the yosys-slang plugin "file:line: Warning:", read_slang's
  # elaboration errors "file:line: ERROR:" (or "Error:"): bring all to the first
  # form, so the waivers match either and every error is a finding. A Yosys
  # ERROR with no source line is one too ("Design elaboration failed" only sums
  # up the errors above it). Paths come relative to the work directory, after
  # any ../. The stubs' warnings are not shown, their errors are
  found slang < <(sed -E 's#^(\.\./)+[^ ]*/(2\.rtl)/#\2/#;
                          s/^([^ :]+:[0-9]+): Warning:/\1:0: warning:/;
                          s/^([^ :]+:[0-9]+): (Error|ERROR):/\1:0: error:/;
                          /^ERROR: Design elaboration failed/d;
                          s/^ERROR: /yosys: error: /' slang.log |
                  grep -E '^([^ ]+: )?(warning|error):' |
                  grep -v -E '^bb\.sv:[0-9:]+ warning:')
  exit_check slang $rc
}

run_verible() {
  have "$VERIBLE" || { skip verible "$VERIBLE not found"; return; }
  cp "$HERE/run-lint.verible" . || { failed verible "no $HERE/run-lint.verible"; return; }
  "$VERIBLE" --rules_config=run-lint.verible $OWN > verible.log 2>&1
  local rc=$?
  # Rule findings end in "[Style: <name>] [<rule>]". Any other output is a hard
  # finding that never reaches the waivers: a syntax error, a config Verible
  # only partly understood, a file it cannot read, ...
  RULE_RE='^[^ :]+:[0-9]+:[0-9-]+: .* \[Style: [^]]+\] \[[a-z][a-z0-9-]*\]$'
  : > verible.raw; : > verible.hard
  RULE_RE=$RULE_RE awk 'BEGIN { re = ENVIRON["RULE_RE"] } /^[[:space:]]*$/ { next }
       $0 ~ re && $0 !~ /: syntax error/ { print > "verible.raw"; next }
       { print > "verible.hard" }' verible.log ||
    echo "cannot read $W/verible.log" >> verible.hard
  # exit 1 means "findings": normal only when there are some
  [ $rc = 1 ] && [ ! -s verible.raw ] && echo "exit 1 without a finding line" >> verible.hard
  [ $rc -le 1 ] || { failed verible "exit $rc"; return; }
  found verible < verible.raw verible.hard
}

echo "tops: $TOPS"
for ph in $PHASES; do
  echo "== $ph"; run_${ph//-/_}  # names checked at start-up
done

echo; echo "== summary  ($VIEW view${LINT_WORK:+, $W})"
FAIL=0; SKIPPED=0
for ph in $PHASES; do
  printf '  %-14s %s\n' "$ph" "${RESULT[$ph]}"
  case ${RESULT[$ph]} in
    "0 finding"*) ;;
    "not applicable"*) ;;                                   # the view does not use it
    skipped*) SKIPPED=1; [ $ALLOW_SKIP = 1 ] || FAIL=1 ;;   # a phase not run is not a pass
    *) FAIL=1 ;;
  esac
done
[ $SKIPPED = 1 ] && [ $ALLOW_SKIP = 0 ] && echo "  (a skipped phase fails the run; LINT_ALLOW_SKIP=1 accepts it for a partial local check, never under CI)"
[ $SKIPPED = 1 ] && [ $ALLOW_SKIP = 1 ] && echo "  PARTIAL: skipped phase(s) accepted by LINT_ALLOW_SKIP=1; this is not a full lint"
[ $FAIL = 1 ] || LINT_PASSED=1
exit $FAIL

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Ported from: wireguard-fpga (3.build/hw_build.openXC7), openPCIE (4.build)
# -----------------------------------------------------------------------------
