LAB_NAME="lab_3"

#------------------------------------------------
rm -rf output
mkdir output
cd output

verilator \
    --timescale 1ns/1ns \
    +define+SIM_ONLY \
    --trace-fst \
    --cc \
    ../../1.gowin/src/${LAB_NAME}.sv \
    ../bfm/Gowin_CLKDIV.sv \
    ../bfm/Gowin_rPLL.sv \
    ../../1.gowin/src/ROM.sv \
    --exe versim.cpp \
    --Mdir .

make -f V${LAB_NAME}.mk V${LAB_NAME}

./V${LAB_NAME}

#verilator ../../1.gowin/src/${LAB_NAME}.sv -xml-only --bbox-sys --Mdir .
#xml2stems V${LAB_NAME}.xml V${LAB_NAME}.stems
#gtkwave --stems V${LAB_NAME}.stems waveform.fst &

gtkwave waveform.fst
read -p ""
