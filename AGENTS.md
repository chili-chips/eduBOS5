# AGENTS.md

Notes for AI coding agents (Claude Code reads them through [CLAUDE.md](CLAUDE.md)). Humans: [README.md](README.md), [CONTRIBUTING.md](CONTRIBUTING.md).

## What is here

eduBOS5, a RISC-V CPU (RV32I, optional M and Zicntr), and eduSOC around it. Layout: [README.md#file-structure](README.md#file-structure). The core in depth: [2.rtl/2.eduBOS5/README.md](2.rtl/2.eduBOS5/README.md).

## Rules

- **RTL:** follow [CONTRIBUTING.md#rtl-coding-rules](CONTRIBUTING.md#rtl-coding-rules). No synthesis directives or tool pragmas: write RTL the tools infer from. Parameters, not macros, for features and test knobs (`-G` in the benches); only `SYNTHESIS`, `RISCV_FORMAL`, `EDUBOS5_MCP_CHECK`, `EDUBOS5_MCP_FORMAL` select views.
- **Format:** only `bash 5.build/hw_build.lint/run-format.sh`. Never call `verible-verilog-format` on a repo file directly: another version or other flags rewrite the file.
- **Lint:** `bash 5.build/hw_build.lint/run-lint.sh` must show 0 findings. Fix at the root; a waiver only for a false positive, with its reason, in `run-lint-waivers.txt`.
- **Cleanups:** prove them with `run-leq.sh` (gold: a copy of `2.rtl` from before).
- **Simulation:** no `` `timescale `` in sources (the command line gives it), delays with units, no `#0`. A new bench option is a parameter.
- **Before a commit:** `make sanity` in `4.sim`; before a push, `make regression`. A small change (comment, rename, one line): lint and format only.
- **New files:** SPDX header, `2026 Chili.CHIPS`, BSD-3-Clause, in the style of the files around them; `reuse lint` must pass.
- **Paths:** never a home path or a user name in a file; use `~` or repo-relative paths.
- **eduSOC generated files:** never edit `5.build/csr_build/generated-files/` or `5.build/sw_build/imem.INIT.vh` by hand. After a change to `csr.rdl`: `make -C 5.build csr_all`; to the firmware or the memory sizes: `make -C 5.build sw_all`. Then the bench (`make soc` in `4.sim`) and the lint.
- **eduSOC file lists:** one place, `5.build/hw_build.lint/sources.sh` (`top_rtl ... eduSOC_top`): the lint, the bench and the Gowin build (`make -C 5.build filelist`) read it.

-----------
#### End-of-Document
