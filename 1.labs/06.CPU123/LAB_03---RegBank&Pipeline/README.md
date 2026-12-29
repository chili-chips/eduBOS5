[< Prev: CPU123 lab 2: the instruction decoder](../LAB_02---InstructionDecoder/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 4: the ALU >](../LAB_04---ALU/README.md)<!-- nav -->

# CPU123 lab 3: register file and pipeline

A CPU without registers is a calculator without memory: it can decode `add x3, x1, x2`, but where are x1 and x2? This lab gives the CPU its 32 registers, and the rhythm to use them.

**What you'll build:** lab 2's decoder, plus the register file of RV32I (x0 to x31, 32 bits each) and a three-step FSM: fetch the instruction, fetch its registers, execute. No ALU yet (lab 4), so the write port writes 0. LED5 lights in EXECUTE; the others show the instruction's kind.

<div align="center">
  <img alt="Block diagram of lab 3 on the Tang Nano 20K. As in lab 2: the 27 MHz oscillator on pin 4 feeds fpga_pll at 54 MHz; S1 on pin 88 into fpga_pll, which makes srst_n; a step every 0.31 s; pc, ROM, instr register and decoder; an LED trace to pins 15 to 20. New: an FSM, FETCH_INSTR then FETCH_REGS then EXECUTE, one step each; and the register file, x0 to x31, 32 bits, x0 reads 0. The instr register sends the rs1, rs2 and rd fields to the register file, which is read into the rs1 and rs2 registers in FETCH_REGS. The write port writes 0 in EXECUTE; the ALU comes in lab 4. The immediates are drawn dashed: used from lab 4. LED trace: LED0 JAL, LED1 STORE, LED2 LOAD, LED3 ALUIMM, LED4 ALUREG, LED5 EXECUTE" width="100%" src="0.doc/lab3-blocks.png">
</div>

**Where it lives:** every CPU has a register file, its fastest memory: an RV32I core has 31 usable registers of 32 bits, and a phone's 64-bit ARM core has 31 of 64 bits. Its size is a design choice: more registers mean fewer slow trips to memory, but longer instructions.

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab3`](1.gowin/src/cpu123_lab3.sv) | the chip: lab 2, plus the register file and the FSM |
| [`edubos5_pkg`](1.gowin/src/edubos5_pkg.sv) | the instruction formats, as in lab 2 |
| [`ROM`](1.gowin/src/ROM.sv) | lab 2's 8 instructions |
| [`fpga_pll`](../../../2.rtl/1.lib/0.vendor/GOWIN/fpga_pll.sv) | 54 MHz and a reset until the PLL locks |

| On the board | What it does |
|---|---|
| **S1** | reset: back to the first instruction, FETCH_INSTR |
| LED5 | on in EXECUTE: one step in three |
| LED4 to LED0 | ALUREG, ALUIMM, LOAD, STORE, JAL |
| all off | a SYSTEM instruction |

### Three steps an instruction

<div align="center">
  <img alt="The FSM of lab 3. It moves on only on a step; between steps it waits. srst_n low, at power-up or from S1, sets FETCH_INSTR, pc 0 and instr a NOP. FETCH_INSTR goes to FETCH_REGS on a step, FETCH_REGS to EXECUTE, EXECUTE back to FETCH_INSTR. In FETCH_INSTR: instr gets ROM at pc. In FETCH_REGS: rs1 gets x of instr.rs1, rs2 gets x of instr.rs2, x0 reads 0. In EXECUTE: x of rd gets 0, the ALU comes in lab 4; not x0, only an instruction with an rd; pc gets pc + 4" width="90%" src="0.doc/lab3-fsm.png">
</div>

| State | What happens |
|---|---|
| FETCH_INSTR | `instr <= ROM[pc]` |
| FETCH_REGS | `rs1 <= x[instr.rs1]`, `rs2 <= x[instr.rs2]` |
| EXECUTE | `x[rd] <= 0` (lab 4: the ALU's result); `pc <= pc + 4` |

**Is it a pipeline?** Not yet, despite the lab's name. One instruction goes through all three steps before the next one starts: a *multi-cycle* CPU. A pipeline overlaps them: while one instruction executes, the next one is fetched. eduBOS5 does that, with 2 or 3 stages.

### The register file

```systemverilog
cpu_data_t rf[32];  // x0..x31

always_ff @(posedge clk) begin : _rf_write
  if (rf_we == HI) begin
    rf[instr.grp.reg2reg.rd] <= rf_wdat;
  end
end : _rf_write
```

- **One write port, two read ports**: an `add` reads two registers and writes one.
- **x0 is always 0.** The write port never writes it (`rd != 0` in `rf_we`); the read ports return 0 for it. That makes `add x1, x0, x0` a "set to 0", and `addi x0, x0, 0` a NOP.
- **Who writes?** Every instruction with an rd: not STORE and not a branch, whose bits 11 to 7 are a part of the immediate, and not SYSTEM (`ebreak` here).
- **No reset** on the 32 registers: RISC-V says nothing about their value at power-up, and a reset would cost a mux per bit. Your program writes a register before it reads it.

### Where did the register file go?

Look at the Gowin results: 42 registers, not 32 x 32 = 1024. The register file only ever holds 0, and nothing reads rs1 and rs2 yet, so synthesis removes them all. Logic whose output nobody uses is free to delete. Lab 4 uses them, and the register file comes back.

## The real-life concept

- **A register file** is a small, fast, multi-ported memory; its ports set how many instructions a CPU can start a clock.
- **A multi-cycle CPU** reuses its hardware in steps, an FSM decides which.
- **x0 hard-wired to 0** saves an opcode for `mv`, `nop`, `neg` and many more: they are other instructions with x0.
- **Synthesis removes unused logic**: what you write is not always what you get.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup):

```sh
bash 2.sim/run-sim.sh            # lint, then the bench; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh # the backup: the same in Verilator
WAVES=1 bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab3.fst, for its WaveCrux session 2.sim/tb_cpu123_lab3.wavecrux
PICS=1 bash 2.sim/run-sim.sh     # also draw 0.doc/lab3-wave.png (Python 3, matplotlib)
```

The bench, [`tb_cpu123_lab3.sv`](2.sim/tb_cpu123_lab3.sv), runs the ROM 3 times. It checks the FSM's order, the PC, each instruction, the write enable (EXECUTE, an rd, not x0), that x0 and every register written read 0, and the LEDs.

<div align="center">
  <img alt="Timing diagram from the bench, clocks 1 to 15, a step every clock. state cycles FETCH_INSTR, FETCH_REGS, EXECUTE. pc stays 0 for the first instruction, then 4, 8, 0xc, 0x10. instr: nop, add x1,x0,x0, then addi x1,x1,1. rs1 and rs2 hold random start values until the first FETCH_REGS, then 0. rf_we is 1 in each EXECUTE. rd is 1" width="100%" src="0.doc/lab3-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab3.wavecrux` (*File > Open*) after a `WAVES=1` run; its RISC-V decoder lists the executed instructions.

<div align="center">
  <img alt="WaveCrux view of the bench, 2.0 to 3.0 µs, one instruction per step from about 2.05 µs. The rows show the lab's signals; the RISC-V decoder lane and the Transactions table below list each instruction with its PC in assembly: add, addi ra,ra,1, lw sp,0(ra), sw sp,0(ra)" width="100%" src="0.doc/tb_cpu123_lab3-wavecrux.png">
</div>

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                     # -> impl/pnr/cpu123_lab3.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab3.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab3.fs`.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint of `cpu123_lab3` | clean |
| `tb_cpu123_lab3`, Verilator and JanusHDL `--strict --xprop merge`: 24 instructions | ✅ |
| eduBOS5 `run-lint.sh`, all phases; `run-format.sh --check`; LintCrux | 0 findings; clean; clean |
| Gowin, timing | met: 54 MHz, Fmax 295.9 MHz |
| Gowin, resources | 51 logic (27 LUT, 24 ALU), 42 registers (6 in the I/O blocks), 1 PLL; the register file is optimized away (see above) |

**Status:** simulated; board test pending.

## Try it yourself

1. Write 0x1234 instead of 0 to rd (`rf_wdat`), and run the bench. Which check fails, and why? Then look at the Gowin resources again.
2. Drop the FETCH_REGS state: read the registers straight into the ALU's inputs. What does it save, what does it cost? (Lab 6 goes there.)
3. Light LED5 in FETCH_REGS instead. Can you tell the three steps apart on the board?
4. **Bold:** a two-stage pipeline: fetch the next instruction while this one executes. What breaks when an instruction reads the register the one before it writes?

## Go further

- [Processor register](https://en.wikipedia.org/wiki/Processor_register) and [register file](https://en.wikipedia.org/wiki/Register_file).
- [Instruction pipelining](https://en.wikipedia.org/wiki/Instruction_pipelining): the step from multi-cycle to overlapped.
- [The RISC-V Instruction Set Manual, Volume I](https://docs.riscv.org/reference/isa/unpriv/rv32.html): "Programmers' Model for Base Integer ISA", x0 and the 31 others.

[Next: CPU123 lab 4: the ALU >](../LAB_04---ALU/README.md)<!-- nav -->

-----------
#### End-of-Document
