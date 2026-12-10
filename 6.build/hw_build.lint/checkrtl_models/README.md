<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

# Models for checkrtl

[checkrtl](https://github.com/chipsalliance/uhdm2rtlil/tree/main/src/plugins/checkrtl) checks clock and reset domain crossings on RTL. A vendor primitive is a black box to it: a clock through one is lost, and a crossing into one is not seen. Here such a primitive gets a small plain-RTL model. The checker needs no change: it reads the model as it reads the rest of the design.

The `checkrtl` phase of [`run-lint.sh`](../run-lint.sh) puts these models in place of the black boxes, with the plugin's own pass ([`checkrtl_models`](https://github.com/chipsalliance/uhdm2rtlil/blob/main/src/plugins/checkrtl/docs/models.md)), after `read_slang` and before `hierarchy`:

```
checkrtl_models -dir checkrtl_models -one-clock-file checkrtl_models/one-clock.txt
```

It loads `<module>.sv` from `-dir` for each black box of that name, and makes a clocked shell of each block in `one-clock.txt`. Ours take precedence over the plugin's (`-dir` and `one-clock.txt` are searched first): the plugin's `ODDR` is the AMD one, whose ports Gowin's `ODDR` does not have. The models are for lint only, never for synthesis or simulation. The primitives' stubs (ports, parameters) come from the Yosys Gowin and Xilinx libraries (`gen_gowin_bb.py`, `gen_xilinx_bb.py`).

## Models

| Block | Model | What it makes visible |
|---|---|---|
| `CLKDIV` (Gowin) | [`CLKDIV.sv`](CLKDIV.sv) | the output is a divided clock, synchronous to the input (the HDMI pixel clock is a fifth of the serial clock); `RESETN` an asynchronous reset |
| `OSER10` (Gowin) | [`OSER10.sv`](OSER10.sv) | `PCLK` samples `D0`-`D9`: data from another clock; `RESET` an asynchronous reset: logic on it |
| `ODDR` (Gowin), `DSP48E1` (AMD, `USE_DSP48E1`) | clocked shell, [`one-clock.txt`](one-clock.txt) | any input from another clock |

Black boxes on purpose: `rPLL` (it makes clocks; the plugin's `-clock-generators` has it), `IOBUF`, `OBUF`, `ELVDS_OBUF` (pads, no clock), `GW_JTAG` (the chip's JTAG TAP, `FCAPZ=1`; not in the Yosys Gowin library).

## With and without

2026-12-07, findings before waivers:

| | Without | With |
|---|---|---|
| HDMI labs, lab 3: the pixel clock | a clock of its own, not in the constraints (9 findings) | the serial clock divided: clean |
| `eduSOC_top`: the `OSER10` data pins | not checked; `clk_ser` clocks no flop (2 findings) | checked |
| `eduSOC_top` `FCAPZ=1`: `clk_dbg` (`clk_108` / 4) | a clock of its own: fCAPZ's crossings checked (8 findings, and 1 on the generated clock's source) | `clk_108` divided: crossings not checked, against the constraints' asynchronous groups (a waiver in `run-lint-waivers.txt` says why) |

`NO_CHECKRTL_MODELS=1 bash run-lint.sh checkrtl` runs without them.

## Add a model

- **One clock:** add a line `<module> <clock port>` to `one-clock.txt`. The plugin makes a shell from the ports of the black-box stub: a flop on every input and every output.
- **Anything else:** write `<module>.sv` with the same ports and parameters. It replaces the black box of that name; nothing to register or rebuild. It needs every parameter of the stub, even one it does not use: read_slang gives each instance all of them, and `hierarchy` rejects one the model lacks.
- Add a case to `tests/`, with the findings expected without and with the model in its header.

A good model:

- samples every pin with the clock that samples it in the real block, and only then uses it;
- adds no synchronizer the block does not have: a crossing at its pins must stay a finding;
- crosses between its own clocks only where the block does, and only between clocks it requires to be related (`OSER10`: `PCLK` is `FCLK` divided);
- leaves out everything that changes no clock and no reset, and says so in its header.

## Tests

```bash
bash run-tests.sh    # about 2 s: yosys with the checkrtl plugin
```

It runs each case of `tests/` without and with the models. "With" uses only the models of this folder (`-no-builtin`), so a model of the plugin cannot pass a test for ours. CI runs it too.
