# AGENTS.md

Notes for AI coding agents (Claude Code reads them through [CLAUDE.md](CLAUDE.md)). Humans: [README.md](README.md), [CONTRIBUTING.md](CONTRIBUTING.md).

**Always read the project [README.md](README.md) too**, and the README of each lab or folder you work in, before you change anything: this file has the rules, the READMEs have the design, the current numbers and the commands.

## What is here

eduBOS5, a RISC-V CPU (RV32I, optional M, C and Zicntr), and eduSOC around it. Layout: [README.md#file-structure](README.md#file-structure). The core in depth: [2.rtl/2.eduBOS5/README.md](2.rtl/2.eduBOS5/README.md).

## Objectives

- **Teach hardware to engineering students** (3rd year of college and up): a CPU, a SoC and a game they can build, simulate and play on a Tang Nano 20K. Every lab must be correct (a bug is fixed in the lab's own design), but a lab never tracks the production CPU of our other projects.
- **Algorithm acceleration** is the thread through the labs, and our specialty: a function starts in C on eduBOS5, then moves one for one into RTL, with the CPU clocks it costs measured before and after. Keep software split into small functions named after the hardware blocks that will replace them.
- **Open tools end to end:** JanusHDL is the primary simulator (the eduSOC bench: Verilator by default, for speed), Verilator the backup, Icarus for learning and completeness; WaveCrux is the waveform viewer; Gowin EDA builds today, Apicula (Yosys, nextpnr-himbaechel) is in progress.
- **A light, engaging read:** each lab opens with a hook, says what you build and where the idea lives in the real world, and ends with challenges and links. Short sentences: engaging is not long. Planned labs stay marked "(planned)".
- **Every lab is illustrated:** each idea that can be drawn gets a picture: a block diagram, an FSM, timing and waves from the lab's own simulation, the screen or board it drives. A draw.io source next to each diagram's PNG, in the house style. A lab is not done until its README has them.

## Plan

- The labs, in order: [README.md#labs](README.md#labs). Labs 0-4, 7 and 10-14 use no CPU; 6 builds the CPU; 8 and 9 are the game (bare metal, then FreeRTOS); 10-13 the peripherals; 14-19 sound; 20 sprites; 21 the full game; 22 ML (in progress); 23 USB (planned).
- **Sound:** one format in every lab, MIDI (`.mid`). The same three sevdalinkas play in each sound lab, richer each time: a square wave in C (8), oscillators and envelopes (15), filters (16), sines (17), wave tables (18), FM (19), all together (21), ML (22). The sample rate goes from 48,214 to 24,107 Hz, for twice the CPU clocks per sample.
- **The song library** (`1.labs/22.soundmind/0.data/sevdah-melodies/`, the ML lab's training set; the four songs labs 19 and 21 play are in `4.sw/music/library/`): public-domain Bosnian sevdah only, no Serbian, Croatian or other songs; when in doubt, leave it out.
- Open work: the [issues](https://github.com/chili-chips/eduBOS5/issues).

## Workflow

- **The maintainer** (`@chili-chips`) works on `main` directly: no branch for a small change; a branch and a Pull Request only for big work that needs review, deleted once merged. Contributors fork, branch and open a Pull Request ([CONTRIBUTING.md](CONTRIBUTING.md)); the code owner reviews every one.
- **Agents commit locally and never push:** the maintainer pushes. Commit only your own files (`git status` first: other agents may work in the same tree). No footer: no Co-Authored-By line and no AI wording in commits, PRs or posts.
- **The gate** is in the Rules below. A change to data only (a song table, a text) gets a host check, not an RTL simulation of the whole game.
- **Long jobs** run in the background with a time limit; no loops that poll a log for a marker.
- **`make qa`** (WSL, repo root): the checks of [`qa-checks.py`](qa-checks.py) in one run, one verdict, by qa-kit's tier runner. The fast tier, a few minutes: the check list, hygiene, CI pins, RTL format, the firmware QA (report only, as in CI). `make qa QA=full` adds the RTL lint, chip and simulation view. Each run writes `qa-output/<tier>-<UTC>/`: a log per check and `provenance.txt`. `python3 qa-kit/tier/qa.py report <folder>` judges a saved run again: STALE once the code changed. `make doctor` checks the tools against `qa-kit/ci/pins.env`.
- **Helpers you write** for a check (a renderer, a converter) are committed as tools, built from the real source, with a usage line in a README.
- **Lab navigation:** every lab page starts with `< Prev`, `Back to` and `Next >` links and ends with a `Next >` link, in lab order (folders by number, each README, then its `LAB_*` parts). After adding, renaming or retitling a lab page, run `python3 1.labs/lab-nav.py` (WSL; `--check` reports pages out of date); never edit the `<!-- nav -->` lines by hand.

## CI

Pushes to `main` and Pull Requests run, except for `.md` or `.drawio` changes alone ([`.github/workflows`](.github/workflows)):

| Workflow | What it checks |
|---|---|
| `lint` | `run-lint.sh`: tags, Verilator, Yosys, reset, init (no initial values), RAM, IOB, strobe (ticks and clock enables from flops), checkrtl (clock and reset crossings, clocks against the SDC; its model tests first), slang; each eduBOS5 configuration, `eduSOC_top` and the lab tops; first its own self-tests (`tests/run-tests.sh`) |
| `Verible` | `run-format.sh --check`, Verible lint, `run-clang-format.sh --check` |
| `LintCrux` | LintCrux on eduBOS5 and each lab top; a new finding fails the job and goes to code scanning |
| `fw-lite` | `run-fw-qa.sh`: clang-format, cppcheck, clang-tidy, the firmware at -Os, -O1 and -O2, size; report only until its findings are cleared (`FW_GATE_STEPS: none`) |
| `hygiene` | on every push and Pull Request, docs too: qa-kit's self-test, the CI pins against `qa-kit/ci/pins.env`, reuse, line endings, local paths (NAS shares too), AI credits, keys and tokens (names to keep out: the secret `HYGIENE_DENY_RE`) |
| `sim` | on `main` and Pull Requests, not for `.md` or `.drawio` changes alone: the benches `power-up`, `muldiv`, `halt`, `rtos`, `rvc`, `rtc`, `mtimer`, `soc-ram`, `imem`, `icache`, `csr-reads`, `illegal-store`, `soc`, and the lab benches: GPIO labs 0 to 3, RTC, HDMI, fake frame buffer, wall clock, debug (fCAPZ), UART, SPI, I2C, SDRAM, storage, I2S, the synth (lab 15), the filter (lab 16), the partials (lab 17), the wave tables (lab 18, all 5 parts), the Sound Blaster (lab 19, parts 1 to 11), the sprites (lab 20), the full game (lab 21), the ML lab (22, parts 2 to 7 and 9, bonus 1 to 3; the firmware of 0a, 0b and 1 runs in `soc`), CPU123 labs 1 to 16 (17 and 18: `rvc`, `icache`), TetriSaraj (labs 8 and 9). The whole games in Verilator (labs 8, 9 and 21, 70 to 115 min each) run nightly only, the short games on every push |
| `formal` | riscv-formal on each configuration of the core ([`3.formal`](3.formal)), the FPGA view, halt with stores that wait, the CFU and the counters, liveness and hang |
| `pages` | on a push to `main` that changes it: lab 22's sevdah player on GitHub Pages |
| `Mirror to GitLab` | a one-way copy of `main` to GitLab; `Import GitLab merge requests` turns GitLab merge requests into Pull Requests (daily) and starts the checks above on them |

A red job is fixed at the root before more work goes on top. Tool versions are pinned in the workflows; a version bump goes into every workflow and the README tools table together.

## Rules

- **RTL:** follow [CONTRIBUTING.md#rtl-coding-rules](CONTRIBUTING.md#rtl-coding-rules). No synthesis directives or tool pragmas: write RTL the tools infer from. Parameters, not macros, for features and test knobs (`-G` in the benches); only `SYNTHESIS`, `RISCV_FORMAL` (with riscv-formal's own `RISCV_FORMAL_ALTOPS`), `EDUBOS5_CHECK` select views.
- **Comments:** short and plain, for humans. One idea per sentence, about 15 words at most. Group facts under a short label (`Requests:`, `Errors:`), not one long list. No asides in parentheses unless they carry a fact. Keep every number and spec reference. A comment-only change must leave the code identical: strip comments and whitespace and compare with `git show HEAD:<file>`.
  - **TODO:** rework the existing comments in `2.rtl` and the lab sources to this style, as done in openCologne-PCIE. File by file, each checked as above; then lint and format.
- **READMEs:** human-like and likeable. Short sentences, plain words, a friendly lead line per section. Cut repetition and fat: a fact lives in one README, the others link to it. Current facts and numbers only, no history (git keeps it): no dated old figures, no "was N, now M". A past result stays only as one line of why behind a choice still in force; a lab's with-and-without comparison is a lesson, not history. Keep every current measured number, result table and link; a number with no current source goes. Don't rename headings (pages link to their anchors); after an edit run `python3 1.labs/lab-nav.py --check` and check the relative links. A long lab page splits into step pages (`LAB_n---Name/`), as labs 15 and 16 do.
- **Format:** only `bash 6.build/hw_build.lint/run-format.sh`. Never call `verible-verilog-format` on a repo file directly: another version or other flags rewrite the file.
- **C format:** only `bash 6.build/sw_build/run-clang-format.sh` (clang-format 21.1.8). Never call `clang-format` on a repo file directly.
- **Resets:** a control flop gets an asynchronous reset in the house form (`always_ff @(negedge rst_n or posedge clk)`). When the `init` rule makes you remove an initial value (`= 0`) from third-party code, replace it with an asynchronous reset, never a synchronous one: a synchronous reset leaves the flop X until the first clock edge, and that X spreads under `--xprop merge` (lab 19, #43).
- **Lint:** `bash 6.build/hw_build.lint/run-lint.sh` must show 0 findings. Fix at the root; a waiver only for a false positive, with its reason, in `run-lint-waivers.txt`.
- **Cleanups:** prove them with `run-leq.sh` (gold: a copy of `2.rtl` from before).
- **Rounding: check every cut.** For each `/`, `>>`, narrowing or float-to-int, decide floor, ceiling or round, and say why in a comment. Round to nearest unless a bound needs floor or ceiling (a buffer that must fit, a count that must not fall short). Wrong cuts found so far: WS2812 bit times (floored, now rounded), WaveCrux ticks per pixel (floored, now ceiling).
- **Simulation:** no `` `timescale `` in sources (the command line gives it), delays with units, no `#0`. A new bench option is a parameter.
- **Before a commit:** `make sanity` in `5.sim`; before a push, `make qa` and `make regression`. A small change (comment, rename, one line): lint and format only.
- **New files:** SPDX header, `2026 Chili.CHIPS`, BSD-3-Clause, in the style of the files around them; `reuse lint` must pass.
- **Paths:** never a home path or a user name in a file; use `~` or repo-relative paths.
- **eduSOC generated files:** never edit `6.build/csr_build/generated-files/` or `6.build/sw_build/imem.INIT.vh` by hand. After a change to `csr.rdl`: `make -C 6.build csr_all`; to the firmware or the memory sizes: `make -C 6.build sw_all`. Then the bench (`make soc` in `5.sim`) and the lint.
- **eduSOC file lists:** one place, `6.build/hw_build.lint/sources.sh` (`top_rtl ... eduSOC_top`): the lint, the bench and the Gowin build (`make -C 6.build filelist`) read it.

-----------
#### End-of-Document
