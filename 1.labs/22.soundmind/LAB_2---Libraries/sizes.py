#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Lab 22, part 2: where a firmware's bytes go, from its linker map.
#
#   sizes.py PROG.map [--head]   one line: IMEM bytes by kind, then DMEM
#
# IMEM (code and constants), by kind:
#   weights   the model: its tables, or the .tflite file
#   library   emlearn's or TFLite Micro's code (its kernel, inlined, in an AOT net)
#   float     libgcc: float arithmetic (eduBOS5 has no FPU), 64-bit shifts
#   libm/c    newlib's maths and C library
#   ours      the rest: the program, the drivers, the start-up code
# DMEM: .data and .bss (TFLite Micro's arena in it), without the stack.

import re
import sys

KINDS = ("weights", "library", "float", "libm/c", "ours")
WEIGHTS = re.compile(r"(_layer_\d+_(weights|biases|mul|shift)|^(pitch|length)_(vec|q)$"
                     r"|^v_(features|loud|gain|rows|w2|w3|mul2|mul3|b2|b3)$"
                     r"|^(composer|voice)_model$|^(first|out)_(rows|bias)$|^exp2_q15$|^lens$)")
LIBRARY = re.compile(r"^(eml_|composer_net|voice_net|\w+_aot_(invoke|input|output)$)")


def kind(section, path):
    name = section.split(".", 2)[-1] if section.count(".") >= 2 else ""
    if "libtflm.a" in path:
        return "library"
    if "libgcc.a" in path:
        return "float"
    if "libm.a" in path or "libc.a" in path or "libc_nano.a" in path:
        return "libm/c"
    if WEIGHTS.search(name):
        return "weights"
    if LIBRARY.search(name):
        return "library"
    return "ours"


def read(path):
    imem = dict.fromkeys(KINDS, 0)
    dmem = 0
    lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    sec = None
    for line in lines:
        if line.startswith("Linker script and memory map"):
            sec = ""
            continue
        if sec is None:
            continue
        m = re.match(r"^ (\.[\w.$]+)\s*$", line)
        if m:  # the section name alone, its address and size on the next line
            sec = m.group(1)
            continue
        m = re.match(r"^ (\.[\w.$]+)?\s+0x([0-9a-f]+)\s+0x([0-9a-f]+)\s+(\S.*)$", line)
        if not m:
            sec = ""
            continue
        s = m.group(1) or sec
        sec = ""
        size = int(m.group(3), 16)
        if not s or size == 0:
            continue
        top = s.split(".")[1]
        if top in ("text", "rodata", "srodata"):
            imem[kind(s, m.group(4))] += size
        elif top in ("data", "sdata"):
            imem[kind(s, m.group(4))] += size
            dmem += size
        elif top in ("bss", "sbss"):
            dmem += size
    return imem, dmem


def main():
    if len(sys.argv) < 2:
        sys.exit("sizes.py PROG.map [--head]")
    if "--head" in sys.argv:
        print(" ".join(f"{k:>8}" for k in KINDS) + "     IMEM     DMEM")
    imem, dmem = read(sys.argv[1])
    print(" ".join(f"{imem[k]:8d}" for k in KINDS) + f" {sum(imem.values()):8d} {dmem:8d}")


if __name__ == "__main__":
    main()
