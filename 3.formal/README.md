[Back to **README**](../README.md)

# 3.formal: eduBOS5 proven, not only simulated

Two proofs. The first proves the 3-stage core's multicycle paths really have 2 clocks. The second, riscv-formal, checks every instruction against the ISA. A simulation tries the cases you thought of; a proof covers every case, within its bound.

<img src="../0.doc/images/caught.svg" height="16" alt="caught"> caught: a known bug (planted, or an older version) made the bench fail, as it must.

| Proof | 2-stage | 3-stage | 3-stage, `RF_SYNC_READ` | RV32IM (`MUL=1`) |
|---|---|---|---|---|
| Multicycle paths (`run-mcp-formal.sh`) | <img src="../0.doc/images/caught.svg" height="16" alt="caught"> fails | ✅ proven | ✅ proven | ✅ proven |
| riscv-formal, `LEGAL=1`, bound 16 | ✅ 44 of 44 | ✅ 44 of 44 | ✅ 44 of 44 | ✅ 52 of 52 |
| riscv-formal, the 8 M `insn` checks, `MUL=1 DEPTH=44` | ✅ 8 of 8 | ✅ 8 of 8 | | |

Checked 2026-12-05, WSL2 Ubuntu 26.04, OSS CAD Suite 2026-12-09. CI runs the multicycle proof (and the 2-stage that must fail it) and riscv-formal per configuration: [`formal.yml`](../.github/workflows/formal.yml).

## Files

| File | What |
|---|---|
| [`run-mcp-formal.sh`](run-mcp-formal.sh) | the multicycle proof: k-induction in Yosys (`sat -tempinduct`); `RF_SYNC=1`, `MUL=1` for the other configurations |
| [`edubos5_mcp_formal.sv`](edubos5_mcp_formal.sv), [`edubos5_mcp_miter.sv`](edubos5_mcp_miter.sv) | its properties and miter |
| [`run-riscv-formal.sh`](run-riscv-formal.sh) | riscv-formal on one configuration |
| [`rvfi_wrapper.sv`](rvfi_wrapper.sv) | free IMEM and DMEM around the core, connected as a SoC does |
| [`checks.cfg`](checks.cfg) | RV32I, bound 16 clocks (about 7 instructions), ABC `bmc3`; Z3 replays a failure into a VCD |

## Multicycle proof

The 3-stage core gives the paths from the instruction port and the register file 2 clocks, and the timing constraints relax them to match. This proves the RTL really does: no value on those paths is used before its second clock.

```sh
bash 3.formal/run-mcp-formal.sh source 1    # 3-stage, seconds
bash 3.formal/run-mcp-formal.sh source 0    # 2-stage: must fail
```

About 30 s a configuration. In depth: [3-stage multicycle paths](../2.rtl/2.eduBOS5/README.md#3-stage-multicycle-paths), and the proof built step by step in [Getting started with formal proving](../2.rtl/2.eduBOS5/README.md#getting-started-with-formal-proving-a-worked-example).

## riscv-formal

[riscv-formal](https://github.com/YosysHQ/riscv-formal) checks the core through its RVFI outputs: each instruction, with any operands and any history, must retire as the ISA says. Other checks span instructions: registers, the PC chain, order, causality.

```sh
RISCV_FORMAL=<riscv-formal clone> LEGAL=1 bash 3.formal/run-riscv-formal.sh 0         # 2-stage
RISCV_FORMAL=<riscv-formal clone> LEGAL=1 bash 3.formal/run-riscv-formal.sh 1         # 3-stage
RISCV_FORMAL=<riscv-formal clone> MUL=1 LEGAL=1 bash 3.formal/run-riscv-formal.sh 1   # RV32IM
```

`LEGAL=1` assumes the code GCC emits: legal store encodings, natural alignment. Without it some checks fail, as expected: eduBOS5 has no trap for a misaligned access. All options (`ALIGNED`, `EXTRA`, `DEPTH`, `MODE=cover`, `HALT`, ...), every result and why each failure is expected: [riscv-formal: every instruction against the ISA](../2.rtl/2.eduBOS5/README.md#riscv-formal-every-instruction-against-the-isa).

## All results

Every check of the repository, formal and the rest.

WSL2 Ubuntu 26.04, 2026-12-05 (eduSOC: 2026-12-06):

| Check | |
|---|---|
| core benches: halt (12 configurations), muldiv, power-up; 3 simulators | ✅ |
| eduSOC bench: `main` and 9 examples, 4 builds; RTC bench | ✅ |
| formal: riscv-formal and the multicycle proof (above) | ✅ |
| lint, format, LintCrux, LEQ: every configuration and lab top | ✅ 0 findings |
| eduSOC on Gowin EDA 1.9.12.04: 108 MHz ([`6.build`](../6.build/README.md#bitstream)) | ✅ timing met |

## Learn it

New to formal? [Getting started with formal proving: a worked example](../2.rtl/2.eduBOS5/README.md#getting-started-with-formal-proving-a-worked-example) proves one property of eduBOS5 from scratch, with the counterexamples a tool gives back and the open-source tools that run it.
