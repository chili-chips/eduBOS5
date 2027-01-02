[< Prev: CPU123 lab 6: LUI, AUIPC and timing analysis](../LAB_06---LUI&AUIPC&TimingAnalysis/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 8: loads and stores, aligned or not >](../LAB_08---LOAD&STOREunaligned/README.md)<!-- nav -->

# CPU123 lab 7: a system on chip, and its memory

Until now the program was logic: a `case` statement that the synthesis turned into LUTs. A real computer keeps its program in memory, and the CPU is one block of several. This lab splits the chip into a CPU core and a memory, joined by a bus.

**What you'll build:** lab 6's CPU as a core of its own, `cpu123_core`, with an instruction port; an 8 KB memory in block RAM, `cpu123_mem`, loaded with the program at power-up; and a top that wires them. The program computes Fibonacci numbers up to F(47) = 2,971,215,073, the last one that fits 32 bits.

<div align="center">
  <img alt="Block diagram of lab 7: the 27 MHz oscillator and fpga_pll, S1 into it for srst_n, the step counter; cpu123_core, lab 6's CPU, with a new instruction port: imem_addr, 11 bits, to cpu123_mem, and imem_rdat, 32 bits, back a clock later; cpu123_mem, new, 8 KB of block RAM, 2048 words, loaded at power-up from prog_pkg.sv, made from prog.S by make-mem.sh; the LED pins" width="100%" src="0.doc/lab7-blocks.png">
</div>

**Where it lives:** every microcontroller and phone chip is a system on chip (SoC): CPU cores, memories and peripherals on one die, joined by buses. Splitting them is what lets one CPU core go into many chips.

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab7`](1.gowin/src/cpu123_lab7.sv) | the chip: PLL, S1, step; the core and the memory; the LED pins |
| [`cpu123_core`](1.gowin/src/cpu123_core.sv) | lab 6's CPU, with an instruction port instead of its ROM |
| [`cpu123_mem`](1.gowin/src/cpu123_mem.sv) | 2048 words of 32 bits in block RAM: a read a clock after its address |
| [`prog.S`](1.gowin/src/prog.S) | Fibonacci, then a check of F(47) |
| [`prog_pkg`](1.gowin/src/prog_pkg.sv) | `prog.S` as the memory's start-up contents, by [`make-mem.sh`](../0.common/make-mem.sh) |
| [`edubos5_pkg`](1.gowin/src/edubos5_pkg.sv), [`fpga_pll`](../../../2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv) | as in lab 6 |

| On the board | What it does |
|---|---|
| **S1** | reset: back to the first instruction |
| LED5, LED4 | LUI, AUIPC |
| LED3 | a jump (JAL, JALR): on for good once F(47) is right |
| LED2 to LED0 | bits 2 to 0 of what goes to rd |
| all off | `ebreak`: F(47) was wrong |

### A read takes a clock

Block RAM is synchronous: it takes the address at a clock edge and gives the word after it. Lab 6's ROM answered in the same clock. So the core must ask one clock early: in EXECUTE, the instruction's last step, it sends `next_pc`, not `pc`. At the next edge the memory reads, and in FETCH_INSTR the word is there.

<div align="center">
  <img alt="Why the address is next_pc in EXECUTE: a time line of three CPU steps. In EXECUTE, imem_addr is next_pc; at the clock edge the block RAM reads it; in FETCH_INSTR imem_rdat holds the next instruction and instr takes it; in FETCH_REGS imem_addr is pc again. Beside it, lab 6's ROM, which answered in the same clock" width="100%" src="0.doc/lab7-fetch.png">
</div>

```systemverilog
if (state == EXECUTE) imem_addr = next_pc;   // the word must be there in FETCH_INSTR
else                  imem_addr = pc;
```

### The program in memory

`make-mem.sh` assembles `prog.S`, then writes each word into `prog_pkg.sv`, with its address and its disassembly as a comment. `cpu123_mem` copies them into the memory in an `initial` block: Gowin EDA builds that into the bitstream, and the simulators run it at time 0. The rest of the memory is 0 in the FPGA, X (unknown) in a 4-state simulator. (The loop stops at the program's end: Gowin EDA allows at most 2000 turns.)

**A memory that is never written is a ROM,** and a synthesis tool may build a ROM out of LUTs, its contents folded into the logic. Then the logic depends on the program: an instruction the program never uses can vanish from the CPU. That is why every CPU must be tested on every instruction. Here an attribute keeps it a memory: `syn_romstyle = "block_rom"` for Gowin EDA, `rom_style = "block"` for Yosys.

| Gowin 1.9.12.04 | Logic | BSRAM | Fmax |
|---|---|---|---|
| with the attribute: a block RAM | 1243 (936 LUT, 307 ALU) | 6 (4 memory, 2 register file) | 60.9 MHz |
| without: LUTs | 1264 (957 LUT, 307 ALU), 12 more registers | 2 (register file) | 56.7 MHz |

The register file is two block RAMs: the synthesis found two read ports (rs1, rs2) and one write port, and made a copy for each read port.

## The real-life concept

- **SoC**: cores, memories, peripherals, and buses between them.
- **Synchronous memory**: an address now, the data a clock later. Pipelines are built around it.
- **Harvard and von Neumann**: here instructions have their own port; lab 8 adds a data port to the same memory.
- **Boot images**: a program built into the bitstream, as a boot ROM is built into a microcontroller.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; the assembler is optional):

```sh
bash 2.sim/run-sim.sh            # prog_pkg.sv vs prog.S, lint, then the bench; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab7.fst, for its WaveCrux session 2.sim/tb_cpu123_lab7.wavecrux
PICS=1 bash 2.sim/run-sim.sh     # also draw 0.doc/lab7-wave.png (Python 3, matplotlib)
```

The bench, [`tb_cpu123_lab7.sv`](2.sim/tb_cpu123_lab7.sv), checks 260 instructions against [`rv32i_ref_pkg`](../0.common/rv32i_ref_pkg.sv): each must be the memory's word at its PC, and its PC, register write, next PC and LEDs must be right. At the end x1 to x6 must be as `prog.S` says, and the CPU must wait at `done`.

<div align="center">
  <img alt="Timing diagram from the bench, clocks 13 to 30, in the Fibonacci loop. In each EXECUTE, imem_addr becomes next_pc; a clock later, in FETCH_INSTR, imem_rdat holds that instruction and instr takes it: add x5,x1,x2; addi x1,x2,0; addi x2,x5,0; addi x3,x3,1; bltu x3,x4,next, which jumps back to 0x10" width="100%" src="0.doc/lab7-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab7.wavecrux` (*File > Open*) after a `WAVES=1` run; its RISC-V decoder lists the instructions.

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                     # -> impl/pnr/cpu123_lab7.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab7.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab7.fs`.

The whole Fibonacci run takes about 4 minutes at one step every 0.31 s; then LED3 stays on.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| `prog_pkg.sv` is `prog.S` (riscv-none-elf-as 15.2) | same |
| Verilator lint of `cpu123_lab7` | clean |
| `tb_cpu123_lab7`, Verilator and JanusHDL `--strict --xprop merge`: 260 instructions, all fetched from block RAM; F(47) = 2971215073 | ✅ |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, timing | met: 54 MHz, Fmax 60.9 MHz |
| Gowin, resources | 1243 logic (936 LUT, 307 ALU), 167 registers (7 in the I/O blocks), 6 BSRAM, 1 PLL |

**Status:** simulated; board test pending.

## Try it yourself

1. Change `prog.S` to stop at F(30), run `make-mem.sh`, and see the bench fail on x2. Then fix its `WANT` list.
2. Send `pc` instead of `next_pc` in EXECUTE. What does the bench say, and why?
3. Build without the `syn_romstyle` attribute, and look at the resources. Then add `sub` instructions to `prog.S`: does the LUT count move?
4. **Bold:** the memory has 2048 words and the program 14. Make the core start at another address, so two programs fit.

## Go further

- [System on a chip](https://en.wikipedia.org/wiki/System_on_a_chip): what is on one, and why.
- [Harvard architecture](https://en.wikipedia.org/wiki/Harvard_architecture): separate instruction and data paths, and the modified form most CPUs use.
- [Fibonacci sequence](https://en.wikipedia.org/wiki/Fibonacci_sequence): why F(47) is the last one in 32 bits.

[Next: CPU123 lab 8: loads and stores, aligned or not >](../LAB_08---LOAD&STOREunaligned/README.md)<!-- nav -->

-----------
#### End-of-Document
