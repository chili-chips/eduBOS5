#!/bin/bash
# Legacy lab (Tang Nano 9K): builds and runs the Verilator model, no checks.
set -e
cd "$(dirname "$0")"
LAB_NAME="lab_11"

#------------------------------------------------
rm -rf output
mkdir output
cd output

verilator \
    --timescale 1ns/1ns \
    --trace-fst \
    --trace-structs\
    --cc \
    --top-module ${LAB_NAME} \
    +define+SIM_ONLY \
    ../../1.gowin/src/edubos5_pkg.sv \
    ../../1.gowin/src/${LAB_NAME}.sv \
    ../../1.gowin/src/edubos5.sv\
    ../../1.gowin/src/MEM.sv \
    --exe ../versim.cpp \
    --Mdir .

make -f V${LAB_NAME}.mk V${LAB_NAME}

./V${LAB_NAME}


echo "Waves: 2.sim/output/waveform.fst; open it in WaveCrux (File > Open)"
