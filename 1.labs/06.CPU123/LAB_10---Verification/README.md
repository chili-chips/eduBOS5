[< Prev: CPU123 lab 9: a smaller core, and C on it](../LAB_09---SizeOptimization&Compiling/README.md) · [Back to **eduBOS5**](../../../README.md) · [Next: CPU123 lab 11: the ISS >](../LAB_11---ISS/README.md)<!-- nav -->

# CPU123 lab 10: verification with riscv-tests

Your CPU ran a program and the LEDs blinked right. Does it run every program right? Our own tests only check what we thought of. The RISC-V community keeps a test suite for exactly this: one small program per instruction, each checking its corner cases. Here they run on lab 9's CPU.

**What you'll build:** no new hardware. A test environment that runs the official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) for RV32I on lab 9's chip, every instruction in step with a reference model, so a test fails on the first wrong result, even one the test itself would not notice.

<div align="center">
  <img alt="Lab 10's flow: the 39 tests (2.sw/riscv-tests/NAME.S, each including ../rv64ui/NAME.S: add, addi, ... lw, sb, ..., simple, ma_data; fence_i not run: no Zifencei) and our riscv_test.h (start at address 0, TESTNUM is gp, pass writes 1 to TOHOST, fail writes TESTNUM x 2 + 1, TOHOST = 0x8000_0008) go through gcc with 2.sw/linker.ld, objcopy and od into NAME.hex, one a test. The bench tb_cpu123_lab10, for each test: S1 pressed, the image into the chip's memory and into the RV32I reference, S1 let go; chip and reference in step on every instruction's pc, word, rd and next pc, and every store's bytes, until a word to TOHOST: 1 is a pass; no word in 20,000 instructions: the test hung. Result: 39 of 39 pass" width="100%" src="0.doc/lab10-flow.png">
</div>

**Where it lives:** every RISC-V core, open or commercial, runs riscv-tests or its bigger relatives (the RISC-V Architectural Tests, random instruction generators, formal checks) before anyone trusts it. Chip makers spend more effort on verification than on design.

## How it works

| File | Its job |
|---|---|
| [`2.sw/rv64ui/`](2.sw/rv64ui) | the tests, as riscv-tests has them (`rv64ui`: they serve RV32 too) |
| [`2.sw/riscv-tests/NAME.S`](2.sw/riscv-tests) | one per test: our `riscv_test.h`, RV32, then `../rv64ui/NAME.S` |
| [`riscv_test.h`](2.sw/riscv-tests/riscv_test.h) | the test environment: where the test starts, how it says pass or fail |
| [`test_macros.h`](2.sw/riscv-tests/test_macros.h) | riscv-tests' macros: `TEST_RR_OP`, `TEST_LD_OP`, ... |
| [`linker.ld`](2.sw/linker.ld) | the test at address 0, in the 8 KB memory |
| [`3.sim/run-sim.sh`](3.sim/run-sim.sh) | builds every test, then runs the bench |
| [`tb_cpu123_lab10.sv`](3.sim/tb_cpu123_lab10.sv) | lab 9's chip and [`rv32i_ref_pkg`](../0.common/rv32i_ref_pkg.sv), each test in turn |

### A test checks itself

Each test is a list of cases: load values, run the instruction, compare with the right answer, branch to `fail` if different. `TESTNUM` (register `gp`) holds the case's number. The environment, `riscv_test.h`, decides what pass and fail mean. riscv-tests' own environment needs CSRs and traps; this CPU has none, so ours is simpler:

| Event | What the test does |
|---|---|
| start | at address 0, where the CPU starts after reset |
| pass | writes 1 to TOHOST (0x8000_0008, lab 9's I/O region), then waits in a loop |
| fail | writes `TESTNUM * 2 + 1` to TOHOST: the case that failed |

### The reference checks the tests

A test only checks what it compares. A CPU that writes a wrong value to a register the test never reads, or jumps to the right place for the wrong reason, can still pass. So the bench runs [`rv32i_ref_pkg`](../0.common/rv32i_ref_pkg.sv) in step: every instruction's PC, word, register write and next PC, and the bytes of every store, must match. A mismatch fails at once, at the instruction that went wrong.

Does the bench catch a real bug? A copy of lab 9 with a wrong unsigned compare (SLTU), run through it: `bgeu`, `bltu`, `sltiu` and `sltu` fail, the other 35 pass. Exactly the four that use it.

### Which tests

All 39 of `rv32ui` but `fence_i`: `FENCE.I` is in the Zifencei extension, not in RV32I, and this CPU does not have it (it has one memory, and FENCE is a NOP). `ma_data` checks misaligned loads and stores. RISC-V allows a CPU to trap on those instead; lab 8 built them in hardware, so here it runs and passes. The old lab's notes said it failed, and that this was no worry for C, as the compiler keeps data aligned. True for normal C, but not for packed structures or byte buffers cast to words.

## The real-life concept

- **Self-checking tests**: each test knows its answers; a pass is one word.
- **Reference models and lockstep**: the CPU against a golden model, every instruction (Spike, Sail, and here `rv32i_ref_pkg`).
- **Mutation testing**: break the design on purpose to see that the tests notice.
- **Coverage, not count**: 39 tests mean little unless every instruction and corner case is reached.

## Run it

Simulation (WSL; [JanusHDL](https://que.no/janushdl) or [Verilator](https://verilator.org) 5; a RISC-V GCC: xPack `riscv-none-elf-gcc` or Ubuntu's `gcc-riscv64-unknown-elf`):

```sh
bash 3.sim/run-sim.sh                     # build all 39, run them; output in 3.sim/output
SIMS=verilator bash 3.sim/run-sim.sh      # the backup: the same in Verilator
TESTS="add lw ma_data" bash 3.sim/run-sim.sh   # only these
CROSS=riscv64-unknown-elf- bash 3.sim/run-sim.sh  # Ubuntu's GCC
WAVES=1 TESTS=ma_data bash 3.sim/run-sim.sh    # also 3.sim/tb_cpu123_lab10.fst, for 3.sim/tb_cpu123_lab10.wavecrux
```

A wrong instruction prints an `ERROR` line with the test's name and the instruction; a test that fails prints the case it reports. The end lists the failed tests, then `ALL PASS` or `FAILED`; the exit code is 0 only when all pass.

The chip is lab 9's, as it is. To test your own CPU, point `run-sim.sh`'s RTL list at it: the tests and the bench stay the same.

## Results

WSL2 Ubuntu 26.04, Verilator 5.055, JanusHDL 0.38.0, xPack riscv-none-elf-gcc 15.2.0, 2026-12-12 (the benches: 2026-12-15):

<img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Check | Result |
|---|---|
| 39 riscv-tests (rv32ui, no fence_i) on lab 9's chip, JanusHDL `--strict --xprop merge` and Verilator: 10799 instructions, each in step with the reference | 39 of 39 PASS |
| `ma_data`: misaligned loads and stores | ✅ |
| a wrong SLTU, on purpose | <img src="../../../0.doc/images/caught.svg" height="16" alt="caught"> bgeu, bltu, sltiu, sltu |

**Status:** simulated. No board build: the tests run in the bench.

## Try it yourself

1. Break one instruction in a copy of lab 9's core (make SRA shift in 0s). Which tests fail, and which case does the bench name?
2. Read `rv64ui/sw.S` and its macros in `test_macros.h`: what does one `TEST_ST_OP` check?
3. Write a test of your own, `my.S`, with two `TEST_RR_OP` cases, and add it to the run.
4. **Bold:** run the tests on lab 8's CPU (its `cpu123_core.sv` and `cpu123_mem.sv` with lab 9's top). What is missing, and how would you add it?

## Go further

- [riscv-tests](https://github.com/riscv-software-src/riscv-tests): the suite, and its environments.
- [RISC-V Architectural Tests (riscv-arch-test)](https://github.com/riscv/riscv-arch-test): the tests that certify a core.
- [Spike](https://github.com/riscv-software-src/riscv-isa-sim): the RISC-V reference simulator.

[Next: CPU123 lab 11: the ISS >](../LAB_11---ISS/README.md)<!-- nav -->

-----------
#### End-of-Document
