#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""Prev and Next links through all the labs, in order.

The order: the lab folders by number (00, 01, ...), each folder's README.md
first, then its parts (LAB_0, LAB_1, ... or LAB_01, ...) by number, then its
bonus parts (BONUS_1, ...). A folder or part without a README.md is
skipped. The first line of a page gets
"[< Prev: ...]" in front of its "Back to" link and "[Next: ... >]" after it;
the end of the page gets "[Next: ... >]" again, before the End-of-Document
line. Both carry a <!-- nav --> mark, so a new run replaces them. Old
hand-written "Next:" lines go.

usage: python3 1.labs/lab-nav.py           # rewrite the pages
       python3 1.labs/lab-nav.py --check   # exit 1 if a page is out of date
"""

import os
import re
import sys
from urllib.parse import quote

LABS = os.path.dirname(os.path.abspath(__file__))
MARK = "<!-- nav -->"
END = "-----------\n#### End-of-Document"


def number(name):
    m = re.match(r"(?:LAB_|BONUS_)?(\d+)", name)
    return int(m.group(1)) if m else None


def pages():
    out = []
    for top in sorted(os.listdir(LABS), key=lambda n: (number(n) is None, number(n) or 0)):
        path = os.path.join(LABS, top)
        if not os.path.isdir(path) or number(top) is None:
            continue
        if os.path.isfile(os.path.join(path, "README.md")):
            out.append((os.path.join(path, "README.md"), number(top), None))
        parts = [p for p in os.listdir(path)
                 if p.startswith(("LAB_", "BONUS_")) and number(p) is not None]
        # 0a before 0b; the bonus parts (BONUS_1, ...) after the others
        for part in sorted(parts, key=lambda p: (p.startswith("BONUS_"), number(p), p)):
            readme = os.path.join(path, part, "README.md")
            if os.path.isfile(readme):
                out.append((readme, number(top), number(part)))
    return out


def title(readme, top, part):
    with open(readme, encoding="utf-8") as f:
        for line in f:
            if line.startswith("# "):
                t = re.sub(r"\s*\(planned\)\s*$", "", line[2:].strip())
                return t if part is not None else f"{top}. {t}"
    return os.path.basename(os.path.dirname(readme))


def link(src, dst, text):
    rel = os.path.relpath(dst, os.path.dirname(src)).replace(os.sep, "/")
    return f"[{text}]({quote(rel, safe='/.-_~&')})"


def target(line):
    """The folder a hand-written or generated Next line points to."""
    m = re.search(r"\]\(([^)]*)\)", line)
    return m.group(1).split("/README.md")[0].rstrip("/").split("/")[-1] if m else None


def description(line):
    """The words after the link: ': from these waves to instruments.'"""
    m = re.search(r"\]\([^)]*\)(:[^<]*?)\.?(?:<!-- nav -->)?$", line)
    return m.group(1).rstrip() if m else ""


def render(text, prev, nxt, nxt_dir):
    lines = text.split("\n")
    # the first line: drop an old Prev and Next, then Prev before "Back to"
    # and Next after it
    first = lines[0]
    if first.endswith(MARK):
        first = first[: -len(MARK)]
        first = " · ".join(p for p in first.split(" · ")
                           if not p.startswith(("[< Prev", "[Next")))
    top = [p for p in (prev, first, nxt) if p]
    lines[0] = " · ".join(top) + MARK if (prev or nxt) else first
    # the end: drop old Next lines (ours and hand-written) and a "## Next"
    # section; keep the description of one that points to the same lab; a
    # "## Next" that points elsewhere (a later lab) becomes "## Later"
    desc, body, i = "", [], 1
    while i < len(lines):
        l = lines[i]
        if l.endswith(MARK) or re.match(r"^(\*\*Next:\*\*|Next:)\s", l):
            if nxt_dir and target(l) == nxt_dir:
                desc = desc or description(l)
            i += 1
            continue
        if l.strip() == "## Next":
            j = i + 1
            while j < len(lines) and not lines[j].strip():
                j += 1
            if j < len(lines) and nxt_dir and target(lines[j]) == nxt_dir:
                desc = desc or description(lines[j])
                i = j + 1
                continue
            body.append("## Later")
            i += 1
            continue
        body.append(l)
        i += 1
    text = "\n".join([lines[0]] + body)
    text = re.sub(r"\n{3,}", "\n\n", text)
    if nxt:
        line = f"{nxt}{desc + '.' if desc else ''}{MARK}"
        if END in text:
            head, tail = text.rsplit(END, 1)
            text = f"{head.rstrip()}\n\n{line}\n\n{END}{tail}"
        else:
            text = f"{text.rstrip()}\n\n{line}\n"
    return text


def main():
    check = "--check" in sys.argv[1:]
    seq = pages()
    stale = []
    for i, (readme, top, part) in enumerate(seq):
        prev = nxt = nxt_dir = None
        if i > 0:
            prev = link(readme, seq[i - 1][0], f"< Prev: {title(*seq[i - 1])}")
        if i + 1 < len(seq):
            nxt = link(readme, seq[i + 1][0], f"Next: {title(*seq[i + 1])} >")
            nxt_dir = os.path.basename(os.path.dirname(seq[i + 1][0]))
        with open(readme, encoding="utf-8") as f:
            old = f.read()
        new = render(old, prev, nxt, nxt_dir)
        if new != old:
            stale.append(os.path.relpath(readme, LABS))
            if not check:
                with open(readme, "w", encoding="utf-8", newline="\n") as f:
                    f.write(new)
    for s in stale:
        print(("out of date: " if check else "updated: ") + s)
    print(f"{len(seq)} pages")
    return 1 if check and stale else 0


if __name__ == "__main__":
    sys.exit(main())
