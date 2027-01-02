[< Prev: CPU123 lab 1: memory with preloaded patterns](../LAB_01---MemoryPreloadedPatterns/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 3: register file and pipeline >](../LAB_03---RegBank&Pipeline/README.md)<!-- nav -->

# CPU123 lab 2: the instruction decoder

A CPU reads a 32-bit number and knows what to do: add, jump, load. The secret is a fixed layout. Seven bits on the right say what kind of instruction it is, and the rest falls into place.

**What you'll build:** the front end of a RISC-V CPU. A program counter walks a ROM of real RISC-V instructions. Each one lands in the instruction register, the decoder says which kind it is, and the immediates (the constants inside the instruction) are put together. The LEDs show the decoder's answer, one instruction every 0.31 s.

<div align="center">
  <img alt="Block diagram of lab 2 on the Tang Nano 20K. The 27 MHz oscillator on pin 4 feeds fpga_pll: 54 MHz and srst_n, on at once while the PLL is not locked or S1 on pin 88 is pressed, off 2 clocks later. A step counter makes one CPU step every 0.31 s. The pc register addresses the ROM with pc bits 4 to 2; the ROM's 8 instructions go to the instr register; the opcode goes to the decoder, marked new, and the instruction bits to the immediates block, marked new. The decoder drives the LED trace, which drives pins 15 to 20, LED0 to LED5: LED0 JAL, LED1 STORE, LED2 LOAD, LED3 ALUIMM, LED4 ALUREG, LED5 a beat; all off for SYSTEM" width="100%" src="0.doc/lab2-blocks.png">
</div>

**Where it lives:** every CPU has one, from the 8-bit chip in a washing machine to a server. In RISC-V the decoder is unusually simple, on purpose: the registers sit at the same bits in every format, so the CPU can read them before it even knows the instruction.

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab2`](1.gowin/src/cpu123_lab2.sv) | the chip: clock and reset, step, pc, instruction register, decoder, immediates, LEDs |
| [`edubos5_pkg`](1.gowin/src/edubos5_pkg.sv) | the instruction formats as packed structs, one union over them, the opcodes |
| [`ROM`](1.gowin/src/ROM.sv) | 8 instructions, built by hand from their fields |
| [`fpga_pll`](../../../2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv) | 27 MHz x 2 = 54 MHz (`MULT` 2), and a reset until the PLL locks (labs 2 to 9) |

| On the board | What it does |
|---|---|
| **S1** | reset: back to the first instruction |
| LED5 | the beat: it toggles at each step |
| LED4 to LED0 | ALUREG, ALUIMM, LOAD, STORE, JAL: the kind of the instruction |
| all off | a SYSTEM instruction (here: `ebreak`) |

### Six formats, one layout

<div align="center">
  <img alt="The six RISC-V instruction formats, bit 31 on the left, bit 0 on the right. R (ALUREG): funct7, rs2, rs1, funct3, rd, opcode. I (ALUIMM, LOAD, JALR, SYSTEM): imm 11 to 0, rs1, funct3, rd, opcode. S (STORE): imm 11 to 5, rs2, rs1, funct3, imm 4 to 0, opcode. B (branches): imm 12 and 10 to 5, rs2, rs1, funct3, imm 4 to 1 and 11, opcode. U (LUI, AUIPC): imm 31 to 12, rd, opcode. J (JAL): imm 20, 10 to 1, 11, 19 to 12, rd, opcode. Every field is named in its box; rs1, rs2 and rd sit at the same bits in every format" width="100%" src="0.doc/instruction-formats.png">
</div>

- **opcode**, bits 6 to 0: which kind. The decoder looks only at these.
- **rd, rs1, rs2**: the registers written and read. Always at the same bits.
- **funct3, funct7**: which operation of the kind: `add` or `sub`, `beq` or `bne`.
- **imm**: a constant. Its bits are scattered, so that the sign is always bit 31 and most bits stay in place across formats. Cheaper wires, at the price of a puzzle for you.

### The package: names, not bit numbers

[`edubos5_pkg`](1.gowin/src/edubos5_pkg.sv) describes each format as a `struct packed`, and puts them in a `union packed`: six views of the same 25 bits. With the opcode, that is `instr_t`. Now `instr.grp.reg2reg.rd` means "bits 11 to 7", and a typo is a compile error, not a silent bug.

### The decoder: one bit per kind

```systemverilog
unique case (instr.opcode)
  ALUREG:  instr_decode.ALUREG = HI;
  ALUIMM:  instr_decode.ALUIMM = HI;
  ...
  default: instr_decode.SYSTEM = HI;  // anything unknown: SYSTEM
endcase
```

`instr_decode` is **one-hot**: exactly one of its 10 bits is 1. The later labs ask "is it a branch?" with one bit, not seven.

### The immediates: wires and a sign

No logic at all: each immediate is wires from the instruction, with bit 31 (the sign) copied into the bits above. `addi x1, x0, -1` holds 0xfff in imm[11:0], and becomes 0xffffffff.

### Clock and step

Clocking the CPU from a counter bit makes a clock out of logic: skewed, glitchy, and invisible to timing analysis. Here one clock, 54 MHz, runs everything. A counter gives a one-clock pulse, `step`, every 16,777,216 clocks (0.31 s); the CPU moves only on a step. The bench sets `STEP_CLKS = 1`: a step every clock.

## The real-life concept

- **Fixed-length encoding:** every instruction is 32 bits, so the next one is always at pc + 4.
- **Fields at fixed places** make the decoder small and fast; x86, with 1 to 15 bytes an instruction, needs much more.
- **One-hot decode:** many decode bits, each one simple to use.
- **A clock enable, not a slow clock:** one clock net, and timing analysis sees every path.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh            # lint, then the bench; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab2.fst, for its WaveCrux session 2.sim/tb_cpu123_lab2.wavecrux
PICS=1 bash 2.sim/run-sim.sh     # also draw 0.doc/lab2-wave.png (Python 3, matplotlib)
```

The bench, [`tb_cpu123_lab2.sv`](2.sim/tb_cpu123_lab2.sv), runs the ROM 3 times. At each step it checks the PC, the instruction against what the assembler makes of the ROM's comment, the decoder's one bit, all five immediates against the RISC-V spec, and the LEDs.

<div align="center">
  <img alt="Timing diagram from the bench, clocks 1 to 10, a step every clock. pc counts 0, 4, 8, up to 0x20. instr shows nop, add x1,x0,x0, then addi x1,x1,1 four times, lw x2,0(x1), sw x2,0(x1), ebreak. Below, the decode bits: ALUREG is 1 for nop and add; ALUIMM for the four addi; LOAD for lw; STORE for sw; SYSTEM for ebreak. imm_iload is 1 for the addi, 0 for lw, 2 for sw; imm_store is 2 for lw (its rd bits), 0 for sw" width="100%" src="0.doc/lab2-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab2.wavecrux` (*File > Open*) after a `WAVES=1` run. Its RISC-V decoder (*View > Toggle Transactions Panel*) lists each instruction in assembly.

<div align="center">
  <img alt="WaveCrux view of the bench, 2.0 to 3.0 µs, one instruction per step from about 2.05 µs. The rows show the lab's signals; the RISC-V decoder lane and the Transactions table below list each instruction with its PC in assembly: nop, add x1,x0,x0, addi x1,x1,1, lw x2,0(x1), sw x2,0(x1), ebreak. The first row is red: the instruction before the first step is not a valid one" width="100%" src="0.doc/tb_cpu123_lab2-wavecrux.png">
</div>

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                     # -> impl/pnr/cpu123_lab2.fs; fails if timing is missed
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab2.fs   # or the Gowin Programmer
```

The IDE does the same: open `cpu123_lab2.gprj`, *Run All*. openFPGALoader runs in WSL once the board is passed to it with usbipd-win ([Console](../../../6.build/README.md#console)).

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab2.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint of `cpu123_lab2` | clean |
| `tb_cpu123_lab2`, Verilator and JanusHDL `--strict --xprop merge`: 24 instructions | ✅ |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, timing | met: 54 MHz, Fmax 284.8 MHz |
| Gowin, resources | 46 logic (22 LUT, 24 ALU), 40 registers (6 in the I/O blocks), 1 PLL |

**Status:** simulated; board test pending.

## Try it yourself

1. Write `slli x3, x1, 31` into the ROM by hand: its fields, then its hex. Check with `riscv-none-elf-as` and `objdump -d`.
2. The ROM's entry 6 once said `sw x2, 0(x1)` but encoded `sw x1, 0(x2)`. Find the two fields that were swapped. Why does the bench catch it?
3. Show funct3 on LED2..LED0 instead of LOAD, STORE, JAL. Which instructions light which LEDs?
4. **Bold:** make the decoder flag an illegal instruction: a known opcode with an unknown funct3 or funct7. Light LED5 for it, and add a test to the bench.

## Go further

- [The RISC-V Instruction Set Manual, Volume I](https://docs.riscv.org/reference/isa/unpriv/rv32.html): chapter "RV32I Base Integer Instruction Set", the formats and their immediates.
- [RISC-V Green Card](https://inst.eecs.berkeley.edu/~cs61c/fa17/img/riscvcard.pdf): every instruction and its encoding on one page.
- [One-hot](https://en.wikipedia.org/wiki/One-hot): the encoding of `instr_decode`.

[Next: CPU123 lab 3: register file and pipeline >](../LAB_03---RegBank&Pipeline/README.md)<!-- nav -->

-----------
#### End-of-Document
