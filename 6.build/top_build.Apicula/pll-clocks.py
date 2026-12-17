#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""The clocks of the Gowin rPLL and CLKDIV cells in a Yosys netlist, as SDC.

nextpnr's Gowin arch does not derive them (YosysHQ/nextpnr#1863): without
this, it times them at its default frequency, not at their own.

  usage: pll-clocks.py <netlist.json> [top]   > clocks.sdc

rPLL:   CLKOUT  = FCLKIN * (FBDIV_SEL + 1) / (IDIV_SEL + 1)
        CLKOUTD = CLKOUT / DYN_SDIV_SEL, CLKOUTD3 = CLKOUT / 3
CLKDIV: CLKOUT  = HCLKIN / DIV_MODE
"""
import json
import sys


def num(v):
    """A Yosys parameter: a bit string, or a string such as "27" or "5"."""
    v = str(v).strip()
    return int(v, 2) if v and set(v) <= {"0", "1"} and len(v) >= 8 else float(v)


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__.split("\n\n")[2])
    mods = json.load(open(sys.argv[1]))["modules"]
    top = sys.argv[2] if len(sys.argv) > 2 else next(
        m for m, d in mods.items() if d.get("attributes", {}).get("top"))
    mod = mods[top]

    # a readable name for each net bit: the shortest one Yosys does not hide
    name = {}
    for n, d in sorted(mod["netnames"].items(), key=lambda x: (x[1].get("hide_name", 0), len(x[0]))):
        for i, b in enumerate(d["bits"]):
            if b not in name:
                name[b] = n if len(d["bits"]) == 1 else f"{n}[{i}]"

    freq = {}  # net bit: MHz
    cells = mod["cells"].values()
    for c in cells:  # the PLLs first: the dividers take their outputs
        if c["type"] == "rPLL":
            p = c["parameters"]
            out = num(p["FCLKIN"]) * (num(p["FBDIV_SEL"]) + 1) / (num(p["IDIV_SEL"]) + 1)
            for pin, f in (("CLKOUT", out), ("CLKOUTD", out / num(p["DYN_SDIV_SEL"])),
                           ("CLKOUTD3", out / 3)):
                for b in c["connections"].get(pin, []):
                    freq[b] = f
    for c in cells:
        if c["type"] == "CLKDIV":
            src = c["connections"]["HCLKIN"][0]
            if src in freq:
                for b in c["connections"]["CLKOUT"]:
                    freq[b] = freq[src] / num(c["parameters"]["DIV_MODE"])

    for b, f in freq.items():
        if isinstance(b, int) and b in name:
            print(f"create_clock -period {1000 / f:.3f} [get_nets {{{name[b]}}}]   # {f:.3f} MHz")


if __name__ == "__main__":
    main()
