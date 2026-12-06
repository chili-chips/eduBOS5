LAB_NAME="lab_0"

#------------------------------------------------
rm -rf output
mkdir output
cd output

verilator \
    -Wall \
    --timescale 1ns/1ns \
    +define+SIM_ONLY \
    --trace-fst \
    --cc \
    ../../1.gowin/src/${LAB_NAME}.sv \
    --exe versim.cpp \
    --Mdir .

make -f V${LAB_NAME}.mk V${LAB_NAME}

./V${LAB_NAME}

#verilator ../../1.gowin/src/${LAB_NAME}.sv -xml-only --bbox-sys --Mdir .
#xml2stems V${LAB_NAME}.xml V${LAB_NAME}.stems
#gtkwave --stems V${LAB_NAME}.stems waveform.fst &

gtkwave waveform.fst
read -p ""
