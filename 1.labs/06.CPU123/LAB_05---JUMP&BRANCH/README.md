[< Prev: CPU123 lab 4: the ALU](../LAB_04---ALU/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 6: LUI, AUIPC and timing analysis >](../LAB_06---LUI&AUIPC&TimingAnalysis/README.md)<!-- nav -->

# CPU123 lab 5: jumps and branches

Until now the CPU walked its program in a straight line. `if`, `for`, `while` and every function call need one more thing: a way to go somewhere else.

**What you'll build:** lab 4's CPU with a next-PC mux. The six branches (`beq`, `bne`, `blt`, `bge`, `bltu`, `bgeu`) jump when their compare is true; `jal` and `jalr` always jump, and save the return address, pc + 4, in rd. That is a function call and its return.

<div align="center">
  <img alt="Block diagram of lab 5 on the Tang Nano 20K. As in lab 4: the 27 MHz oscillator on pin 4 feeds fpga_pll at 54 MHz; S1 on pin 88 into fpga_pll, which makes srst_n; a step every 0.31 s; the FSM; pc, ROM with prog.S, instr, decoder, immediates, register file, rs1 and rs2, ALU with its result back to rd. New: takebranch, which compares rs1 and rs2 for BEQ, BNE, BLT, BGE, BLTU, BGEU, and says taken; and next PC: JAL pc + imm, JALR rs1 + imm, a taken branch pc + imm, else pc + 4. next_pc goes back to pc. JAL and JALR also write the return address, pc + 4, to rd. LED trace: LED0 to LED2 the ALU result's bits 0 to 2, LED3 ALUIMM, LED4 JALR, LED5 JAL" width="100%" src="0.doc/lab5-blocks.png">
</div>

**Where it lives:** every loop and every function call in every program. A branch is so common (about one instruction in six) that fast CPUs guess its outcome before they know it: branch prediction.

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab5`](1.gowin/src/cpu123_lab5.sv) | the chip: lab 4, plus the branch compare and the next-PC mux |
| [`edubos5_pkg`](1.gowin/src/edubos5_pkg.sv) | the formats, the ALU's codes, plus the branches' funct3 |
| [`prog.S`](1.gowin/src/prog.S) | a jump, a call and its return, every branch kind taken |
| [`ROM`](1.gowin/src/ROM.sv) | `prog.S`, assembled by [`make-rom.sh`](../0.common/make-rom.sh) |
| [`fpga_pll`](../../../2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv) | 54 MHz and a reset until the PLL locks |

| On the board | What it does |
|---|---|
| **S1** | reset: back to the first instruction |
| LED5, LED4 | JAL, JALR |
| LED3 | ALUIMM |
| LED2 to LED0 | the ALU result's bits 2 to 0 |
| all off | a SYSTEM instruction |

### The next PC

| Instruction | Next PC | rd gets |
|---|---|---|
| `jal rd, label` | pc + imm (J format, ±1 MiB) | pc + 4 |
| `jalr rd, imm(rs1)` | (rs1 + imm), bit 0 cleared | pc + 4 |
| `beq rs1, rs2, label` and the others | taken: pc + imm (B format, ±4 KiB); not taken: pc + 4 | nothing |
| anything else | pc + 4 | (the ALU's result) |

`jal` is a call: `jal ra, func` jumps and keeps the way back in `ra` (x1). `jalr x0, 0(ra)` is the return: it jumps to `ra`, and throws the new return address away in x0. The assembler has short forms for both: `jal func` and `ret`.

### Six compares

| funct3 | Branch | Taken when |
|---|---|---|
| 000 | `beq` | rs1 == rs2 |
| 001 | `bne` | rs1 != rs2 |
| 100 | `blt` | rs1 < rs2, signed |
| 101 | `bge` | rs1 >= rs2, signed |
| 110 | `bltu` | rs1 < rs2, unsigned |
| 111 | `bgeu` | rs1 >= rs2, unsigned |

`bge` is "greater **or equal**": the opposite of `blt`. There is no `bgt`: `bgt a, b` is `blt b, a` with the registers swapped, and the assembler does that for you.

### The PC counts words

The PC here is `pc[31:2]`: instructions are 4 bytes, so the two low bits are always 0, and the CPU doesn't store them. A byte offset like `imm_jump` drops its two low bits before it is added.

`jalr` is the trap. Its target is rs1 + imm, and **both** may have low bits that are not 0. Add first, then drop the low bits:

```systemverilog
jalr_target = rs1 + imm_iload;            // the byte address
...
instr_decode.JALR: next_pc = jalr_target[31:2];
```

The old lab dropped them first, `(imm >>> 2) + (rs1 >>> 2)`, and lost the carry. `prog.S` has a case that needs it: `jalr x4, 2(x7)` with x7 = 0x0a must go to 0x0c, not 0x08. (RISC-V clears only bit 0 of a JALR target; bit 1 set would be a misaligned jump, a trap. This CPU has no traps; lab 13 adds them.)

## The real-life concept

- **Control flow** is the PC's mux: +4, a PC-relative offset, or a register.
- **PC-relative branches** make code position-independent: it runs at any address.
- **Calls and returns** are `jal` and `jalr` with a link register; the stack comes with loads and stores.
- **Signed and unsigned compares** of the same bits: `blt` and `bltu` disagree on 0xffffffff < 1.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; the assembler is optional):

```sh
bash 2.sim/run-sim.sh            # ROM.sv vs prog.S, lint, then the bench; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab5.fst, for its WaveCrux session 2.sim/tb_cpu123_lab5.wavecrux
PICS=1 bash 2.sim/run-sim.sh     # also draw 0.doc/lab5-wave.png (Python 3, matplotlib)
SEED=7 bash 2.sim/run-sim.sh     # other start values for the registers
```

The bench, [`tb_cpu123_lab5.sv`](2.sim/tb_cpu123_lab5.sv), checks 200 instructions against [`rv32i_ref_pkg`](../0.common/rv32i_ref_pkg.sv), the RV32I reference model: the PC, the register write, the next PC, the LEDs. Each branch kind must be taken at least once, and x1 to x7 must end as `prog.S` says.

<div align="center">
  <img alt="Timing diagram from the bench, clocks 7 to 24, three steps an instruction. pc: 4, 8, 0x14, 0x18, 0xc, 0x10. instr: addi x1,x0,1; addi x2,x0,1; jal x3,label1; addi x7,x3,-2; jalr x4,2(x7); addi x5,x0,1; beq x1,x2,label2. At the jal, rf_wdat is 0xc, the return address, and next_pc is 0x14. The addi gives x7 = 0xa. At the jalr, rs1 is 0xa, rf_wdat is 0x1c and next_pc is 0xc. At the beq, takebranch goes to 1 and next_pc is 0x1c" width="100%" src="0.doc/lab5-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab5.wavecrux` (*File > Open*) after a `WAVES=1` run; its RISC-V decoder lists the executed instructions, jumps included.

<div align="center">
  <img alt="WaveCrux view of the bench, 2.0 to 3.0 µs, one instruction per step from about 2.05 µs. The rows show the lab's signals; the RISC-V decoder lane and the Transactions table below list each instruction with its PC in assembly: li ra,1, li sp,1, jal gp,12, addi t2,gp,-2, jalr tp,2(t2), li t0,1, beq ra,sp,12; takebranch and next_pc show each jump" width="100%" src="0.doc/tb_cpu123_lab5-wavecrux.png">
</div>

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                     # -> impl/pnr/cpu123_lab5.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab5.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab5.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04:

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Check | Result |
|---|---|
| `ROM.sv` is `prog.S` (riscv-none-elf-as 15.2) | same |
| Verilator lint of `cpu123_lab5` | clean |
| `tb_cpu123_lab5`, Verilator and JanusHDL `--strict --xprop merge`: 200 instructions; taken: beq 1, bne 33, blt 32, bge 32, bltu 32, bgeu 32 | ✅ |
| the old JALR, `(imm >>> 2) + (rs1 >>> 2)`, in the same bench | <img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> next PC 0x08, want 0x0c |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, timing | met: 54 MHz, Fmax 57.6 MHz |
| Gowin, resources | 1160 logic (908 LUT, 252 ALU), 155 registers (7 in the I/O blocks), 2 BSRAM (the register file), 1 PLL |

**Status:** simulated; board test pending.

## Try it yourself

1. Write a loop in `prog.S` that counts x1 from 0 to 10, and shows it on the LEDs. Which branch ends it?
2. Write a function `double` (`add a0, a0, a0`, then `ret`), and call it three times. Watch `ra` in WaveCrux.
3. Make `bge` a "greater than": what breaks in the bench, and which line of `prog.S` tells?
4. **Bold:** a branch costs three steps whether taken or not. Sketch a CPU that fetches the next instruction during EXECUTE. What must it do when a branch is taken?

## Go further

- [The RISC-V Instruction Set Manual, Volume I](https://docs.riscv.org/reference/isa/unpriv/rv32.html): "Control Transfer Instructions".
- [Branch predictor](https://en.wikipedia.org/wiki/Branch_predictor): how fast CPUs guess.
- [RISC-V calling convention](https://github.com/riscv-non-isa/riscv-elf-psabi-doc/blob/master/riscv-cc.adoc): `ra`, `sp`, `a0` and the rest.

[Next: CPU123 lab 6: LUI, AUIPC and timing analysis >](../LAB_06---LUI&AUIPC&TimingAnalysis/README.md)<!-- nav -->

-----------
#### End-of-Document
