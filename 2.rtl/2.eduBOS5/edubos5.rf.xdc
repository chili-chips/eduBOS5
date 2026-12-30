# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# eduBOS5 register file in LUT RAM, Vivado (read in synthesis). The 3-state
# core registers its register file reads (edubos5_rf.sv, REG_READ), and
# Vivado then infers block RAM, which is slower: 2 RAMB18 with a 2 ns
# clock-to-out, and 250 MHz is missed by about 1.4 ns. 32 words fit LUT RAM.
# No effect on the 2-state core (LUT RAM anyway) or with RF_SYNC_READ
# (block RAM by design: g_sync_read).
set_property RAM_STYLE distributed [get_cells -quiet -hier -filter {NAME =~ *u_rf/g_async_read.rf_reg*}]
