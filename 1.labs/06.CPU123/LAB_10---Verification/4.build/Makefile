#=====================================
# Directories, files and includes setup
#=====================================
SW_SRC_DIR              = ../2.sw
RISCV_TESTS            := $(wildcard ../2.sw/riscv-tests/*.S)
RISCV64_INCLUDES_DIR   := ../2.sw/rv64ui/
RISCV32_INCLUDES_DIR   := ../2.sw/riscv-tests/
HW_SRC_DIR              = ../1.gowin

# the compiler prefix (default: the xPack riscv-none-elf-)
CROSS                  ?= riscv-none-elf-

SW_BUILD_DIR            = sw_build
TESTS_BUILD_DIR         = tests

GREEN := $(shell tput -Txterm setaf 2)
RESET := $(shell tput -Txterm sgr0)

# Compiler flags and files w custom Linker script
COMPILER_FLAGS = -mabi=ilp32 -nostdlib -nostartfiles -ffreestanding -march=rv32i -mstrict-align \
 -Wl,-build-id=none,-Bstatic,-T,$(SW_SRC_DIR)/linker.ld,-Map,$(SW_BUILD_DIR)/main.map,--strip-debug

COMPILER_FILES = $(SW_SRC_DIR)/start.S $(SW_SRC_DIR)/main.c

COMPILER_FLAGS_TESTS = -mabi=ilp32 -nostdlib -nostartfiles -march=rv32i -mstrict-align \
 -Wl,--build-id=none,-Bstatic,-T,$(SW_SRC_DIR)/linker.ld,-Map,tests/main.map,--strip-debug -lgcc


# Targets: .hex .bin .txt .elf flavours of the program
all: clean sw load_verilog

sw: program.hex program.bin disassembly.txt
	@echo "$(GREEN)Build successful.$(RESET)"; \

program.hex: $(SW_BUILD_DIR)/program.elf
	$(CROSS)objcopy -O verilog $(SW_BUILD_DIR)/program.elf $(SW_BUILD_DIR)/program.hex

program.bin: $(SW_BUILD_DIR)/program.elf
	$(CROSS)objcopy -I elf32-littleriscv -O binary $(SW_BUILD_DIR)/program.elf $(SW_BUILD_DIR)/program.bin

disassembly.txt: $(SW_BUILD_DIR)/program.elf
	$(CROSS)objdump -D $(SW_BUILD_DIR)/program.elf > $(SW_BUILD_DIR)/disassembly.txt

$(SW_BUILD_DIR)/program.elf: $(SW_BUILD_DIR)
	$(CROSS)gcc $(COMPILER_FLAGS) $(COMPILER_FILES) -o $(SW_BUILD_DIR)/program.elf -lgcc

$(SW_BUILD_DIR):
	mkdir -p $(SW_BUILD_DIR)

# Special case: compile RISC-V compliance tests, produce .bins 
$(TESTS_BUILD_DIR)_dir:
	mkdir -p $(TESTS_BUILD_DIR)

tests/%.elf: $(SW_SRC_DIR)/riscv-tests/%.S $(TESTS_BUILD_DIR)_dir
	$(CROSS)gcc -I$(RISCV64_INCLUDES_DIR) $(COMPILER_FLAGS_TESTS) -o $@ $<

tests/%.hex: tests/%.elf
	$(CROSS)objcopy -I elf32-littleriscv -O verilog $< $@

tests/%.txt: tests/%.elf
	$(CROSS)objdump -D $< > $@

tests: $(TESTS_BUILD_DIR)_dir $(patsubst $(SW_SRC_DIR)/riscv-tests/%.S,tests/%.elf,$(wildcard $(SW_SRC_DIR)/riscv-tests/*.S)) \
		   $(patsubst $(SW_SRC_DIR)/riscv-tests/%.S,tests/%.txt,$(wildcard $(SW_SRC_DIR)/riscv-tests/*.S)) \
		   $(patsubst $(SW_SRC_DIR)/riscv-tests/%.S,tests/%.hex,$(wildcard $(SW_SRC_DIR)/riscv-tests/*.S))

load_verilog: program.bin
	python3 imem.INITv2.py ./$(SW_BUILD_DIR)/program.hex

clean:
	rm -rf $(SW_BUILD_DIR); \
	rm -rf $(TESTS_BUILD_DIR); \
	rm -f  $(HW_SRC_DIR)/src/imem.INIT.vh
	rm -f  $(HW_SRC_DIR)/src/dmem.INIT.vh



.PHONY: all clean
