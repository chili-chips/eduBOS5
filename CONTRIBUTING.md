[Back to **README**](README.md)

# Contributing to eduBOS5

## Found something?

Open an [Issue](https://github.com/chili-chips/eduBOS5/issues). For a bug, say how to reproduce it: the bench and its `SEED`, a waveform, or a log.

## Want to change something?

1. Bigger change? Open an Issue first, so we agree on the approach.
2. Fork, branch off `main`, make the change.
3. QA:
   - **`make sanity`** in [5.sim](5.sim) passes; before the Pull Request, **`make regression`**.
   - **[run-lint](6.build/hw_build.lint/run-lint.sh)** shows no findings. Fix them at the root; waive only as the last resort, following [run-lint-waivers.txt](6.build/hw_build.lint/run-lint-waivers.txt).
   - **[run-format --check](6.build/hw_build.lint/run-format.sh)** passes. Format only through this script.
   - After a Gowin build: **[check-gowin-ram](6.build/hw_build.lint/check-gowin-ram.py)** shows no findings: Gowin puts each memory where Yosys does.
   - A mere cleanup: **[run-leq](6.build/hw_build.lint/run-leq.sh)** proves there is no functional change.
4. Open a Pull Request against `main`.
5. The maintainer ([@chili-chips](https://github.com/chili-chips), the code owner in [CODEOWNERS](.github/CODEOWNERS)) reviews it. Nothing merges without that approval.

## RTL coding rules

IEEE 1800-2009 SystemVerilog, the same rules as [openPCIE](https://github.com/chili-chips/openPCIE/blob/main/2.rtl/README.md#rtl-coding-rules) and [wireguard-fpga](https://github.com/chili-chips/wireguard-fpga/blob/main/1.hw/README.md#rtl-coding-rules). The lint and format scripts check most of them.

- **No `` `timescale ``, `timeunit` or `timeprecision`:** the simulator command line gives the timescale (`run-lint.sh`, tags phase). RTL has no `#` delays.
- **Declare and size once:** widths, constants and types live in a `_pkg` (`edubos5_pkg.sv`, `soc_pkg.sv`). Every parameter has a type (`int`, `bit`, `logic [N:0]`).
- **Packages:** `import p::*;` in the module header, right after its name; wildcard only; no `p::` prefix on a use; no import at file level (`run-format.sh --check`).
- **Bitwise, not logical, outside conditions:** `&`, `|`, `~` on 1-bit operands in `assign` and assignments; `&&`, `||`, `!` only in `if`/`while`/`case` conditions and assertions. A vector under `!` is `~|v` (`run-format.sh --check`).
- **No macros for code:** a `` `define`` with arguments or a body over several lines is code: write a function, loop or struct. Flags, include guards and value macros are fine. eduBOS5 keeps its proof macros (`EDUBOS5_MCP_*`).
- **Parameters, not macros:** a feature or a test knob is a parameter with the hardware default, set by the bench (`-G`). Only a few macros select a view: `SYNTHESIS`, `RISCV_FORMAL` (RVFI outputs; riscv-formal adds its own `RISCV_FORMAL_ALTOPS`), `EDUBOS5_MCP_CHECK` and `EDUBOS5_MCP_FORMAL` (assertions).
- **No synthesis directives:** no `(* ... *)` attributes or tool pragmas to steer mapping. Write RTL the tools infer from (the RAM templates, the DSP register stages); a vendor primitive only where inference cannot reach it (`DSP48E1` under `USE_DSP48E1`).
- **Case:** signals and ports lower case; parameters, localparams, enum values and macros UPPER case. Vendor primitive pins keep vendor names.
- **Procedural blocks:** `always_ff` for flops, `always_comb` for logic, never plain `always`, except in a RAM: one plain `always` per port when two processes write the memory (two ports, or an `initial` with the contents), as IEEE 1800 allows only one `always_ff` to write a variable (`soc_ram.sv`, `imem.sv`, `edubos5_rf.sv`). Every `case` is `unique`, `unique0` or `priority`; a `unique` or `priority` case keeps a `default`, also when its items cover every value. No latches: every variable an `always_comb` assigns gets a default at its top.
- **`logic`, not `wire`:** every signal and port is `logic`, every port typed; a tri-state pin (`inout`) is a `wire`. Declare a signal before its first use.
- **Resets:** every control flop and flag has a reset; data and address flops need none (`run-lint.sh`, reset phase).
- **No initial values:** not on a signal (`logic x = 0`), not on an output port (`output logic q = 0`), not from an `initial` block. A start value comes from the reset. Gowin drops an output port's initial value (EX2478). Memory and ROM contents are fine (`run-lint.sh`, init phase).
- **Ticks, strobes and clock enables are flops:** compare one count early and register it (`tick <= (cnt == N-2)`), never `assign tick = (cnt == N-1)`: same timing, one flop. A compare in its place adds itself to every path the tick enables, and a shared tick fans out wide; a flop is also glitch-free. Logic at the point of use is fine (`if (tick & run)`); a named product (`tick_run = tick & run`) is a tick again. Told by name: `tick`, `*_tick`, `strobe*`, `*_stb`, `*_ce`, `cen`, `clk_en`, `clken`; counters (`tick_cnt`) are not ticks (`run-lint.sh`, strobe phase, report only for now).
- **Memories by depth:** LUT RAM up to 64 words on Gowin and Efinix (LUT4), 256 on AMD (LUT6); deeper goes to block RAM. Width never decides: LUT RAM takes odd and very wide words. GateMate has no LUT RAM. Every tool maps a memory the same way (`run-lint.sh`, ram phase; `check-gowin-ram.py`).
- **`initial` blocks:** not in RTL, except a RAM's contents (the program, or the register file cleared so that x0 reads 0).
- **Variants in one file:** a parameter selects the variant, in named `generate` branches (`if (P) begin : g_x`). Never a copy of the module.
- **Open outputs:** `.PIN (  /*LINT:OK*/),  // why`. Never on an input; tie unused inputs off. Unused bits of a bus output go to `NC_` signals.
- **Assertions:** only under an `` `ifdef``; the RTL is never changed for them.
- **Lint:** fix findings at the root; waive only a false positive, with its reason, in [`run-lint-waivers.txt`](6.build/hw_build.lint/run-lint-waivers.txt).
- **`.ORIG.` in a file name:** a lightly changed third-party copy, waived by name in the lint until replaced.
- **Formatting:** only through [`run-format.sh`](6.build/hw_build.lint/run-format.sh), never Verible directly: `begin`/`end` on every body, Verible with all alignments, LF, at most 100 columns. Run it last, before a commit.
- **Clean diffs:** prove a cleanup with [`run-leq.sh`](6.build/hw_build.lint/run-leq.sh).

Verible's rules, one by one: [`rules.md`](6.build/hw_build.lint/rules.md).

## License

BSD-3-Clause ([REUSE.toml](REUSE.toml)). Your contribution takes the license of the files it goes into. A new file needs an SPDX header; `reuse lint` must pass.

## GenAI

Allowed, if:

- you understand and take responsibility for every line,
- no third-party copyrighted content gets in,
- you say in the Pull Request which tool and model you used, and for what.

Purely AI-generated work is not accepted.

-----------
#### End-of-Document
