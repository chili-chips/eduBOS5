# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22: the MAC page's map from 2.rtl/1.lib/nn/mac_pkg.sv, as -D
# defines for the SystemRDL of steps 3 and 7 (make-csr.sh sources it). So
# the RTL's map and the firmware's header have one source: mac_pkg.sv.
#   MAP_DEFS  W_WORDS P_WORDS X_WORDS R_WORDS: the windows' words
#             W_AT P_AT X_AT R_AT: their byte offsets in the page
#   MAP_R_AT  R's offset, for step 7's pick above it

PKG="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../../../../2.rtl/1.lib/nn/mac_pkg.sv"

pkg_int() {  # localparam int NAME = N;
  local v
  v=$(sed -n "s/^ *localparam int $1 *= *\([0-9]*\);.*/\1/p" "$PKG")
  [ -n "$v" ] || { echo "mac-map.sh: $1 not in $PKG" >&2; exit 1; }
  echo "$v"
}
pkg_win() {  # WIN_NAME = 3'dN: bits 18:16 of the address
  local v
  v=$(sed -n "s/^ *WIN_$1 *= *3'd\([0-9]\).*/\1/p" "$PKG")
  [ -n "$v" ] || { echo "mac-map.sh: WIN_$1 not in $PKG" >&2; exit 1; }
  printf '0x%x' $((v << 16))
}

MAP_R_AT=$(pkg_win R)
MAP_DEFS=(-D W_WORDS=$(($(pkg_int W_BYTES) / 4)) -D P_WORDS=$((2 * $(pkg_int ROWS_MAX)))
          -D X_WORDS=$(($(pkg_int X_BYTES) / 4)) -D R_WORDS=$(pkg_int ROWS_MAX)
          -D W_AT=$(pkg_win W) -D P_AT=$(pkg_win P) -D X_AT=$(pkg_win X) -D R_AT=$MAP_R_AT)
