[< Prev: CPU123 lab 3: register file and pipeline](../LAB_03---RegBank&Pipeline/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 5: jumps and branches >](../LAB_05---JUMP&BRANCH/README.md)<!-- nav -->

# CPU123 lab 4: the ALU

This is the lab where the CPU starts to compute. 19 of the 40 instructions of RV32I are arithmetic and logic, and one block does them all: the ALU, the Arithmetic Logic Unit.

**What you'll build:** lab 3's CPU with an ALU. It adds, subtracts, shifts, compares and does logic, on two registers (ALUREG) or a register and an immediate (ALUIMM), and writes the result back to rd. The program is now real assembly, [`prog.S`](1.gowin/src/prog.S): every ALU instruction at least once. The LEDs show the result's low 4 bits.

<div align="center">
  <img alt="Block diagram of lab 4 on the Tang Nano 20K. As in lab 3: the 27 MHz oscillator on pin 4 feeds fpga_pll at 54 MHz; S1 on pin 88 into fpga_pll, which makes srst_n; a step every 0.31 s; the FSM FETCH_INSTR, FETCH_REGS, EXECUTE; pc addresses the ROM with pc bits 9 to 2, the ROM holds prog.S in 256 words; instr register; decoder; register file x0 to x31 read into rs1 and rs2. New: the ALU, which takes rs1, rs2 and the immediate: add, sub, shifts, compares, logic. Its result goes back to rd in the register file, and its low bits to the LED trace. LED trace: LED0 to LED3 the ALU result's bits 0 to 3, LED4 ALUIMM, LED5 ALUREG, on pins 15 to 20" width="100%" src="0.doc/lab4-blocks.png">
</div>

**Where it lives:** in every CPU, GPU core and microcontroller. A modern laptop CPU has a few ALUs per core, so it can start several of these instructions in one clock.

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab4`](1.gowin/src/cpu123_lab4.sv) | the chip: lab 3, plus the ALU and the write-back |
| [`edubos5_pkg`](1.gowin/src/edubos5_pkg.sv) | the formats, plus the ALU's funct3 and funct7 codes |
| [`prog.S`](1.gowin/src/prog.S) | the program, in RISC-V assembly |
| [`ROM`](1.gowin/src/ROM.sv) | `prog.S`, assembled by [`make-rom.sh`](../0.common/make-rom.sh) |
| [`fpga_pll`](../../../2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv) | 54 MHz and a reset until the PLL locks |

| On the board | What it does |
|---|---|
| **S1** | reset: back to the first instruction |
| LED5, LED4 | ALUREG, ALUIMM |
| LED3 to LED0 | the ALU result's bits 3 to 0 |
| all off | a SYSTEM or unknown opcode (past the program, the ROM holds 0) |

### One ALU, two kinds of input

```text
add  x3, x1, x2     # ALUREG: rs1 + rs2
addi x3, x1, 5      # ALUIMM: rs1 + imm
```

The two do the same work on a different second operand. So the ALU is one block, with a mux in front: `aluin_2` is rs2 for ALUREG, the I-immediate for ALUIMM. funct3 picks the operation:

| funct3 | ALUREG | ALUIMM | What |
|---|---|---|---|
| 000 | `add`, `sub` | `addi` | sum; funct7 bit 5 picks `sub` |
| 001 | `sll` | `slli` | shift left, 0s come in |
| 010 | `slt` | `slti` | 1 if rs1 < op2, signed |
| 011 | `sltu` | `sltiu` | 1 if rs1 < op2, unsigned |
| 100 | `xor` | `xori` | |
| 101 | `srl`, `sra` | `srli`, `srai` | shift right: 0s come in, or the sign; funct7 bit 5 picks |
| 110 | `or` | `ori` | |
| 111 | `and` | `andi` | |

There is no `subi`: `addi x1, x1, -5` does it. RISC-V leaves out every instruction that another one already covers.

### Signed or unsigned: the same bits

0xffffffff is -1 signed, and 4,294,967,295 unsigned. The adder doesn't care: the sum's bits are the same. Only compares and the right shift differ. In SystemVerilog, `$signed()` makes the difference:

```systemverilog
SLT:  alu_out = cpu_data_t'($signed(aluin_1) < $signed(aluin_2));
SLTU: alu_out = cpu_data_t'(aluin_1 < aluin_2);
...
alu_out = aluin_1 >> shamt;                          // srl: logical
alu_out = cpu_data_t'($signed(aluin_1) >>> shamt);   // sra: arithmetic
```

`>>>` copies the sign only on a **signed** operand. On an unsigned one it is a plain `>>`: a classic bug.

### The program

[`prog.S`](1.gowin/src/prog.S) is assembly: write it, then make the ROM with the real assembler.

```sh
cd 1.gowin/src
bash ../../../0.common/make-rom.sh "CPU123 lab 4" prog.S ROM.sv
```

[`make-rom.sh`](../0.common/make-rom.sh) runs `riscv-none-elf-as` and `objdump` (xPack GCC, or `CROSS=riscv64-unknown-elf-` for Ubuntu's), and writes `ROM.sv` with each instruction's assembly as a comment. `run-sim.sh` checks that `ROM.sv` is still `prog.S`.

## The real-life concept

- **One ALU, muxed inputs:** reg-reg and reg-imm forms share the hardware.
- **Two's complement:** add and subtract are the same circuit for signed and unsigned.
- **funct3/funct7** as the ALU's opcode: the decoder only says "ALU", the instruction says which.
- **A reference model** checks a CPU: the bench runs every instruction on a model of RV32I in SystemVerilog, and compares.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; the assembler is optional):

```sh
bash 2.sim/run-sim.sh            # ROM.sv vs prog.S, lint, then the bench; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab4.fst, for its WaveCrux session 2.sim/tb_cpu123_lab4.wavecrux
PICS=1 bash 2.sim/run-sim.sh     # also draw 0.doc/lab4-wave.png (Python 3, matplotlib)
SEED=7 bash 2.sim/run-sim.sh     # other start values for the registers
```

The bench, [`tb_cpu123_lab4.sv`](2.sim/tb_cpu123_lab4.sv), checks 300 instructions: the program, the 0s past it, and the program again. Each one against [`rv32i_ref_pkg`](../0.common/rv32i_ref_pkg.sv), an RV32I reference model: the PC, the register write (which and what value), the LEDs. At the end x1 to x19 must hold what `prog.S` says.

<div align="center">
  <img alt="Timing diagram from the bench, clocks 4 to 18, three steps an instruction. state cycles FETCH_INSTR, FETCH_REGS, EXECUTE. pc 0, 4, 8, 0xc, 0x10. instr: addi x1,x0,1; addi x2,x1,0; addi x3,x2,0; addi x4,x0,1; sub x3,x2,x1. rs1 is read in FETCH_REGS: 0, then 1. alu_out: 1, 1, 1, 1, then 0 for the sub. rf_we is 1 in each EXECUTE. rd: 1, 2, 3, 4, 3" width="100%" src="0.doc/lab4-wave.png">
</div>

rs2 shows a random value for an `addi`: its bits 24 to 20 are part of the immediate, so the register it reads is meaningless, and x1 is not yet written. The ALU ignores it.

**WaveCrux:** open `2.sim/tb_cpu123_lab4.wavecrux` (*File > Open*) after a `WAVES=1` run; its RISC-V decoder lists the executed instructions.

<div align="center">
  <img alt="WaveCrux view of the bench, 2.0 to 3.0 µs, one instruction per step from about 2.05 µs. The rows show the lab's signals; the RISC-V decoder lane and the Transactions table below list each instruction with its PC in assembly: li ra,1, mv sp,ra, then the ALU operations down to sub, sll and xori" width="100%" src="0.doc/tb_cpu123_lab4-wavecrux.png">
</div>

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                     # -> impl/pnr/cpu123_lab4.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab4.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab4.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.42.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| `ROM.sv` is `prog.S` (riscv-none-elf-as 15.2) | same |
| Verilator lint of `cpu123_lab4` | clean |
| `tb_cpu123_lab4`, Verilator and JanusHDL `--strict --xprop merge`: 300 instructions, x1 to x19 | ✅ |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, timing | met: 54 MHz, Fmax 70.7 MHz |
| Gowin, resources | 666 logic (601 LUT, 65 ALU), 66 registers (7 in the I/O blocks), 2 BSRAM (the register file), 1 PLL |

**Status:** simulated; board test pending.

The ALU is why the clock is 54 MHz, not eduSOC's 108: one step reads a register, goes through the ALU and writes the result, and that takes 14 ns. Built for 108 MHz, labs 4 and 5 miss it (Fmax 83 and 77 MHz); at 54 MHz they meet timing. Lab 6 is about such paths.

## Try it yourself

1. Add `lui` to the program before you read on: which instruction format, and why does the bench complain?
2. Change `sra` to use `>>>` on the unsigned `aluin_1`. Which line of `prog.S` catches it?
3. Show bits 7 to 4 of the result on the LEDs, and change `prog.S` so the LEDs count.
4. **Bold:** `add`, `sub`, `slt` and `sltu` each get an adder or a comparator of their own. Rewrite the ALU with one 33-bit adder for all four, and compare the Gowin LUT count.

## Go further

- [Arithmetic logic unit](https://en.wikipedia.org/wiki/Arithmetic_logic_unit).
- [Two's complement](https://en.wikipedia.org/wiki/Two%27s_complement): one adder for signed and unsigned.
- [The RISC-V Instruction Set Manual, Volume I](https://docs.riscv.org/reference/isa/unpriv/rv32.html): "Integer Computational Instructions".

[Next: CPU123 lab 5: jumps and branches >](../LAB_05---JUMP&BRANCH/README.md)<!-- nav -->

-----------
#### End-of-Document
