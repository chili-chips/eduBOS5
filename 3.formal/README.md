[Back to **README**](../README.md)

# 3.formal: eduBOS5 proven, not only simulated

riscv-formal checks every instruction against the ISA. A simulation tries the cases you thought of; a proof covers every case, within its bound.

| Proof | 2-state | 3-state | 3-state, `USE_BRAMRF` | RV32IM (`MUL=1`) |
|---|---|---|---|---|
| riscv-formal, `LEGAL=1`, bound 16 | ✅ 44 of 44 | ✅ 44 of 44 | ✅ 44 of 44 | ✅ 52 of 52 |
| riscv-formal, the 8 M `insn` checks, `MUL=1 DEPTH=44` | ✅ 8 of 8 | ✅ 8 of 8 | | |

RV32C (`RVC=1 LEGAL=1`, 3-state only): ✅ 69 of 69, the 25 compressed `insn` checks among them; with `MUL=1 COUNTERS=1` 77 of 77 ([`PLUS_RVC`](../2.rtl/2.eduBOS5/README.md#plus_rvc-compressed-instructions)).

WSL2 Ubuntu 26.04, OSS CAD Suite 2026-12-17. CI runs riscv-formal per configuration: [`formal.yml`](../.github/workflows/formal.yml), and also: any store encoding (`ALIGNED=1`), the FPGA view (`FPGA=1`), `HALT STORE_WAIT CFU COUNTERS` on both cores and with RV32C, and `EXTRA=1` (liveness, hang, the memory model).

## Files

| File | What |
|---|---|
| [`run-riscv-formal.sh`](run-riscv-formal.sh) | riscv-formal on one configuration |
| [`rvfi_wrapper.sv`](rvfi_wrapper.sv) | free IMEM and DMEM around the core, connected as a SoC does |
| [`checks.cfg`](checks.cfg) | RV32I, bound 16 clocks (about 7 instructions), ABC `bmc3`; Z3 replays a failure into a VCD |

## riscv-formal

[riscv-formal](https://github.com/YosysHQ/riscv-formal) checks the core through its RVFI outputs: each instruction, with any operands and any history, must retire as the ISA says. Other checks span instructions: registers, the PC chain, order, causality.

```sh
RISCV_FORMAL=<riscv-formal clone> LEGAL=1 bash 3.formal/run-riscv-formal.sh 0         # 2-state
RISCV_FORMAL=<riscv-formal clone> LEGAL=1 bash 3.formal/run-riscv-formal.sh 1         # 3-state
RISCV_FORMAL=<riscv-formal clone> MUL=1 LEGAL=1 bash 3.formal/run-riscv-formal.sh 1   # RV32IM
```

`LEGAL=1` assumes the code GCC emits: legal store encodings, natural alignment (with `RVC=1`: 2-byte aligned jump targets). Without it some checks fail, as expected: eduBOS5 has no trap for a misaligned access. All options (`ALIGNED`, `EXTRA`, `DEPTH`, `MODE=cover`, `HALT`, ...), every result and why each failure is expected: [riscv-formal: every instruction against the ISA](../2.rtl/2.eduBOS5/README.md#riscv-formal-every-instruction-against-the-isa).

## All results

Every check of the repository, formal and the rest.

WSL2 Ubuntu 26.04, and CI:

| Check | |
|---|---|
| core benches: halt (12 configurations), muldiv, power-up, rtos, rvc; 3 simulators | ✅ |
| eduSOC bench: `main` and 19 examples, 4 builds; `fcapz`; RTC and machine timer benches | ✅ |
| formal: riscv-formal (above) | ✅ |
| lint, format, LintCrux, LEQ: every configuration and lab top | ✅ 0 findings |
| eduSOC on Gowin EDA 1.9.12.04: 108 MHz ([`6.build`](../6.build/README.md#bitstream)) | ✅ timing met |

## Learn it

New to formal? [What formal found in eduBOS5](../2.rtl/2.eduBOS5/README.md#found-by-formal), and the [open-source formal tools](../2.rtl/2.eduBOS5/README.md#open-source-formal-tools).
