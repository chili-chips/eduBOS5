# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduSOC builds (README.md in this folder):
#
#   make csr_all   the CSR from csr_build/csr.rdl (MakefileCSR, PeakRDL)
#   make sw_all    the firmware: sw/ -> sw_build/main.{elf,bin,dump,map},
#                  and IMEM's initial value, sw_build/imem.INIT.vh
#   make filelist  hw_build/filelist.f: the RTL of eduSOC_top for Gowin, from
#                  hw_build.lint/sources.sh (the list of the lint and the bench)
#   make hw_all    the bitstream, Gowin EDA in batch mode (run-hwbuild.tcl);
#                  GW_SH: its gw_sh (gw_sh.exe on Windows)
#   make load      the firmware into a running board over the UART (PORT)
#   make all       csr_all, sw_all, hw_all
#
# The firmware toolchain: the xPack riscv-none-elf-gcc (CROSS), RV32IM.

SHELL   := /bin/bash
CROSS   ?= riscv-none-elf-
PYTHON  ?= python3
GW_SH   ?= gw_sh
PORT    ?= /dev/ttyUSB1

SW      := sw
SW_BLD  := sw_build
CSR_GEN := csr_build/generated-files
SOC_PKG := ../2.rtl/3.eduSOC/soc_pkg.sv

soc_int = $(shell $(PYTHON) -c "import re,sys; t=open('$(SOC_PKG)').read(); \
  m=re.search(r'localparam\s+int\s+$(1)\s*=\s*([0-9_* ]+);', t); \
  print(eval(m.group(1).replace('_','')) if m else sys.exit('$(1) not in $(SOC_PKG)'))")
IMEM_BYTES := $(call soc_int,IMEM_BYTES)
DMEM_BYTES := $(call soc_int,DMEM_BYTES)

CFLAGS  := -march=rv32im_zicsr_zicntr -mabi=ilp32 -Os -std=gnu11 -Wall -Wextra -Werror \
           -ffreestanding -fno-builtin -fno-asynchronous-unwind-tables -fno-unwind-tables \
           -I$(SW) -I$(CSR_GEN)
LDFLAGS := -nostdlib -nostartfiles -static -Wl,--gc-sections,--no-relax-gp \
           -Wl,-T,$(SW_BLD)/main.lds,-Map,$(SW_BLD)/main.map

.PHONY: all csr_all sw_all filelist hw_all load clean

all: csr_all sw_all hw_all

csr_all:
	$(MAKE) -f MakefileCSR

sw_all: $(SW_BLD)/imem.INIT.vh

$(SW_BLD)/main.lds: $(SW)/link.lds $(SOC_PKG)
	@mkdir -p $(SW_BLD)
	$(CROSS)cpp -P -undef -D IMEM_BYTES=$(IMEM_BYTES) -D DMEM_BYTES=$(DMEM_BYTES) $< -o $@

$(SW_BLD)/main.elf: $(SW)/boot.s $(SW)/main.c $(SW)/edusoc.h $(CSR_GEN)/csr.h $(SW_BLD)/main.lds
	$(CROSS)gcc $(CFLAGS) $(LDFLAGS) -o $@ $(SW)/boot.s $(SW)/main.c -lgcc
	$(CROSS)size $@

$(SW_BLD)/main.bin: $(SW_BLD)/main.elf
	$(CROSS)objcopy -O binary $< $@
	$(CROSS)objdump -d -S $< > $(SW_BLD)/main.dump

$(SW_BLD)/imem.INIT.vh: $(SW_BLD)/main.bin imem.INIT.py
	$(PYTHON) imem.INIT.py $< $@ $(IMEM_BYTES)

filelist:
	@mkdir -p hw_build
	cd .. && . 5.build/hw_build.lint/sources.sh && \
	  for f in $$(top_rtl 2.rtl eduSOC_top); do echo "../$$f"; done > 5.build/hw_build/filelist.f

hw_all: $(SW_BLD)/imem.INIT.vh filelist
	$(GW_SH) run-hwbuild.tcl

load: $(SW_BLD)/main.bin
	$(PYTHON) imem.UART.py --port $(PORT) $<

clean:
	rm -f $(SW_BLD)/main.*
	rm -rf hw_build

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
