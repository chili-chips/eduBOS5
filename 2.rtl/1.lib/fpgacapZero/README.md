<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

# fpgacapZero (fCAPZ) RTL, vendored

The logic analyzer (ELA) and virtual I/O (EIO) of [fpgacapZero](https://github.com/lcapossio/fpgacapZero) for Gowin, Apache-2.0 ([`LICENSES/Apache-2.0.txt`](../../../LICENSES/Apache-2.0.txt)).

- **Version:** `main` at commit `f7ad9bf` (2026-12-09), after v0.5.2, as in openPCIE; its RTL still reports 0.5.2. Since v0.5.1 the Gowin wrapper, TAP and register interface are unchanged; the shared core has a smaller sequencer and comparators, a busy bit (`STATUS[4]`) while an arm or reset crosses to the sample clock, and a probe-layout ID at `0x00F0` (0 here: unstamped).
- **Host tools:** from the same commit, `pip install "fpgacapzero @ git+https://github.com/lcapossio/fpgacapZero@f7ad9bf"`.
- **Files:** what `fcapz_ela_gowin` with `EIO_EN=1` needs, as fCAPZ's GW1NR-9 example (`examples/brs_100_gw1nr9`) builds it: from `rtl/` (`jtag_tap_gowin.v` from `rtl/jtag_tap/`), and `fcapz_build_id.vh`, which `fcapz_ela.v` includes. Unmodified. Not `gowin/gw_jtag.v`: Gowin EDA has `GW_JTAG`, the lint has its stub (`gen_gowin_bb.py`), the bench a model (`5.sim/0.models/gw_jtag.sv`).
- **Used by:** `eduSOC_top` with `FCAPZ=1` (`make -C 6.build hw_all FCAPZ=1`): [lab 5](../../../1.labs/05.debug-bringup/README.md). File list: `fcapz_rtl` in [`sources.sh`](../../../6.build/hw_build.lint/sources.sh).
- **Lint:** linted with eduSOC (`eduSOC_top@FCAPZ=1`), not formatted; its findings are waived by file and signal in [`run-lint-waivers.txt`](../../../6.build/hw_build.lint/run-lint-waivers.txt).
- **Update:** copy the same files from a newer tag or commit, then run the lint, `make -C 5.sim soc-fcapz` and the Gowin build with `FCAPZ=1`, and capture once on the board.

-----------
#### End-of-Document
