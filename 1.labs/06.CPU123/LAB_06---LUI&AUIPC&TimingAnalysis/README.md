[< Prev: CPU123 lab 5: jumps and branches](../LAB_05---JUMP&BRANCH/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 7: a system on chip, and its memory >](../LAB_07---SOC&Memory/README.md)<!-- nav -->

# CPU123 lab 6: LUI, AUIPC and timing analysis

An immediate in RV32I has 12 bits. So how does a program load 0xdeadbeef, or call a function 1 MB away? With two instructions that only make sense together. And how fast can this CPU go? The timing report tells, path by path.

**What you'll build:** lab 5's CPU plus `lui` and `auipc`: the last two RV32I instructions that compute something. Then you read Gowin's timing report and find the one path that sets the CPU's top speed.

<div align="center">
  <img alt="Block diagram of lab 6 on the Tang Nano 20K: lab 5's CPU (pll, S1, step, FSM, pc, ROM, instr, decoder, immediates, register file, rs1 and rs2, ALU, takebranch, next PC) with a new block, rd gets: pc + 4 for JAL and JALR, the U immediate for LUI, pc + the U immediate for AUIPC, else the ALU result. LED5 LUI, LED4 AUIPC, LED3 a jump, LED2 to LED0 the low bits of rd's new value" width="100%" src="0.doc/lab6-blocks.png">
</div>

**Where it lives:** every big constant and every far call. `li a0, 0xdeadbeef` and `call printf` are pseudo-instructions: the assembler writes `lui` + `addi` and `auipc` + `jalr`. Position-independent code (shared libraries, Linux's kernel modules) finds its own data with `auipc`.

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab6`](1.gowin/src/cpu123_lab6.sv) | the chip: lab 5, plus LUI and AUIPC in the "rd gets" choice |
| [`edubos5_pkg`](1.gowin/src/edubos5_pkg.sv) | the formats, the opcodes, the ALU's and the branches' codes |
| [`prog.S`](1.gowin/src/prog.S) | big constants, a call by `auipc` + `jalr`, a loop |
| [`ROM`](1.gowin/src/ROM.sv) | `prog.S`, assembled by [`make-rom.sh`](../0.common/make-rom.sh) |
| [`fpga_pll`](../../../2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv) | 54 MHz and a reset until the PLL locks |

| On the board | What it does |
|---|---|
| **S1** | reset: back to the first instruction |
| LED5, LED4 | LUI, AUIPC |
| LED3 | a jump (JAL, JALR) |
| LED2 to LED0 | bits 2 to 0 of what goes to rd (0 if nothing) |
| all off | a SYSTEM instruction |

### The U format: 20 bits on top

| Instruction | rd gets | Used for |
|---|---|---|
| `lui rd, imm20` | imm20 << 12 | the upper 20 bits of a constant; `addi` adds the lower 12 |
| `auipc rd, imm20` | pc + (imm20 << 12) | an address near the code: `la`, `call` |

`addi` sign-extends its 12 bits. So for 0xdeadbeef the low part, 0xeef, is negative (-0x111), and `lui` must take 0xdeadb **+ 1**: `lui x5, 0xdeadc` then `addi x5, x5, -0x111`. The assembler's `li` does this for you.

`auipc` + `jalr` is a call to anywhere within ±2 GB: `auipc` gives the upper part of the distance, `jalr` adds the lower 12 bits and jumps:

```asm
auipc x1, 0          # x1 = this address, 0x18
jalr  x1, 16(x1)     # go to 0x18 + 16 = 0x28; x1 = 0x20, the way back
```

**AUIPC never jumps.** It only writes rd. The old lab's CPU also loaded its sum into the PC, so the program went off to 0x000fa004. The bench catches that at once (Results).

**The PC counts words.** `pc` is bits 31..2 of the address, so `auipc` adds `imm_uload[31:2]` to it and writes `{sum, 2'b00}` to rd: exact, since the U immediate's low 12 bits are 0. The jumps do the same with `imm_jump[31:2]` and `imm_brnch[31:2]`: their bits 1..0 are never used (`NC_imm_low`). Take bits with a slice (`x[31:2]`), not a shift and a cast: in the old lab, a `>> 2` on the AUIPC sum, on its way into the 30-bit PC, gave wrong values in both the PC and rd. A slice says which bits, and the reader sees it.

### Timing analysis: what limits the clock

Every clock, a signal leaves a flop, crosses logic and wires, and must reach the next flop before the next clock edge. Gowin's timing analyzer checks every such path. The worst one is the **critical path**; Fmax = 1 / its delay.

<div align="center">
  <img alt="Lab 6's critical path as Gowin reports it: from the register file's block RAM output (rs1), through the x0 choice, a carry chain that compares rs1 and rs2 for a branch, the taken-or-not choice of the next PC, into the pc flop. Below, one 18.52 ns clock at 54 MHz: 2.26 ns clock-to-out of the block RAM, 4.42 ns in logic cells, 8.66 ns in routing, 3.15 ns slack left. A second panel: a CPU step every 16,777,216 clocks, so the data have far more than one clock, but the tool checks one" width="100%" src="0.doc/lab6-timing.png">
</div>

Lab 6's worst path at 54 MHz (Gowin 1.9.12.04): from the register file's block RAM (rs1) through the branch compare (a carry chain) and the next-PC choice into `pc`. 11 logic levels, 15.34 ns: 2.26 ns clock-to-out, 4.42 ns in cells, 8.66 ns in wires. More than half is routing, as is usual in an FPGA. Slack +3.15 ns, so Fmax 65.0 MHz.

How to read the report (`impl/pnr/cpu123_lab6.tr.html` after a build, or *Timing Analysis Report* in Gowin EDA):

1. **Max Frequency Summary:** the clock, its constraint (54 MHz from `timing.sdc`), its Fmax.
2. **Setup paths:** the worst first. Slack = required time - arrival time; negative is a fail.
3. **A path's detail:** each cell (`tINS`) and wire (`tNET`), with the running total. Find the long jumps: those are the places to fix.

**A multicycle path.** This CPU does one step every 16,777,216 clocks, so its data have 16 million clocks to settle, not one. The timing tool doesn't know that; it checks one clock. You could tell it with `set_multicycle_path` (an MCP), but here it is not needed: one clock is met. An MCP is your promise that the data wait: the tool trusts it, and a simulation cannot check it either, since there every signal settles in zero time. The old lab tried one (no FETCH_REGS, MCP = 2): the simulation looked perfect, while on the chip the logic took longer than a clock.

## The real-life concept

- **Two-instruction constants**: fixed 32-bit instructions can't hold a 32-bit immediate. ARM (`movw`/`movt`) and MIPS (`lui`/`ori`) do the same.
- **PC-relative addressing** makes code position-independent.
- **Static timing analysis** signs off every chip: no chip ships on simulation alone.
- **Routing delay** dominates in FPGAs: placement matters as much as logic levels.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; the assembler is optional):

```sh
bash 2.sim/run-sim.sh            # ROM.sv vs prog.S, lint, then the bench; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab6.fst, for its WaveCrux session 2.sim/tb_cpu123_lab6.wavecrux
PICS=1 bash 2.sim/run-sim.sh     # also draw 0.doc/lab6-wave.png (Python 3, matplotlib)
```

The bench, [`tb_cpu123_lab6.sv`](2.sim/tb_cpu123_lab6.sv), checks 200 instructions against [`rv32i_ref_pkg`](../0.common/rv32i_ref_pkg.sv), the RV32I reference model: the PC, the register write, the next PC, the LEDs. LUI and AUIPC must both run, and x1 to x9 must end as `prog.S` says.

<div align="center">
  <img alt="Timing diagram from the bench, clocks 22 to 36. The call: auipc x1,0 at 0x18 writes 0x18 to x1; jalr x1,16(x1) at 0x1c writes the return address 0x20 and next_pc is 0x28; lui x7,0x80000 at 0x28 writes 0x80000000; jalr x0,0(x1) at 0x2c returns: next_pc 0x20, no write" width="100%" src="0.doc/lab6-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab6.wavecrux` (*File > Open*) after a `WAVES=1` run; its RISC-V decoder lists the instructions.

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                     # -> impl/pnr/cpu123_lab6.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab6.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab6.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04:

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Check | Result |
|---|---|
| `ROM.sv` is `prog.S` (riscv-none-elf-as 15.2) | same |
| Verilator lint of `cpu123_lab6` | clean |
| `tb_cpu123_lab6`, Verilator and JanusHDL `--strict --xprop merge`: 200 instructions; LUI 4, AUIPC 65 | ✅ |
| the old AUIPC, which also jumps, in the same bench | <img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> at 0x04, next PC 0x000fa004, want 0x08 |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, timing | met: 54 MHz, Fmax 65.0 MHz (worst slack +3.146 ns) |
| Gowin, resources | 1219 logic (946 LUT, 273 ALU), 163 registers (7 in the I/O blocks), 2 BSRAM (the register file), 1 PLL |

Fmax moves by a few MHz from one design to the next (lab 5: 57.6 MHz) with where the placer puts things, not only with the logic.

**Status:** simulated; board test pending.

## Try it yourself

1. Load 0x7ff and 0x800 into registers with `lui` + `addi`. Why does one need `lui x, 1`?
2. Call `func` with the assembler's `call func` instead of the two lines. Look at `ROM.sv`: what did it write?
3. Find the worst path in your own build's report. Which RTL signal is each cell? (`rs1_13_s19` is a LUT on rs1, bit 13.)
4. **Bold:** remove the FETCH_REGS state (read rs1 and rs2 straight from the register file). The CPU needs fewer steps per instruction. What happens to Fmax, and to the block RAMs?

## Go further

- [The RISC-V Instruction Set Manual, Volume I](https://docs.riscv.org/reference/isa/unpriv/rv32.html): "Integer Register-Immediate Instructions", LUI and AUIPC.
- [RISC-V Assembly Programmer's Manual](https://github.com/riscv-non-isa/riscv-asm-manual/blob/main/src/asm-manual.adoc): `li`, `la`, `call` and what they expand to.
- [Static timing analysis](https://en.wikipedia.org/wiki/Static_timing_analysis): setup, hold, slack.

[Next: CPU123 lab 7: a system on chip, and its memory >](../LAB_07---SOC&Memory/README.md)<!-- nav -->

-----------
#### End-of-Document
