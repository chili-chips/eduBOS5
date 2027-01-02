# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# The checks of make qa: qa-kit's tier runner (qa-kit/tier/qa.py) runs them in
# order, one verdict at the end.
#   make qa              python3 qa-kit/tier/qa.py fast
#   make qa QA=full      fast, then RTL lint (chip and simulation view)
#   make doctor          the tools of these checks against qa-kit/ci/pins.env
# fast: minutes, no simulation. The firmware lite QA is report only, as in
# fw-lite.yml (FW_GATE_STEPS: none): it passes once it ran to its end, the findings
# in the reason.

import shlex

import qa
from qa import Check

LINT = "bash 6.build/hw_build.lint/run-lint.sh"
LINT_TOOLS = ("verilator", "yosys", "yosys-config", "slang", "verible-verilog-lint")
CHIP = ("tags", "verilator", "yosys", "reset", "init", "ram", "iob", "strobe", "checkrtl", "slang")
SIM = ("tags", "verilator", "yosys", "slang")


def checks(tier, out):
    q = shlex.quote(str(out))
    fast = [
        Check("check-list", "python3 qa-kit/tier/qa.py list", ("python3",),
              (r"^list: 0 problem",), (r"^problem: ",), timeout=120),
        Check("hygiene", "bash qa-kit/hygiene/run-hygiene.sh", ("git", "reuse"), timeout=600, **qa.HYGIENE),
        Check("pins", "bash qa-kit/ci/check-pins.sh", (), timeout=120, **qa.PINS),
        Check("format", "bash 6.build/hw_build.lint/run-format.sh --check",
              ("verible-verilog-format", "verible-verilog-syntax", "verible-verilog-lint"), timeout=900, **qa.FORMAT),
        Check("fw-lite", f"FW_GATE_STEPS=none OUT={q}/fw-lite bash 6.build/sw_build/run-fw-qa.sh lite",
              ("riscv-none-elf-gcc", "cppcheck", "clang-tidy", "clang-format"), own=qa.fw("lite"), timeout=1800),
    ]
    if tier == "fast":
        return fast
    return fast + [
        # the phases of lint.yml; checkrtl needs its plugin (CHECKRTL=<checkrtl.so>, or Yosys' plugins folder)
        Check("lint-chip", f"LINT_WORK={q}/lint-chip.work {LINT} {' '.join(CHIP)}", LINT_TOOLS, own=qa.lint(*CHIP),
              probe='[ -n "${CHECKRTL:-}" ] || test -f "$(yosys-config --datdir)/plugins/checkrtl.so"',
              probe_reason="checkrtl plugin not installed (CHECKRTL=<checkrtl.so>)", timeout=3600),
        Check("lint-sim", f"VIEW=sim LINT_WORK={q}/lint-sim.work {LINT} {' '.join(SIM)}", LINT_TOOLS,
              own=qa.lint(*SIM), timeout=3600),
    ]
