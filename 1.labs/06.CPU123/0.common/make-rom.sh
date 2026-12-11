#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Assemble a CPU123 lab's program and write it as the lab's ROM: a case
# table, one 32-bit instruction a line, with its disassembly as a comment.
#
#   make-rom.sh LAB PROG.S ROM.sv [ADDR_W]
#
# LAB names the lab in the header ("CPU123 lab 4"); ADDR_W is the ROM's
# address width in words (default 8: 256 instructions). Needs a RISC-V GNU
# assembler: CROSS (default riscv-none-elf-, the xPack GCC; or
# riscv64-unknown-elf-, Ubuntu's gcc-riscv64-unknown-elf). -march=rv32i.
# Run it after each change to PROG.S; run-sim.sh checks that ROM.sv is
# up to date.

set -eu
[ $# -ge 3 ] || { echo "usage: make-rom.sh LAB PROG.S ROM.sv [ADDR_W]" >&2; exit 2; }
LAB=$1
SRC=$2
OUT=$3
AW=${4:-8}
CROSS=${CROSS:-riscv-none-elf-}

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

"${CROSS}as" -march=rv32i -mabi=ilp32 -o "$TMP/prog.o" "$SRC"
"${CROSS}objdump" -d -M no-aliases,numeric "$TMP/prog.o" > "$TMP/prog.dis"

n=$(grep -cE '^ +[0-9a-f]+:' "$TMP/prog.dis" || true)
if [ "$n" -gt $((1 << AW)) ]; then
  echo "make-rom.sh: $n instructions, the ROM holds $((1 << AW))" >&2
  exit 1
fi

{
  cat << EOF
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   $LAB: the program, as a ROM of 32-bit instructions. Written by
//   0.common/make-rom.sh from $(basename "$SRC"): edit that, then run it
//   again. Past the program, the ROM reads 0: an illegal instruction.
//==========================================================================

module ROM (
    input  logic [$(printf '%2d' $((AW - 1))):0] ad_i,   // the instruction's address, in words
    output logic [31:0] dout_o  // the instruction
);

  always_comb begin : _rom
    unique case (ad_i)
EOF
  # "   8:	00c001ef          	jal	x3,14 <label1>" -> one case item
  awk -v aw="$AW" '
    function hex2dec(h,  i, v) {  # portable: mawk has no strtonum
      v = 0
      for (i = 1; i <= length(h); i++) v = v * 16 + index("0123456789abcdef", substr(h, i, 1)) - 1
      return v
    }
    /^ +[0-9a-f]+:/ {
      addr = hex2dec(substr($1, 1, length($1) - 1)) / 4
      hex = $2
      $1 = ""; $2 = ""
      sub(/^ +/, "")
      gsub(/\t/, " ")
      gsub(/ +/, " ")
      sub(/ *#.*$/, "")
      # a jump or branch target: its label, not its address
      if (match($0, /[0-9a-f]+ <[^>+]*>$/)) {
        t = substr($0, RSTART, RLENGTH)
        sub(/^[0-9a-f]+ </, "", t)
        sub(/>$/, "", t)
        $0 = substr($0, 1, RSTART - 1) t
      }
      sub(/ <[^>]*>$/, "")
      printf "      %d'"'"'d%-5s dout_o = 32'"'"'h%s;  // %s\n", aw, sprintf("%d:", addr), hex, $0
    }' "$TMP/prog.dis"
  cat << EOF
      default: dout_o = '0;
    endcase
  end : _rom

endmodule : ROM

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: $LAB: the program ROM
// -----------------------------------------------------------------------------
EOF
} > "$OUT"
echo "make-rom.sh: $n instructions -> $OUT"
