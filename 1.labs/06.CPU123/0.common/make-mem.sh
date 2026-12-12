#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Write a CPU123 lab's program as the start-up contents of its memory
# (labs 7 and up): a package, prog_pkg, with the words, one a line, each
# with its address and its disassembly as a comment. The lab's memory
# (cpu123_mem.sv) loads it at power-up, in the FPGA as in the simulation.
#
#   make-mem.sh LAB PROG.S|PROG.elf prog_pkg.sv [WORDS]
#
# LAB names the lab in the header ("CPU123 lab 7"). An assembly file is
# assembled and linked at address 0 (.text, then .data); an ELF file (a
# compiled C program, lab 9) is taken as it is. WORDS: the memory's size,
# in 32-bit words (default 2048, 8 KB). Needs the RISC-V GNU binutils:
# CROSS (default riscv-none-elf-, the xPack GCC; or riscv64-unknown-elf-,
# Ubuntu's binutils-riscv64-unknown-elf). -march=rv32i. Run it after each
# change to the program; the lab's run-sim.sh checks that prog_pkg.sv is up
# to date. FROM: the source the header names (default: the file name of
# PROG.S or PROG.elf).

set -eu
[ $# -ge 3 ] || { echo "usage: make-mem.sh LAB PROG.S|PROG.elf prog_pkg.sv [WORDS]" >&2; exit 2; }
LAB=$1
SRC=$2
OUT=$3
WORDS=${4:-2048}
CROSS=${CROSS:-riscv-none-elf-}
FROM=${FROM:-$(basename "$SRC")}  # its source, for the header

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

case $SRC in
  *.elf) cp "$SRC" "$TMP/prog.elf" ;;
  *)
    "${CROSS}as" -march=rv32i -mabi=ilp32 -mno-relax -o "$TMP/prog.o" "$SRC"
    "${CROSS}ld" -m elf32lriscv --no-relax -Ttext=0 -e 0 -o "$TMP/prog.elf" "$TMP/prog.o" ;;
esac
"${CROSS}objcopy" -O binary "$TMP/prog.elf" "$TMP/prog.bin"
"${CROSS}objdump" -d -M no-aliases,numeric "$TMP/prog.elf" > "$TMP/prog.dis"

# the words, little-endian, the last one padded with 0
size=$(wc -c < "$TMP/prog.bin")
pad=$(((4 - size % 4) % 4))
head -c "$pad" /dev/zero >> "$TMP/prog.bin"
od -An -v -tx4 -w4 "$TMP/prog.bin" | tr -d ' ' > "$TMP/prog.words"
n=$(wc -l < "$TMP/prog.words")
if [ "$n" -gt "$WORDS" ]; then
  echo "make-mem.sh: $n words, the memory holds $WORDS" >&2
  exit 1
fi

{
  cat << EOF
// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Description:
//   $LAB: the program, as the start-up contents of the memory, from
//   address 0. Written by 0.common/make-mem.sh from $FROM: edit
//   that, then run it again.
//==========================================================================

package prog_pkg;

  localparam int PROG_WORDS = $n;

  localparam logic [31:0] PROG[PROG_WORDS] = '{
EOF
  # "   8:	00c001ef          	jal	x3,14 <label1>": the text of address 8
  awk -v n="$n" '
    function hex2dec(h,  i, v) {  # portable: mawk has no strtonum
      v = 0
      for (i = 1; i <= length(h); i++) v = v * 16 + index("0123456789abcdef", substr(h, i, 1)) - 1
      return v
    }
    FNR == NR {
      if ($0 ~ /^ +[0-9a-f]+:\t[0-9a-f]{8} /) {
        addr = hex2dec(substr($1, 1, length($1) - 1))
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
        text[addr] = $0
      }
      next
    }
    {
      a = (FNR - 1) * 4
      t = (a in text) ? text[a] : "data"
      printf "      32'"'"'h%s%s  // 0x%03x: %s\n", $1, (FNR < n) ? "," : " ", a, t
    }' "$TMP/prog.dis" "$TMP/prog.words"
  cat << EOF
  };

endpackage : prog_pkg

// -----------------------------------------------------------------------------
// Project:     eduBOS5 labs
// Description: $LAB: the program in memory
// -----------------------------------------------------------------------------
EOF
} > "$OUT"
echo "make-mem.sh: $n words -> $OUT"
