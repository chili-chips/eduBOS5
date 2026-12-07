<!--
SPDX-FileCopyrightText: 2026 Chili.CHIPS

SPDX-License-Identifier: BSD-3-Clause
-->

# fpgacapZero (fCAPZ) RTL, vendored

The logic analyzer (ELA) and virtual I/O (EIO) of [fpgacapZero](https://github.com/lcapossio/fpgacapZero) for Gowin, Apache-2.0 ([`LICENSES/Apache-2.0.txt`](../../../LICENSES/Apache-2.0.txt)).

- **Version:** v0.5.1, commit `3e91813` (2026-11-02), as in openPCIE. v0.5.2 (2026-11-24) changes none of the Gowin files here; its fixes are in the shared core (the `both` trigger mode, a busy bit for arm and reset) and its new Gowin parts are the core-manager hub and the AXI monitor.
- **Files:** what `fcapz_ela_gowin` with `EIO_EN=1` needs, as fCAPZ's GW1NR-9 example (`examples/brs_100_gw1nr9`) builds it: from `rtl/` (`jtag_tap_gowin.v` from `rtl/jtag_tap/`). Unmodified. Not `gowin/gw_jtag.v`: Gowin EDA has `GW_JTAG`, the lint has its stub (`gen_gowin_bb.py`), the bench a model (`4.sim/0.models/gw_jtag.sv`).
- **Used by:** `eduSOC_top` with `FCAPZ=1` (`make -C 5.build hw_all FCAPZ=1`): [lab 5](../../../1.labs/05.debug-bringup/README.md). File list: `fcapz_rtl` in [`sources.sh`](../../../5.build/hw_build.lint/sources.sh).
- **Lint:** linted with eduSOC (`eduSOC_top@FCAPZ=1`), not formatted; its findings are waived by file and signal in [`run-lint-waivers.txt`](../../../5.build/hw_build.lint/run-lint-waivers.txt).
- **Update:** copy the same files from a newer tag, then run the lint, `make -C 4.sim soc-fcapz` and the Gowin build with `FCAPZ=1`, and capture once on the board.

-----------
#### End-of-Document
