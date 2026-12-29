[< Prev: CPU123 lab 7: a system on chip, and its memory](../LAB_07---SOC&Memory/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 9: a smaller core, and C on it >](../LAB_09---SizeOptimization&Compiling/README.md)<!-- nav -->

# CPU123 lab 8: loads and stores, aligned or not

32 registers are not much. Arrays, strings, the stack: all of it lives in memory, and a CPU reaches it with loads and stores. Bytes, halfwords, words, at any address, even one that straddles two words.

**What you'll build:** lab 7's SoC with a data port. The core gets `lb`, `lh`, `lw`, `lbu`, `lhu`, `sb`, `sh`, `sw`; the memory gets a second port with a write enable per byte. An access that crosses into the next word takes two memory accesses, done in hardware.

<div align="center">
  <img alt="Block diagram of lab 8: lab 7's SoC, the core now with a data port: dmem_addr, dmem_we (one bit per byte lane), dmem_wdat to the memory, dmem_rdat back a clock later. The memory is dual-port: port I reads instructions, port D reads and writes data, in four byte lanes. LEDs: LED5 LOAD, LED4 STORE, LED3 two accesses, LED2 to LED0 the low bits of rd, taken when an instruction ends" width="100%" src="0.doc/lab8-blocks.png">
</div>

**Where it lives:** every `x = a[i]` and every function's stack frame. RISC-V is a load-store architecture: only loads and stores touch memory, every other instruction works on registers.

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab8`](1.gowin/src/cpu123_lab8.sv) | the chip: lab 7, the data port wired, the LEDs taken at the end of each instruction |
| [`cpu123_core`](1.gowin/src/cpu123_core.sv) | lab 7's core plus loads, stores, and two more FSM states |
| [`cpu123_mem`](1.gowin/src/cpu123_mem.sv) | 8 KB, two ports: I (instructions, read) and D (data, read or write, 4 byte lanes) |
| [`prog.S`](1.gowin/src/prog.S) | every load and store kind, at the offsets that matter, 5 words of data |
| [`prog_pkg`](1.gowin/src/prog_pkg.sv) | `prog.S` in the memory, by [`make-mem.sh`](../0.common/make-mem.sh) |
| [`edubos5_pkg`](1.gowin/src/edubos5_pkg.sv), [`fpga_pll`](../../../2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv) | as in lab 7, plus the loads' funct3 |

| On the board | What it does |
|---|---|
| **S1** | reset: back to the first instruction |
| LED5, LED4 | LOAD, STORE |
| LED3 | it crossed a word: two accesses |
| LED2 to LED0 | bits 2 to 0 of what goes to rd |

### Byte lanes

Memory is 32 bits wide, and RISC-V is little-endian: byte 0 of a word is its bits 7..0. A store of one byte must write one byte and leave the other three alone. So the memory has 4 lanes, each its own 8-bit RAM with its own write enable, `dmem_we[i]`.

<div align="center">
  <img alt="The byte lanes of SB, SH and SW at byte offsets 0 to 3: which bytes of this word and of the next word each access writes. SB writes one lane, at its offset. SH writes two; at offset 3 its second byte goes to lane 0 of the next word. SW writes four; at offsets 1, 2 and 3 its upper bytes go to the next word: two accesses. be8 = be << offset, wdat8 = rs2 << 8 x offset; bits 3..0 of be8 for this word, 7..4 for the next" width="100%" src="0.doc/lab8-lanes.png">
</div>

The core shifts in a 64-bit view of two words: the byte enables `be8 = be << offset` and the data `wdat8 = rs2 << (8 * offset)`. Bits 3..0 of `be8` go to this word; if any of bits 7..4 is set, the access **crosses**, and those go to the next word, a step later. A load is the same backwards: the two words side by side, shifted right by the offset, then cut to a byte or halfword and extended with the sign (`lb`, `lh`) or with 0s (`lbu`, `lhu`).

### Two more states

<div align="center">
  <img alt="The FSM of lab 8: FETCH_INSTR, FETCH_REGS, EXECUTE, then back for most instructions. A store that crosses goes EXECUTE, MEM_HI (the next word, bytes 7..4), back. A load in one word: EXECUTE, LOAD_WB (rd gets the data). A load that crosses: EXECUTE, MEM_HI (keeps the first word), LOAD_WB. pc and rd change only in an instruction's last state" width="100%" src="0.doc/lab8-fsm.png">
</div>

| Instruction | Steps | Why |
|---|---|---|
| store in one word | 3 | written at the end of EXECUTE |
| store across two words | 4 | MEM_HI writes the second word |
| load in one word | 4 | the data come a clock after the address: LOAD_WB |
| load across two words | 5 | MEM_HI reads the second word, LOAD_WB joins them |

The instruction ends (it "retires") in its last state: only then do `pc` and rd change, and the LEDs show it.

### Misaligned: hardware, a trap, or nothing

RISC-V lets a CPU choose. A misaligned access may work (as here), or trap, so that firmware does it byte by byte (Zicsr and a trap handler: small hardware, slow when it happens), or not be supported at all. The hardware way costs a 32-bit register (`ld_lo`), the 64-bit shifts, and one extra step; compilers almost never make a misaligned access, but packed network headers do. Lab 10's `ma_data` test checks this hardware.

**Two ports, one word.** If port I reads the word that port D writes in the same clock (a store into the very next instruction), the block RAM gives the old bytes or the new: not said which. `cpu123_mem` says so in its RTL (`'x`), so that a simulation shows it and the synthesis need not add logic to choose.

## The real-life concept

- **Load-store architecture**: RISC-V, ARM: memory only through loads and stores.
- **Byte enables (strobes)**: every bus has them: AXI `WSTRB`, Wishbone `SEL`.
- **Endianness**: little-endian (RISC-V, x86, ARM as used) puts the low byte first; network order is big-endian.
- **Misaligned access**: in hardware, by trap, or forbidden: each CPU family chose.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; the assembler is optional):

```sh
bash 2.sim/run-sim.sh            # prog_pkg.sv vs prog.S, lint, then the bench; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab8.fst, for its WaveCrux session 2.sim/tb_cpu123_lab8.wavecrux
PICS=1 bash 2.sim/run-sim.sh     # also draw 0.doc/lab8-wave.png (Python 3, matplotlib)
```

The bench, [`tb_cpu123_lab8.sv`](2.sim/tb_cpu123_lab8.sv), runs the reference model [`rv32i_ref_pkg`](../0.common/rv32i_ref_pkg.sv) with a memory of its own, loaded with the same program. For each instruction, when it ends: its PC, its word, its register write (a load's data too) and its next PC. After each store, the bytes it wrote and the bytes around them must be in the chip's memory as in the reference. Every load and store kind must run, some across two words, and the registers and the data must end as `prog.S` says.

<div align="center">
  <img alt="Timing diagram from the bench, clocks 54 to 62: sw x1,9(x10), then lw x9,9(x10), both at address 0x69, which crosses from word 0x68 into word 0x6c. The store: EXECUTE writes lanes 1110 of word 0x68 with e7270c00, MEM_HI writes lane 0001 of word 0x6c with 05. The load: EXECUTE reads word 0x68 (e7270ca8), MEM_HI reads word 0x6c (afaead05), LOAD_WB writes 0x05e7270c to x9. A load's dmem_wdat is not used: x here, as its rs2 field is part of the offset" width="100%" src="0.doc/lab8-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab8.wavecrux` (*File > Open*) after a `WAVES=1` run; its RISC-V decoder lists the instructions.

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                     # -> impl/pnr/cpu123_lab8.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab8.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab8.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| `prog_pkg.sv` is `prog.S` (riscv-none-elf-as 15.2) | same |
| Verilator lint of `cpu123_lab8` | clean |
| `tb_cpu123_lab8`, Verilator and JanusHDL `--strict --xprop merge`: 80 instructions; LB 4, LH 9, LW 15, LBU 11, LHU 6, SB 3, SH 6, SW 7; across two words 12 loads, 6 stores | ✅ |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, timing | met: 54 MHz, Fmax 54.1 MHz |
| Gowin, resources | 1463 logic (1176 LUT, 287 ALU), 192 registers (7 in the I/O blocks), 6 BSRAM, 1 PLL |

The worst path now ends at the LED trace: from the instruction register through the load's shift and sign into the LED flops, with 0.04 ns to spare. Lab 9 makes the core smaller.

**Status:** simulated; board test pending.

## Try it yourself

1. Store a byte at every offset of one word, then load the word. Predict the value, then check it in WaveCrux.
2. Change `lb x4, 2(x10)` to `lbu`. Which line of the bench's `WANT` list must change?
3. Make the core trap-free but strict: a misaligned access does nothing. How many lines of RTL go, and which `prog.S` lines break?
4. **Bold:** a load takes 4 steps, but its data are there after EXECUTE's clock. Merge LOAD_WB into the next FETCH_INSTR. What must the register file do?

## Go further

- [Endianness](https://en.wikipedia.org/wiki/Endianness): little, big, and why networks chose big.
- [Data structure alignment](https://en.wikipedia.org/wiki/Data_structure_alignment): padding, packing, and what misaligned costs.
- [The RISC-V Instruction Set Manual, Volume I](https://docs.riscv.org/reference/isa/unpriv/rv32.html): "Load and Store Instructions", misaligned accesses included.

[Next: CPU123 lab 9: a smaller core, and C on it >](../LAB_09---SizeOptimization&Compiling/README.md)<!-- nav -->

-----------
#### End-of-Document
