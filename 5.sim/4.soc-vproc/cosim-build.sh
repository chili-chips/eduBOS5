#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The C/C++ side of the co-simulation, for run-soc.sh (CPU=native or iss):
# builds the libraries into a work folder and writes the arguments that use
# them, one a line: <work>/verilator.args (linked into the Verilator build)
# and <work>/jhdl.args (JanusHDL: libcosim.so, all of them and the models'
# C++ (0.models/video_png.cpp, i2s_wav.cpp) as one shared library, --sv-lib).
#
#   vip/       wyvernSemi's VProc, mem_model and rv32 (5.sim/0.models/
#              wyvernsemi), copied and patched with our *.patch files there
#   libcosim.a VProc's C side, mem_model's C model, cosim_dpi.cpp
#   native:    libfw.a, the firmware for the PC: main.c and each example, as
#              C++ with VPROC (edusoc.h's co-simulation HAL), each main()
#              renamed fw_<name>_main and the rest of its symbols kept local;
#              native/cosim_hal.cpp, VProc node 0
#   iss:       librv32.a (the ISS) and iss/*.cpp, VProc node 0
#
# usage: cosim-build.sh <native|iss> <work folder> <program ...>
#   (programs: main and the examples of 4.sw/examples; native only)
# Run from the repository's top. Exits 1 if a step fails (its log: in the
# work folder).

set -euo pipefail
MODE=$1
W=$2
shift 2
APPS=("$@")
HERE=5.sim/4.soc-vproc
WS=5.sim/0.models/wyvernsemi
SW=4.sw
CSR_GEN=6.build/csr_build/generated-files
J=$(nproc)

[ "$MODE" = native ] || [ "$MODE" = iss ] || { echo "cosim-build: native or iss, not $MODE"; exit 1; }
rm -rf "$W"
mkdir -p "$W/obj"
LOG=$W/build.log
: > "$LOG"
step() {  # what, command...
  local what=$1
  shift
  "$@" >> "$LOG" 2>&1 || { echo "cosim-build: $what failed (log: $LOG)"; tail -20 "$LOG"; exit 1; }
}

# ---- wyvernSemi's models, patched ------------------------------------------
cp -r "$WS" "$W/vip"
step "vproc-coroutine.patch" patch -s -p1 -d "$W/vip/vproc" -i "$PWD/$WS/vproc-coroutine.patch"
step "vproc-hdl.patch" patch -s -p1 -d "$W/vip/vproc" -i "$PWD/$WS/vproc-hdl.patch"
step "rv32-fixes.patch" patch -s -p0 -d "$W/vip/rv32/src" -i "$PWD/$WS/rv32-fixes.patch"
V=$W/vip/vproc
M=$W/vip/mem_model/src
R32=$W/vip/rv32/src

# no path of this machine in the objects' debug information
MAP="-ffile-prefix-map=$PWD=."
CFLAGS=(-c -fPIC -g -O2 "$MAP" -DVPROC_SV -DVERILATOR -I"$V/code" -I"$M")

# ---- VProc, mem_model, the DPI functions -------------------------------------
step "VProc" gcc "${CFLAGS[@]}" -Wno-int-conversion "$V/code/VSched.c" -o "$W/obj/VSched.o"
step "VProc" gcc "${CFLAGS[@]}" "$V/code/VUser.c" -o "$W/obj/VUser.o"
step "mem_model" gcc "${CFLAGS[@]}" "$M/mem.c" -o "$W/obj/mem.o"
step "cosim_dpi" g++ "${CFLAGS[@]}" -std=c++17 "$HERE/cosim_dpi.cpp" -o "$W/obj/cosim_dpi.o"
step "libcosim" ar crs "$W/libcosim.a" "$W/obj/VSched.o" "$W/obj/VUser.o" "$W/obj/mem.o" \
  "$W/obj/cosim_dpi.o"
LIBS=("$W/libcosim.a")

if [ "$MODE" = native ]; then
  # ---- the firmware, for the PC ---------------------------------------------
  # C++ (the HAL's register access is a class), the firmware's own flags
  # where they apply; string.c is left out (the PC's C library has them)
  FW=(-c -fPIC -g -O1 -std=gnu++17 -x c++ "$MAP" -DVPROC -Wall -Wno-volatile
      -I"$SW" -I"$SW/drivers" -I"$CSR_GEN")
  DRV=("$SW"/drivers/*.c)
  list=""
  objs=()
  for a in "${APPS[@]}"; do
    if [ "$a" = main ]; then src=$SW/main.c; else src=$SW/examples/$a.c; fi
    [ -f "$src" ] || { echo "cosim-build: no program $a ($src)"; exit 1; }
    d=$W/obj/fw_$a
    mkdir -p "$d"
    # (an example may share its name with a driver: video.c, flash.c)
    step "firmware $a: $src" g++ "${FW[@]}" -Dmain=fw_${a}_main "$src" -o "$d/program.o"
    for f in "${DRV[@]}"; do
      step "firmware $a: $f" g++ "${FW[@]}" "$f" -o "$d/drv_$(basename "$f" .c).o"
    done
    # one object a program; only its main stays global, so the drivers of
    # two programs do not clash
    step "firmware $a: link" ld -r -o "$W/obj/fw_$a.o" "$d"/*.o
    step "firmware $a: symbols" objcopy --wildcard --keep-global-symbol="*fw_${a}_main*" \
      "$W/obj/fw_$a.o"
    objs+=("$W/obj/fw_$a.o")
    list="$list APP($a)"
  done
  step "cosim_hal" g++ "${CFLAGS[@]}" -std=c++17 "-DCOSIM_APPS=$list" "$HERE/native/cosim_hal.cpp" \
    -o "$W/obj/cosim_hal.o"
  step "libfw" ar crs "$W/libfw.a" "${objs[@]}" "$W/obj/cosim_hal.o"
  LIBS+=("$W/libfw.a")
  LIBS_NEEDED=()
else
  # ---- the rv32 ISS ---------------------------------------------------------
  mkdir -p "$W/obj/rv32"
  pids=()
  for f in "$R32"/*.cpp; do
    g++ -c -fPIC -O3 "$MAP" -D_REENTRANT -I"$R32" "$f" -o "$W/obj/rv32/$(basename "$f" .cpp).o" \
      >> "$LOG" 2>&1 &
    pids+=($!)
    if [ ${#pids[@]} -ge "$J" ]; then wait "${pids[0]}" || { echo "cosim-build: rv32 failed (log: $LOG)"; exit 1; }; pids=("${pids[@]:1}"); fi
  done
  for p in "${pids[@]}"; do wait "$p" || { echo "cosim-build: rv32 failed (log: $LOG)"; exit 1; }; done
  step "librv32" ar crs "$W/librv32.a" "$W/obj/rv32"/*.o
  for f in "$HERE"/iss/*.cpp; do
    step "ISS: $f" g++ "${CFLAGS[@]}" -std=c++17 -I"$R32" -I"$HERE/iss" \
      "-DCFGFILENAME=\"$HERE/vusermain.cfg\"" "$f" -o "$W/obj/iss_$(basename "$f" .cpp).o"
  done
  step "libiss" ar crs "$W/libiss.a" "$W/obj"/iss_*.o
  LIBS+=("$W/libiss.a")
  LIBS_NEEDED=("$W/librv32.a")
fi

# ---- the Verilator arguments ---------------------------------------------------
{
  echo "+define+VPROC_BYTE_ENABLE"
  echo "-I$V"
  echo "$V/f_VProc.sv"
  echo "-CFLAGS"
  echo "-std=c++20 -Wno-attributes"
  echo "-LDFLAGS"
  # VProc finds VUserMain0 by name at run time (-E, whole archives)
  echo "-Wl,-E -Wl,--whole-archive ${LIBS[*]} -Wl,--no-whole-archive ${LIBS_NEEDED[*]} -ldl -lpthread"
} > "$W/verilator.args"

# ---- the JanusHDL arguments ----------------------------------------------------
step "libcosim.so" g++ -shared -fPIC -O2 "$MAP" -o "$W/libcosim.so" -Wl,--whole-archive \
  "${LIBS[@]}" -Wl,--no-whole-archive "${LIBS_NEEDED[@]}" 5.sim/0.models/video_png.cpp \
  5.sim/0.models/i2s_wav.cpp -lz -ldl -lpthread
{
  echo "+define+VPROC_BYTE_ENABLE"
  echo "+incdir+$V"
  echo "--sv-lib"
  echo "$W/libcosim.so"
  echo "$V/f_VProc.sv"
} > "$W/jhdl.args"
echo "cosim-build: $MODE, $(cd "$W" && ls lib*.a lib*.so | tr '\n' ' ')in $W"

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
