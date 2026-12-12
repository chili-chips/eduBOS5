SW_ROOT_DIR    = ../2.sw
HW_ROOT_DIR    = ../1.gowin/src
TESTS_ROOT_DIR = ../4.build/tests
TB_NAME = TB
 
COLOR_RED=\033[0;31m
COLOR_GREEN=\033[0;32m
COLOR_RESET=\033[0m
COLOR_YELLOW=\033[0;33m

export HW_ROOT_DIR


.PHONY: all
all:  clean sim wave

lint: 
	verilator \
		--lint-only \
		--timescale-override 1ns/1ns \
		-I"$(HW_ROOT_DIR)/" \
		--top-module ${TB_NAME} \
		+define+SIM_ONLY \
		--timing \
		-f ${HW_ROOT_DIR}/../source_hw.filelist \
		${TB_NAME}.sv

verilate:
	verilator \
		--cc \
		--timescale-override 1ns/1ns \
		--timing \
		+define+SIM_ONLY \
		-I"$(HW_ROOT_DIR)/" \
		--trace-fst \
		--top-module ${TB_NAME} \
		--trace-structs \
		--assert \
		--exe versimSV.cpp\
		-f ${HW_ROOT_DIR}/../source_hw.filelist \
		--Mdir ./output\
		${TB_NAME}.sv

sim: verilate 
	cd output; \
	make -f V${TB_NAME}.mk V${TB_NAME} > /dev/null; \
	./V${TB_NAME} | tee sim.log

wave:
	@echo "Waves: 3.sim/output/waveform.fst; open it in WaveCrux (File > Open)"

tests:
	@for file in $(wildcard $(TESTS_ROOT_DIR)/*.hex); do \
		echo "==========================================================="; \
		echo "Running test for file: $(COLOR_YELLOW)$$file$(COLOR_RESET)"; \
		echo "==========================================================="; \
		python3 ../4.build/imem.INITv2.py $$file; \
		$(MAKE) -s sim; \
	done

clean: 
	rm -rf output