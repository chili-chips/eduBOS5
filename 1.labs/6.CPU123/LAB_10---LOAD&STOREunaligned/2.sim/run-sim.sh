LAB_NAME="lab_10"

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
    --exe versim.cpp \
    --Mdir .

make -f V${LAB_NAME}.mk V${LAB_NAME}

./V${LAB_NAME}

#verilator ../../1.gowin/src/${LAB_NAME}.sv -xml-only --bbox-sys --Mdir .
#xml2stems V${LAB_NAME}.xml V${LAB_NAME}.stems
#gtkwave --stems V${LAB_NAME}.stems waveform.fst &

gtkwave waveform.fst
read -p ""
