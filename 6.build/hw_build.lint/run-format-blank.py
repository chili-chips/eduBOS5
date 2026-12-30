#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# run-format.sh step 2h.
# A blank line between typedefs: a typedef, with the comment lines above it,
# stands apart from the typedef before it.
#     } funct3_brnch_t;               } funct3_brnch_t;
#     // LOAD funct3          ->
#     typedef enum ...                // LOAD funct3
#                                     typedef enum ...
#   usage: run-format-blank.py [--check] file...   (--check: print the files it would change)
import re, sys

TYPEDEF = re.compile(r'^\s*typedef\b')
COMMENT = re.compile(r'^\s*//')


def code(line):
    i = line.find('//')
    return line if i < 0 else line[:i]


def typedef_ends(src):
    """The (first, last) line of each typedef, in order."""
    spans, i = [], 0
    while i < len(src):
        if not TYPEDEF.match(src[i]):
            i += 1
            continue
        depth, j = 0, i
        while j < len(src):                       # to the ';' outside any brace
            c = code(src[j])
            depth += c.count('{') - c.count('}')
            if depth == 0 and ';' in c:
                break
            j += 1
        spans.append((i, j))
        i = j + 1
    return spans


def process(text):
    src = text.split('\n')
    ends = {last for _, last in typedef_ends(src)}
    out = []
    for k, line in enumerate(src):
        if TYPEDEF.match(line):
            head = len(out)                       # the comment lines above it go with it
            while head > 0 and COMMENT.match(out[head - 1]):
                head -= 1
            first = k - (len(out) - head)         # that comment's line in src
            if head > 0 and first - 1 in ends:
                out.insert(head, '')
        out.append(line)
    return '\n'.join(out)


check = sys.argv[1:2] == ['--check']
for f in sys.argv[1 + check:]:
    t = open(f).read()
    n = process(t)
    if n != t:
        if check:
            print(f)
        else:
            open(f, 'w').write(n)

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# -----------------------------------------------------------------------------
