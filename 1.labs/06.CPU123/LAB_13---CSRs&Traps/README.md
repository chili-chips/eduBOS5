[< Prev: CPU123 lab 12: VProc](../LAB_12---VProc/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 14: interrupts >](../LAB_14---Interrupts/README.md)<!-- nav -->

# CPU123 lab 13: CSRs and traps

What should a CPU do when it meets an instruction it cannot run? Until now, the lab CPU skips it silently as a NOP. A real CPU asks for help.

Lab 9's core runs every RV32I instruction, but it has no CSRs: `ecall`, `ebreak` and every CSR instruction do nothing, and a jump to a bad address just goes there. This lab gives it the machine-mode trap system of RISC-V.

**What you'll build:** lab 9's core with Zicsr, the trap CSRs and one more FSM state, TRAP. An illegal instruction, `ecall`, `ebreak` or a jump to an address that is not a multiple of 4 now stops the program and calls a handler. The chip gets a console too: a UART transmitter, so the handler can print what happened. The C program makes each kind of trap on purpose, and the handler reports each one and carries on.

<div align="center">
  <img alt="Lab 13's core: lab 9's FSM (FETCH_INSTR, FETCH_REGS, EXECUTE, MEM_HI, LOAD_WB) plus a new TRAP state: EXECUTE goes to TRAP on a trap, TRAP fetches from mtvec and goes to FETCH_INSTR; one clock more, as the trap is known late in EXECUTE. The new machine-mode CSRs, read and written with csrrw, csrrs, csrrc and the i forms: mstatus 0x300 (MIE, MPIE), mtvec 0x305 (where the handler is), mepc 0x341 (the instruction that trapped), mcause 0x342 (2 illegal, 3 ebreak, 11 ecall, 0 misaligned jump), mtval 0x343 (the bad instruction, or the address), mscratch 0x340, misa 0x301 and the read-only ID registers. What traps: an illegal instruction (also csrr cycle: no counters), ecall, ebreak, a jump or taken branch to an address that is not a multiple of 4. What does not trap: a misaligned load or store (lab 8 does it in hardware). WFI is a NOP. MRET goes back to mepc. The chip adds a UART transmitter at 0x8000_000C, 115200 baud" width="100%" src="0.doc/lab13-blocks.png">
</div>

**Where it lives:** traps are the base every operating system stands on. A system call (`ecall`) is how a program asks Linux to open a file; a breakpoint (`ebreak`) is how a debugger stops it; an illegal instruction trap lets an OS emulate instructions the CPU lacks. FreeRTOS's tasks yield with `ecall` ([09.TetriSaraj-RTOS](../../09.TetriSaraj-RTOS)).

## How it works

| Block | Its job |
|---|---|
| [`cpu123_lab13`](1.gowin/src/cpu123_lab13.sv) | the chip: lab 9's, plus the UART at `0x8000_000C` |
| [`cpu123_core`](1.gowin/src/cpu123_core.sv) | lab 9's core, plus Zicsr, the trap CSRs, traps, MRET, the TRAP state |
| [`edubos5_pkg`](1.gowin/src/edubos5_pkg.sv) | the SYSTEM decode, the CSR addresses, the causes |
| [`cpu123_uart_tx`](../0.common/cpu123_uart_tx.sv) | the console: 8N1, 115200 baud, on the Tang Nano's USB serial port |
| [`start.S`](1.gowin/sw/start.S) | `mtvec` = `trap_entry`; `trap_entry` saves the registers, calls C, restores, `mret` |
| [`main.c`](1.gowin/sw/main.c) | five kinds of trap on purpose, and `trap_handler()` that prints each |

| On the board | What it does |
|---|---|
| **S1** | reset: the program starts again |
| LED5 to LED0 | the step the program is at (1 to 5), then the number of traps (8), then LED5 blinks |
| console | Tera Term, the Tang Nano's COM port, 115200 baud, 8N1: one line per trap |

### Zicsr: six new instructions

A CSR (control and status register) has a 12-bit address of its own, apart from memory. Six instructions reach them. Each reads the old value into `rd` and changes the CSR in the same instruction:

| Instruction | The CSR becomes | In C (GCC's `asm`) |
|---|---|---|
| `csrrw rd, csr, rs1` | rs1 | `csrw mtvec, t0` (rd = x0) |
| `csrrs rd, csr, rs1` | old \| rs1: set bits | `csrr t0, mcause` (rs1 = x0: only read) |
| `csrrc rd, csr, rs1` | old & ~rs1: clear bits | `csrc mstatus, t0` |
| `csrrwi`, `csrrsi`, `csrrci` | the same, with a 5-bit constant | `csrsi mstatus, 8` |

A CSR the core does not have is an illegal instruction. So is a write to a read-only one: those with address bits 11:10 = 3, such as `mhartid` (0xF14). `misa` takes writes and ignores them, as RISC-V allows.

### Taking a trap

<div align="center">
  <img alt="A trap, step by step: main() does li a7, 1; li a0, 'h'; ecall. The hardware, in EXECUTE: mepc = the ecall's address, mcause = 11, mtval = 0, MPIE = MIE, MIE = 0, no register or memory written; TRAP: fetch from mtvec. start.S's trap_entry: 128 bytes on the stack, save x1, x3 to x31; call trap_handler(frame) in C, which reads mcause: an ecall with a7 = 1 is our system call, print a0; anything else, print its name, mepc and mtval; then always mepc += 4. Restore x1, x3 to x31; mret goes to mepc, the instruction after the ecall" width="100%" src="0.doc/lab13-trap.png">
</div>

The hardware does very little: it writes four CSRs and jumps. The software does the rest:

1. `trap_entry` makes a 128-byte frame on the stack and saves every register but `x0` and `sp`. The handler is C, and GCC may use any of them. The interrupted code must find them as it left them.
2. `trap_handler(frame)` reads `mcause`. For our one system call (`ecall` with `a7` = 1) it prints the character in `a0`, which it reads from the frame. Anything else, it prints its name, `mepc` and `mtval`.
3. It adds 4 to `mepc`. `mepc` points at the instruction that trapped: going back there would trap again, for ever.
4. `trap_entry` restores the registers; `mret` jumps to `mepc`.

### Why the TRAP state

Whether a jump traps is known only when the adder has the target, late in EXECUTE. Choosing the memory's next address from that too (`mtvec` or the target) made the path too long for 54 MHz: Fmax was 52.8 MHz. So a trap takes one more clock, TRAP, which only fetches from `mtvec`. The cost is one clock per trap; the gain is that the rest of the CPU keeps its speed.

### What does not trap here

- **A misaligned load or store.** Lab 8 does these in hardware, and RISC-V allows that. riscv-tests' `ma_data` and the rv32mi `*-misaligned` tests accept both ways.
- **`wfi`** is a NOP: there are no interrupts to wait for yet ([lab 14](../LAB_14---Interrupts/README.md)).
- **`csrr cycle`** traps: there are no counters (Zicntr) on this CPU. The program shows it.

## The real-life concept

- **Exceptions vs interrupts:** an exception (trap) comes from the instruction itself, so it happens at a known place, `mepc`. An interrupt comes from outside, at any moment (lab 14).
- **Precise traps:** the trapping instruction writes nothing, and every instruction before it is done. That is what lets the handler fix things and go back.
- **System calls:** the one safe door from a program into the OS.
- **Saving context:** the handler must leave every register as it found it.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl/), and [Verilator](https://verilator.org) 5 for the lint and the backup; a RISC-V GCC for the riscv-tests):

```sh
bash 2.sim/run-sim.sh                     # the program, then the riscv-tests; output in 2.sim/output
SIMS=verilator bash 2.sim/run-sim.sh      # the backup: the same in Verilator
PARTS=fw bash 2.sim/run-sim.sh            # only the program
TESTS="rv32mi/csr rv32mi/scall" PARTS=tests bash 2.sim/run-sim.sh   # some tests
WAVES=1 PARTS=fw bash 2.sim/run-sim.sh    # also 2.sim/tb_cpu123_lab13.fst, for 2.sim/tb_cpu123_lab13.wavecrux
PICS=1 PARTS=fw bash 2.sim/run-sim.sh     # also draw 0.doc/lab13-wave.png
bash 1.gowin/sw/build.sh                  # rebuild 1.gowin/src/prog_pkg.sv after a change to the program
```

The bench, [`tb_cpu123_lab13.sv`](2.sim/tb_cpu123_lab13.sv), checks every instruction against [`rv32i_ref_pkg`](../0.common/rv32i_ref_pkg.sv) with machine mode on. A trap must be one the reference takes too, with the same `mcause`, `mepc` and `mtval`. The bench also reads the UART line and compares every character with the text the program must print, made from the traps the reference took.

<div align="center">
  <img alt="Timing diagram from the bench around the first trap: the all-zero word, an illegal instruction, in EXECUTE; trap goes high; the TRAP state fetches from mtvec; mepc, mcause and mtval take their values; then the handler's first instructions" width="100%" src="0.doc/lab13-wave.png">
</div>

**WaveCrux:** open `2.sim/tb_cpu123_lab13.wavecrux` (*File > Open*) after a `WAVES=1` run; its RISC-V decoder lists the instructions.

The console (Tera Term), as the bench reads it:

```
CPU123 lab 13: traps
trap: illegal instruction, mepc 0x000003b4, mtval 0x00000000
trap: illegal instruction, mepc 0x000003c0, mtval 0xc0002073
hi
trap: ebreak, mepc 0x000003f4, mtval 0x000003f4
trap: misaligned jump, mepc 0x00000408, mtval 0x0000040e
traps: 0x00000008
end
```

Board (Gowin EDA 1.9.12, on a Windows path):

```sh
cd 1.gowin
gw_sh run-gowin.tcl                                      # -> impl/pnr/cpu123_lab13.fs
openFPGALoader -b tangnano20k impl/pnr/cpu123_lab13.fs   # or the Gowin Programmer
```

Open tools, in WSL: `bash 3.apicula/run-apicula.sh` builds the same project with Yosys, nextpnr and Apicula, into `3.apicula/build/cpu123_lab13.fs`.

### Which riscv-tests

The 39 `rv32ui` tests of [lab 10](../LAB_10---Verification/README.md), and 12 of the 16 `rv32mi` tests, which check CSRs and traps:

| Test | Run? |
|---|---|
| `csr`, `mcsr`, `illegal`, `scall`, `sbreak`, `shamt`, `ma_fetch`, `ma_addr`, `lw-`, `lh-`, `sw-`, `sh-misaligned` | yes, all pass |
| `breakpoint` | no: needs the debug trigger CSRs (Sdtrig) |
| `zicntr` | no: needs the counters (`cycle`, `time`, `instret`) |
| `instret_overflow` | no: needs `minstret` |
| `pmpaddr` | no: needs physical memory protection (PMP) |

They run with our own `riscv_test.h` in [`2.sim/riscv-tests`](2.sim/riscv-tests): it sets `mtvec`, and a trap the test did not expect fails it.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.41.0, xPack riscv-none-elf-gcc 15.2.0, Gowin EDA 1.9.12.04:

| Check | Result |
|---|---|
| Verilator lint of `cpu123_lab13` | clean |
| `tb_cpu123_lab13`, JanusHDL `--strict --xprop merge` and Verilator: 5976 instructions, 8 traps, 283 console characters | ✅ |
| riscv-tests: 39 `rv32ui` + 12 `rv32mi`, in step with the reference | 51 of 51 PASS |
| mutation: `mepc` one instruction off; `ecall`'s cause given as `ebreak`'s | both caught by the bench |
| Gowin, timing | met: 54 MHz, Fmax 54.2 MHz |
| Gowin, resources | 1973 logic (1808 LUT, 165 ALU), 435 registers, 6 BSRAM, 1 PLL |

Lab 9's chip had 1410 logic and 254 registers: the CSRs, the trap logic and the UART cost about 560 LUTs and 180 registers.

**Status:** simulated; board test pending.

## Try it yourself

1. Add a sixth trap: `csrw mhartid, t0` (a read-only CSR). Which cause does it give, and what is `mtval`?
2. Make `ecall` with `a7` = 2 a second system call that turns an LED on. What must the handler read from the frame?
3. Remove the `mepc += 4` from the handler. What does the console show, and why does it never end?
4. **Bold:** handle a misaligned jump differently: go on at the target rounded down to a multiple of 4. Where do you find the target?

## Go further

- [Trap (computing)](https://en.wikipedia.org/wiki/Trap_(computing)): traps, exceptions and system calls.
- [The RISC-V privileged specification](https://github.com/riscv/riscv-isa-manual): machine mode, its CSRs and traps, chapter by chapter.

[Next: CPU123 lab 14: interrupts >](../LAB_14---Interrupts/README.md)<!-- nav -->

-----------
#### End-of-Document
