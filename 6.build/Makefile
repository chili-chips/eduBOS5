# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduSOC builds (README.md in this folder):
#
#   make csr_all   the CSR from csr_build/csr.rdl (MakefileCSR, PeakRDL)
#   make sw_all    the firmware: ../4.sw/main.c -> sw_build/main.{elf,bin,dump,map},
#                  and IMEM's initial value, sw_build/imem.INIT.vh
#   make app APP=<name>   an example, ../4.sw/examples/<name>.c (with the drivers,
#                  ../4.sw/drivers) -> sw_build/<name>/: <name>.{elf,bin,dump,map},
#                  and imem.hex, its IMEM image for the bench
#   make apps      every example that fits IMEM (not BIG_APPS)
#   make music     ../4.sw/music/scores.h, the songs and effects as C tables, from
#                  the .mid files of ../4.sw/music (mid2c.py); tracked, and every
#                  firmware build checks that it is up to date
#   make font      sw_build/font_pkg.sv, the video glyphs (FONT: the
#                  console font Lat15-VGA16, from console-setup)
#   make filelist  $(GW)/hw_build/filelist.f: the RTL of eduSOC_top for Gowin, from
#                  hw_build.lint/sources.sh (the list of the lint and the bench);
#                  $(GW)/hw_build/eduSOC.cst, eduSOC.sdc: eduSOC.cst and .sdc
#                  with the pins and clocks of VIDEO_OUT (HDMI, the default,
#                  or LCD), one file each (Gowin takes one .cst a project, and
#                  reads several .sdc in an order of its own); hw_build/top.txt,
#                  the top module. FCAPZ=1: eduSOC_fcapz_top, with on-chip
#                  debug: fCAPZ's files and eduSOC.fcapz.sdc (the JTAG clock)
#                  too.
#                  CPU=femtorv: FemtoRV in eduBOS5's place (lab 8's bonus;
#                  edusoc_femtorv in sources.sh); not with FCAPZ=1
#   make hw_all    the bitstream, Gowin EDA in batch mode ($(GW)/run-hwbuild.tcl);
#                  GW_SH: its gw_sh (gw_sh.exe on Windows). VIDEO_OUT=LCD:
#                  the RGB LCD instead of HDMI. FCAPZ=1: with fCAPZ, the logic
#                  analyzer and virtual I/O on JTAG (eduSOC.fcapz.prob).
#                  ICACHE=1: with the instruction cache (PLUS_ICACHE); then
#                  gowin_ram
#   make gowin_ram each memory of the finished build mapped as Yosys maps it
#                  (hw_build.lint/check-gowin-ram.py)
#   make load      the firmware into a running board over the UART (PORT);
#                  APP=<name>: an example instead of main.c
#   SDRAM_CODE=1   with sw_all, app: the code in the SDRAM, through the
#                  instruction cache (soc_pkg's PLUS_ICACHE_BUILD; CPU123 lab
#                  18): ../4.sw/link.lds, boot.s. Give it its own SW_BLD.
#                  With ICACHE=1 or SDRAM_CODE=1 the firmware keeps out of
#                  IMEM's top ICACHE_KB_BUILD KB: the cache's lines live there
#   OPT=-O2        with sw_all, app, apps: the firmware's -O level (default
#                  -Os; the firmware QA builds -O1 and -O2 too)
#   make all      csr_all, sw_all, hw_all
#
# The firmware toolchain: the xPack riscv-none-elf-gcc (CROSS), RV32IM.

SHELL     := /bin/bash
CROSS     ?= riscv-none-elf-
PYTHON    ?= python3
GW_SH     ?= gw_sh
GW        := top_build.GowinEDA# the Gowin EDA flow: run-hwbuild.tcl, and its project hw_build/
PORT      ?= /dev/ttyUSB1
APP       ?= main
VIDEO_OUT ?= HDMI
FCAPZ     ?= 0
ICACHE    ?= 0
CPU       ?= edubos5
FONT      ?= /usr/share/consolefonts/Lat15-VGA16.psf.gz
SDRAM_CODE ?= 0
OPT       ?= -Os# the firmware's -O level

SW      := ../4.sw
SW_BLD  := sw_build
CSR_GEN := csr_build/generated-files
SOC_PKG := ../2.rtl/3.eduSOC/soc_pkg.sv
APPS    := $(basename $(notdir $(wildcard $(SW)/examples/*.c)))
DRIVERS := $(SW)/string.c $(wildcard $(SW)/drivers/*.c)
HEADERS := $(SW)/edusoc.h $(wildcard $(SW)/drivers/*.h) $(CSR_GEN)/csr.h \
           $(wildcard $(SW)/examples/*.h) $(SW)/music/scores.h
MIDI    := $(sort $(wildcard $(SW)/music/*.mid))
MID2C   := $(PYTHON) $(SW)/music/mid2c.py -o $(SW)/music/scores.h $(MIDI)

# main.c builds into sw_build/, an example into sw_build/<name>/
ifeq ($(APP),main)
  APP_SRC := $(SW)/main.c
  OUT     := $(SW_BLD)/main
else
  APP_SRC := $(SW)/examples/$(APP).c
  OUT     := $(SW_BLD)/$(APP)/$(APP)
endif

# FreeRTOS (../4.sw/freertos): the examples that run on it get the kernel,
# its RISC-V port and our FreeRTOSConfig.h; freertos_full also queue.c,
# timers.c and heap_4.c, the options it measures (RTOS_FULL)
RTOS_APPS := freertos freertos_full tetris_rtos
RTOS      := $(SW)/freertos
RTOS_PORT := $(RTOS)/kernel/portable/GCC/RISC-V
# main's stack (link.lds), the interrupts' once the scheduler runs: 1 KB;
# tetris_rtos: 320 bytes, what they used in the bench (49 words) and 24 more,
# rounded up to 8 (lab 9)
RTOS_STACK := 0x400
ifeq ($(APP),tetris_rtos)
  RTOS_STACK := 0x140
endif
ifneq ($(filter $(APP),$(RTOS_APPS)),)
  APP_SRC += $(addprefix $(RTOS)/kernel/,tasks.c list.c) \
             $(RTOS_PORT)/port.c $(RTOS_PORT)/portASM.S
  HEADERS  += $(RTOS)/FreeRTOSConfig.h $(RTOS)/edusoc_rtos.h
  RTOS_INC := -I$(RTOS) -I$(RTOS)/kernel/include -I$(RTOS_PORT) \
              -I$(RTOS_PORT)/chip_specific_extensions/RISCV_MTIME_CLINT_no_extensions
  RTOS_LD  := -Wl,--defsym,STACK_SIZE=$(RTOS_STACK)
endif
ifeq ($(APP),freertos_full)
  APP_SRC  += $(addprefix $(RTOS)/kernel/,queue.c timers.c portable/MemMang/heap_4.c)
  RTOS_INC += -DRTOS_FULL=1
endif

# Lab 22, part 2: the same networks through two libraries. emlearn: its
# headers from its Python package, and libm for the activations it links.
# TFLite Micro: libtflm.a, from LAB_2's tflm/build.sh (TFLM_LIB=libtflm_mac4:
# step 5's, its dense layers on mac4). TFLite Micro does not fit IMEM's 32 KB;
# emlearn does (28.2 and 21.3 KB). Lab 22 runs all four on the ISS, so make
# apps skips them; those steps link them with more (IMEM_BYTES=...,
# SW_BLD=...)
LIB22     := ../1.labs/22.soundmind/LAB_2---Libraries
EML_APPS  := composer_eml voice_eml
TFLM_APPS := composer_tflm voice_tflm
TFLM_LIB  ?= libtflm
BIG_APPS  := $(EML_APPS) $(TFLM_APPS)
ifneq ($(filter $(APP),$(EML_APPS)),)
  APP_INC  := -isystem $(shell $(PYTHON) -c "import emlearn; print(emlearn.includedir)")
  APP_LIBS := -lm -lc
endif
ifneq ($(filter $(APP),$(TFLM_APPS)),)
  APP_INC  := -I$(LIB22)/tflm
  APP_LIBS := $(LIB22)/tflm/build/$(TFLM_LIB).a -lm -lc
endif
# TFLite Micro's model compiled ahead (LAB_2's aot/aot.py): <app>_net.cc
# calls TFLite Micro's reference kernel, with no interpreter; libtflm.a
# gives only its MultiplyByQuantizedMultiplier(). They fit IMEM, but need
# the TFLite Micro tree, so make apps skips them too. AOT_KERNEL=mac4: the
# dot products on mac4 (step 5's idea; lab 22 step 4's chip or the ISS)
AOT_APPS   := composer_aot voice_aot
AOT_KERNEL ?= ref
BIG_APPS   += $(AOT_APPS)
ifneq ($(filter $(APP),$(AOT_APPS)),)
  AOT_OBJ  := $(OUT)_net.o
  APP_LIBS := $(AOT_OBJ) $(LIB22)/tflm/build/libtflm.a
endif
AOT_CXXFLAGS = -march=rv32im$(RVC)_zicsr -mabi=ilp32 -Os -std=gnu++17 -Wall -Wextra -Werror \
                -fno-exceptions -fno-rtti -fno-threadsafe-statics -fno-use-cxa-atexit \
                -ffunction-sections -fdata-sections -fno-asynchronous-unwind-tables -DNDEBUG \
                -DTF_LITE_STATIC_MEMORY -DTF_LITE_STRIP_ERROR_STRINGS \
                -isystem $(LIB22)/tflm/build/tree -I$(SW)/drivers \
                -DAOT_MAC4=$(if $(filter mac4,$(AOT_KERNEL)),1,0)

soc_int = $(shell $(PYTHON) -c "import re,sys; t=open('$(SOC_PKG)').read(); \
  m=re.search(r'localparam\s+int\s+$(1)\s*=\s*([0-9_* ]+);', t); \
  print(eval(m.group(1).replace('_','')) if m else sys.exit('$(1) not in $(SOC_PKG)'))")
IMEM_BYTES := $(call soc_int,IMEM_BYTES)
DMEM_BYTES := $(call soc_int,DMEM_BYTES)
# PLUS_ICACHE: the cache's lines take IMEM's top ICACHE_KB_BUILD KB (link.lds)
ICACHE_BYTES := $(if $(filter 1,$(ICACHE) $(SDRAM_CODE)),$(shell echo $$(($(call soc_int,ICACHE_KB_BUILD) * 1024))),0)
# eduBOS5's PLUS_RVC (soc_pkg's PLUS_RVC_BUILD): C in -march
soc_bit = $(shell $(PYTHON) -c "import re,sys; t=open('$(SOC_PKG)').read(); \
  m=re.search(r'localparam\s+bit\s+$(1)\s*=\s*1.b([01]);', t); \
  print(m.group(1) if m else sys.exit('$(1) not in $(SOC_PKG)'))")
RVC := $(if $(and $(filter edubos5,$(CPU)),$(filter 1,$(call soc_bit,PLUS_RVC_BUILD))),c)

CFLAGS  := -march=rv32im$(RVC)_zicsr_zicntr -mabi=ilp32 $(OPT) -std=gnu11 -Wall -Wextra -Werror \
           -ffreestanding -fno-builtin -fno-asynchronous-unwind-tables -fno-unwind-tables \
           -ffunction-sections -fdata-sections -I$(SW) -I$(SW)/drivers -I$(CSR_GEN) $(RTOS_INC) \
           $(APP_INC)
SDRAM_AS := -Wa,--defsym,SDRAM_CODE=1  # boot.s: copy the code to the SDRAM
LDFLAGS  = -nostdlib -nostartfiles -static -Wl,--gc-sections \
           -Wl,-T,$(SW_BLD)/main.lds,-Map,$(OUT).map $(RTOS_LD) \
           $(if $(filter 1,$(SDRAM_CODE)),$(SDRAM_AS))

.PHONY: all csr_all sw_all app apps music font filelist hw_all gowin_ram load clean FORCE

all: csr_all sw_all hw_all

csr_all:
	$(MAKE) -f MakefileCSR

sw_all:
	$(MAKE) APP=main $(SW_BLD)/imem.INIT.vh

app:
	@[ "$(APP)" != main ] || { echo "make app: APP=<one of: $(APPS)>"; exit 1; }
	$(MAKE) $(SW_BLD)/$(APP)/imem.hex

apps:
	for a in $(filter-out $(BIG_APPS),$(APPS)); do $(MAKE) app APP=$$a || exit 1; done

# the linker script's settings: a change remakes it, though SW_BLD stays
LDS_DEFS := -D IMEM_BYTES=$(IMEM_BYTES) -D DMEM_BYTES=$(DMEM_BYTES) \
            -D SDRAM_CODE=$(SDRAM_CODE) -D ICACHE_BYTES=$(ICACHE_BYTES)
$(SW_BLD)/main.lds.defs: FORCE
	@mkdir -p $(SW_BLD)
	@echo '$(LDS_DEFS)' | cmp -s - $@ || echo '$(LDS_DEFS)' > $@

$(SW_BLD)/main.lds: $(SW)/link.lds $(SOC_PKG) $(SW_BLD)/main.lds.defs
	$(CROSS)cpp -P -undef $(LDS_DEFS) $< -o $@

$(OUT).elf: $(SW)/boot.s $(APP_SRC) $(DRIVERS) $(HEADERS) $(SW_BLD)/main.lds $(MIDI) $(AOT_OBJ)
	@mkdir -p $(dir $@)
	$(MID2C) --check
	$(CROSS)gcc $(CFLAGS) $(LDFLAGS) -o $@ $(SW)/boot.s $(APP_SRC) $(DRIVERS) $(APP_LIBS) -lgcc
	$(CROSS)size $@

$(AOT_OBJ): $(SW)/examples/$(APP)_net.cc $(SW)/examples/$(APP)_net.h
	@mkdir -p $(dir $@)
	$(CROSS)g++ $(AOT_CXXFLAGS) -c $< -o $@

$(OUT).bin: $(OUT).elf
	$(CROSS)objcopy -O binary $< $@
	$(CROSS)objdump -d -S $< > $(OUT).dump

$(SW_BLD)/imem.INIT.vh: $(SW_BLD)/main.bin imem.INIT.py
	$(PYTHON) imem.INIT.py $< $@ $(IMEM_BYTES)

$(SW_BLD)/$(APP)/imem.hex: $(OUT).bin imem.INIT.py
	$(PYTHON) imem.INIT.py --hex $(if $(RVC),--half) $< $@ $(IMEM_BYTES)

music:
	$(MID2C)

font:
	$(PYTHON) font.INIT.py $(FONT) $(SW_BLD)/font_pkg.sv

# VIDEO_OUT=LCD: soc_pkg.sv's VIDEO_OUT_BUILD becomes VIDEO_LCD, and ICACHE=1:
# PLUS_ICACHE_BUILD 1 (CPU123 lab 18), in a copy in $(GW)/hw_build/ that the
# file list names instead. FCAPZ=1: the top
# eduSOC_fcapz_top and its files (edusoc_fcapz in sources.sh); CPU=femtorv:
# FemtoRV's for eduBOS5's (edusoc_femtorv). The .sdc: top_sdc_cat, with
# eduSOC in u_soc
TOP   := $(if $(filter 1,$(FCAPZ)),eduSOC_fcapz_top,eduSOC_top)
LABEL := $(if $(filter 1,$(FCAPZ)),edusoc_fcapz,$(if $(filter femtorv,$(CPU)),edusoc_femtorv,eduSOC_top))
filelist:
	@[ "$(VIDEO_OUT)" = HDMI ] || [ "$(VIDEO_OUT)" = LCD ] || \
	  { echo "make filelist: VIDEO_OUT=HDMI or LCD"; exit 1; }
	@[ "$(FCAPZ)" = 0 ] || [ "$(FCAPZ)" = 1 ] || \
	  { echo "make filelist: FCAPZ=0 or 1"; exit 1; }
	@[ "$(CPU)" = edubos5 ] || { [ "$(CPU)" = femtorv ] && [ "$(FCAPZ)" = 0 ]; } || \
	  { echo "make filelist: CPU=edubos5 or femtorv (femtorv: FCAPZ=0)"; exit 1; }
	@mkdir -p $(GW)/hw_build
	echo $(TOP) > $(GW)/hw_build/top.txt
	cd .. && . 6.build/hw_build.lint/sources.sh && \
	  for f in $$(top_rtl 2.rtl $(LABEL)); do echo "../$$f"; done > 6.build/$(GW)/hw_build/filelist.f
	if [ "$(VIDEO_OUT)" = LCD ] || [ "$(ICACHE)" = 1 ]; then \
	  cp $(SOC_PKG) $(GW)/hw_build/soc_pkg.sv; \
	  if [ "$(VIDEO_OUT)" = LCD ]; then \
	    sed -i 's/VIDEO_OUT_BUILD = VIDEO_HDMI;/VIDEO_OUT_BUILD = VIDEO_LCD;/' $(GW)/hw_build/soc_pkg.sv; \
	    grep -q 'VIDEO_OUT_BUILD = VIDEO_LCD;' $(GW)/hw_build/soc_pkg.sv; \
	  fi; \
	  if [ "$(ICACHE)" = 1 ]; then \
	    sed -i "s/PLUS_ICACHE_BUILD = 1'b0;/PLUS_ICACHE_BUILD = 1'b1;/" $(GW)/hw_build/soc_pkg.sv; \
	    grep -q "PLUS_ICACHE_BUILD = 1'b1;" $(GW)/hw_build/soc_pkg.sv; \
	  fi; \
	  sed -i 's|^\.\./2\.rtl/3\.eduSOC/soc_pkg\.sv$$|$(GW)/hw_build/soc_pkg.sv|' $(GW)/hw_build/filelist.f; \
	  grep -qx '$(GW)/hw_build/soc_pkg.sv' $(GW)/hw_build/filelist.f; \
	fi
	cat eduSOC.cst eduSOC.video_$(shell echo $(VIDEO_OUT) | tr A-Z a-z).cst > $(GW)/hw_build/eduSOC.cst
	cd .. && . 6.build/hw_build.lint/sources.sh && \
	  top_sdc_cat . $(LABEL):$(TOP)$(if $(filter LCD,$(VIDEO_OUT)),@VIDEO_OUT=0) \
	  > 6.build/$(GW)/hw_build/eduSOC.sdc

hw_all: filelist
	$(MAKE) APP=main $(SW_BLD)/imem.INIT.vh
	cd $(GW) && $(GW_SH) run-hwbuild.tcl
	$(MAKE) gowin_ram

gowin_ram:
	$(PYTHON) hw_build.lint/check-gowin-ram.py $(GW)/hw_build

load: $(OUT).bin
	$(PYTHON) imem.UART.py --port $(PORT) --imem-bytes $(IMEM_BYTES) $<

clean:
	rm -f $(SW_BLD)/main.*
	rm -rf $(GW)/hw_build $(foreach a,$(APPS),$(SW_BLD)/$(a)/$(a).*)

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
