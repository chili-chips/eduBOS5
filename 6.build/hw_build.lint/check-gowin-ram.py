#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Does Gowin EDA map each memory the way Yosys does? Run it on a finished
# Gowin build. The lint's ram phase sees only Yosys: Gowin may still put a
# shallow memory in block RAM (lab 19's 64x19 phase accumulator went to an SDPB,
# Yosys made it 20 RAM16).
# Three kinds of storage:
#   BSRAM  block RAM: SP, SDPB, DPB, their X9 forms, pROM
#   LUTRAM shadow SRAM in the LUTs: RAM16S*, RAM16SDP*
#   logic  flip-flops or LUTs (Gowin's ROM16 is a LUT too)
# Gowin side: the synthesis netlist, impl/gwsynthesis/<name>.vg. It keeps the
# hierarchy and names each RAM cell <mem>_<mem>_<row>_<col>_s<n>, so cells
# group back to the RTL memory by instance path and name. A ROM from a case
# statement has no name (q_0_s1): it pairs with an unnamed Yosys memory of
# the same module. The P&R reports only count cells, with no names.
# Yosys side: synth_gowin up to its memory mapping, as the ram phase runs it,
# on the files of the Gowin project (.gprj; eduSOC: hw_build/filelist.f).
# A build older than its sources is flagged: rebuild it before you trust it.
# Findings, one per memory:
#   <file>:<line>: memory <name> (DxW): Gowin <kind>, Yosys <kind>
# with ", rule <kind>" when Gowin also breaks the size rule of
# run-lint-ram.py: up to RAM_LUT_MAX_DEPTH_GOWIN words (default 64) in LUT
# RAM, deeper in block RAM, whatever the width.
# Notes, not findings: RAM cells Gowin made from logic that is no memory in
# the RTL (a shift register: Shift_Registers_Style Auto).
# Waivers: "gowin-ram <regex>" lines in run-lint-waivers.txt, a reason above.
#
# usage (WSL; Yosys with read_slang on PATH, as for run-lint.sh):
#   python3 check-gowin-ram.py                 every finished Gowin build in the repo
#   python3 check-gowin-ram.py <dir> ...       the builds in these folders (the .gprj's)
#   python3 check-gowin-ram.py -v ...          also a line per memory
#   python3 check-gowin-ram.py --work <dir>    keep the Yosys logs there
#   python3 check-gowin-ram.py --vg <netlist.vg> --ylog <log> --ymem <dump>
#       compare only, from files at hand (the self-test)
# Exit: 0 clean, 1 findings, 2 a build could not be checked.

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
LUT_MAX_DEPTH = int(os.environ.get("RAM_LUT_MAX_DEPTH_GOWIN", "64"))  # as run-lint-ram.py
YOSYS = os.environ.get("YOSYS", "yosys")
FAMILY = "gw2a"  # GW2AR-18, as GOWIN_FAMILY in sources.sh

BSRAM = {"SP", "SPX9", "SDP", "SDPB", "SDPX9B", "DP", "DPB", "DPX9B", "pROM", "pROMX9"}
LUTRAM = {"RAM16S1", "RAM16S2", "RAM16S4", "RAM16SDP1", "RAM16SDP2", "RAM16SDP4"}
LOGIC = {"ROM16"}
RAMCELLS = BSRAM | LUTRAM | LOGIC
KEYWORDS = {"module", "endmodule", "input", "output", "inout", "wire", "reg", "assign", "defparam"}


class Unreadable(Exception):
    """A build this check cannot read: skipped, not failed, in a scan of the repo."""


def kind(cell):
    return "BSRAM" if cell in BSRAM else "LUTRAM" if cell in LUTRAM else "logic"


# ---- Gowin: the .vg netlist ----

def read_vg(path):
    """Memories of a Gowin netlist: {path: {cell types}}, and unnamed RAM cells."""
    mods, cur = {}, None
    inst = re.compile(r"^\s+(\S+)\s+(\\\S+|[A-Za-z_][\w$]*)\s*\($")
    with open(path, errors="replace") as f:
        for line in f:
            if line.startswith("`pragma protect begin_protected"):
                raise Unreadable("encrypted netlist (an old Gowin Education build): rebuild it")
            m = re.match(r"^module\s+(\S+)\s*\(", line)
            if m:
                cur = mods.setdefault(m.group(1), [])
                continue
            m = inst.match(line.rstrip())
            if m and cur is not None and m.group(1) not in KEYWORDS:
                cur.append((m.group(1), m.group(2).lstrip("\\")))
    used = {t for cells in mods.values() for t, _ in cells if t in mods}
    tops = [m for m in mods if m not in used]
    if len(tops) != 1:
        raise RuntimeError(f"{path}: no single top module ({tops})")
    named, unnamed = {}, {}

    def walk(mod, pre):
        for t, n in mods[mod]:
            if t in mods:
                walk(t, pre + n + ".")
            elif t in RAMCELLS:
                # <mem>_<mem>_<row>_<col>_s<n>: the memory's name, twice
                m = re.match(r"^(.+)_\1_\d+_\d+_s\d*$", n)
                if m:
                    named.setdefault(pre + m.group(1), set()).add(t)
                else:
                    base = re.sub(r"(_\d+)*_s\d*$", "", n)
                    unnamed.setdefault(pre + base, (set(), mod))[0].add(t)

    walk(tops[0], "")
    return tops[0], named, unnamed


def plain(name):
    """A memory path without unnamed generate blocks: Gowin leaves them out."""
    return re.sub(r"(^|\.)genblk\d+(?=\.)", "", name).lstrip(".")


def module_at(src):
    """The module a source line is in: file:line -> module name."""
    m = re.match(r"([^:|]+):(\d+)", src)
    if not m or not (REPO / m.group(1)).exists():
        return None
    mod = None
    for i, line in enumerate((REPO / m.group(1)).read_text(errors="replace").splitlines(), 1):
        if i > int(m.group(2)):
            break
        d = re.match(r"\s*module\s+(\w+)", line)
        mod = d.group(1) if d else mod
    return mod


# ---- Yosys: memory_libmap log and memory dump ----

def read_yosys(log_path, mem_path, prims_path=None):
    """{memid: (depth, width, src, kind)}, and the RAM primitives the RTL instantiates."""
    via = {}
    with open(log_path, errors="replace") as f:
        for line in f:
            m = re.match(r"mapping memory (\S+) via (\S+)", line)
            if m:
                via[m.group(1).split(".", 1)[1]] = m.group(2)
    mems, cur = {}, {}
    with open(mem_path) as f:
        for line in f:
            w = line.split()
            if not w:
                continue
            if w[0] == "attribute" and w[1] == "\\src":
                cur["src"] = w[2].strip('"')
            elif w[0] == "cell":
                cur = {"src": cur.get("src")} if w[1] == "$mem_v2" else {}
            elif w[0] == "parameter" and w[1] in ("\\MEMID", "\\SIZE", "\\WIDTH"):
                v = w[2].strip('"')
                # a string in the dump escapes its backslashes; the log does not
                # ($flatten\\u_soc.$auto$proc_rom... there, $flatten\u_soc... here)
                cur[w[1][1:]] = v.replace("\\\\", "\\").lstrip("\\") if w[1] == "\\MEMID" else (
                    int(v.split("'")[1], 2) if "'" in v else int(v))
            elif w[0] == "end" and "MEMID" in cur:
                c = via.get(cur["MEMID"])
                k = "logic" if c is None else "LUTRAM" if "LUTRAM" in c else "BSRAM"
                mems[cur["MEMID"]] = (cur["SIZE"], cur["WIDTH"], cur.get("src") or "?:0", k)
                cur = {}
    lost = set(via) - set(mems)
    if lost:
        sys.exit(f"check-gowin-ram.py: mapped but not in the dump: {sorted(lost)}")
    prims = set()
    if prims_path:
        with open(prims_path) as f:
            for line in f:
                line = line.strip()
                if "/" in line:  # <top>/<cell>
                    prims.add(line.split("/", 1)[1].lstrip("\\"))
    return mems, prims


def src_line(s):
    m = re.match(r"([^:|]+):(\d+)", s)
    return f"{m.group(1)}:{m.group(2)}" if m else "?:0"


def compare(vg, ylog, ymem, yprims=None):
    """Findings and notes of one build; with -v, a line per memory too."""
    _, named, unnamed = read_vg(vg)
    mems, prims = read_yosys(ylog, ymem, yprims)
    # RAM primitives the RTL instantiates (Gowin IP): no inference to compare
    for p in prims:
        named.pop(p, None)
        for k in [k for k in unnamed if k == p or k.startswith(p + "_")]:
            unnamed.pop(k)
    # Gowin's names: an instance may get a _<n> (u_cpu_0), a memory of
    # structs splits by element and field (mem[0].left)
    loose = lambda k: re.sub(r"_\d+(?=\.|$)", "", k)
    by_plain = {plain(m): m for m in mems}
    by_loose = {}
    for m in mems:
        by_loose.setdefault(loose(plain(m)), []).append(m)
    gw_of = {}
    for k in list(named):
        p = plain(k)
        y = by_plain.get(p) or by_plain.get(re.sub(r"\[\d+\]\..*$", "", p))
        if not y:
            c = by_loose.get(loose(p), [])
            y = c[0] if len(c) == 1 else None
        if y:
            gw_of.setdefault(y, set()).update(named.pop(k))
    # An unnamed ROM (from a case): Yosys loses its instance on flatten, so
    # pair by module: as many unnamed ROMs on each side, in order
    anon = {}
    for memid, (_, _, s, _) in sorted(mems.items()):
        if re.search(r"(^|\.)\$", memid):
            anon.setdefault(module_at(s), []).append(memid)
    gw_anon = {}
    for k, (cells, mod) in sorted(unnamed.items()):
        if mod not in anon:
            mod = re.sub(r"_\d+$", "", mod)  # Gowin's copy of a module: <name>_<n>
        gw_anon.setdefault(mod, []).append((k, cells))
    notes = []
    for mod, lst in gw_anon.items():
        ys = anon.get(mod, [])
        if len(lst) == len(ys):
            gw_of.update({y: c for y, (_, c) in zip(ys, lst)})
        else:
            for k, cells in lst:
                notes.append(f"note: {k}: Gowin {'+'.join(sorted(cells))} with no RTL memory "
                             "(a shift register or logic)")
    lines, table = [], []
    for memid, (d, w, s, yk) in sorted(mems.items()):
        cells = gw_of.get(memid)
        gk = "+".join(sorted({kind(c) for c in cells})) if cells else "logic"
        gc = "+".join(sorted(cells)) if cells else "logic"
        rule = "LUTRAM" if d <= LUT_MAX_DEPTH else "BSRAM"
        table.append(f"{src_line(s)}: memory {memid} ({d}x{w}): Gowin {gk} ({gc}), Yosys {yk}")
        bad_rule = gk in ("BSRAM", "LUTRAM") and gk != rule
        if gk != yk or bad_rule:
            lines.append(f"{src_line(s)}: memory {memid} ({d}x{w}): Gowin {gk}, Yosys {yk}"
                         + (f", rule {rule}" if bad_rule else ""))
    for k, cells in sorted(named.items()):  # Gowin names a memory Yosys does not have
        lines.append(f"?:0: memory {k}: Gowin {'+'.join(sorted({kind(c) for c in cells}))}, "
                     "Yosys none (no such memory)")
    return lines, notes, table


# ---- a Gowin project: its files, then Yosys ----

def win2wsl(p, base):
    """A .gprj path: relative to the project, or a Windows path in this repo:
    a drive (Z:/...) or a share (//host/share/..., gw_sh run from the share)."""
    p = p.replace("\\", "/")
    unc = p.startswith("//")
    if not unc and not re.match(r"^[A-Za-z]:/", p):
        return (base / p).resolve()
    parts = p[2:].split("/")[1:] if unc else p[3:].split("/")
    for i in range(len(parts)):  # the longest tail that is in the repo
        q = REPO.joinpath(*parts[i:])
        if q.exists():
            return q.resolve()
    if unc:
        return Path("/" + "/".join(parts))  # not in the repo: left to fail visibly
    return Path(f"/mnt/{p[0].lower()}/{p[3:]}")


def gowin_lib_names():
    d = subprocess.run(["yosys-config", "--datdir"], capture_output=True, text=True,
                       check=True).stdout.strip()
    names = set()
    for f in ("cells_sim.v", f"cells_xtra_{FAMILY}.v"):
        names |= set(re.findall(r"^module\s+(\w+)", Path(d, "gowin", f).read_text(), re.M))
    return d, names


def newest(paths):
    paths = sorted(paths, key=lambda p: p.stat().st_mtime)
    return paths[-1] if paths else None


def check_build(gprj, work):
    """Run Yosys on one Gowin project and compare with its netlist."""
    base = gprj.parent
    vg = newest((base / "impl" / "gwsynthesis").glob("*.vg"))  # an old run may be there too
    if not vg:
        return None
    cfg = base / "impl" / f"{vg.stem}_process_config.json"
    if not cfg.exists():  # named after the project, not the output
        cfg = newest((base / "impl").glob("*_process_config.json")) or cfg
    inc = json.loads(cfg.read_text()).get("IncludePath", []) if cfg.exists() else []
    if not inc:  # gw_sh in batch mode may not write it: the build script's option
        for tcl in base.glob("*.tcl"):
            inc += re.findall(r"-include_path\s+(?:\[file normalize\s+)?([^\]\s]+)",
                              tcl.read_text(errors="replace"))
    inc = [win2wsl(i, base) for i in inc]
    files = [win2wsl(m, base) for m in re.findall(
        r'<File path="([^"]+)" type="file\.verilog" enable="1"', gprj.read_text())]
    # eduSOC: run-hwbuild.tcl's list; gw_sh does not rewrite the .gprj
    fl = base / "filelist.f"
    if fl.exists():
        files = [(base.parent.parent / f.strip()).resolve()
                 for f in fl.read_text().splitlines() if f.strip()]
    top, _, _ = read_vg(vg)
    # eduSOC: the list is for the top in top.txt; the netlist may be another's
    tt = base / "top.txt"
    if fl.exists() and tt.exists() and tt.read_text().strip() != top:
        raise RuntimeError(f"the netlist is of {top}, filelist.f of {tt.read_text().strip()}:"
                           " rebuild, or make filelist with the build's FCAPZ")
    rel = lambda p: os.path.relpath(p, REPO)
    stale = [rel(f) for f in files if f.exists() and f.stat().st_mtime > vg.stat().st_mtime]
    # stubs of the Gowin primitives the sources name
    datdir, lib = gowin_lib_names()
    text = "\n".join(f.read_text(errors="replace") for f in files if f.exists())
    own = set(re.findall(r"^\s*module\s+(\w+)", text, re.M))
    used = sorted(n for n in lib - own if re.search(rf"\b{n}\b\s*(#|\w+\s*\()", text))
    w = Path(work)
    bb = w / "bb.sv"
    if used:
        subprocess.run([sys.executable, str(HERE / "gen_gowin_bb.py"), f"{datdir}/gowin", FAMILY,
                        str(bb), *used], check=True, capture_output=True)
    else:
        bb.write_text("")
    has_slang = "read_slang [" in subprocess.run([YOSYS, "-p", "help read_slang"],
                                                 capture_output=True, text=True).stdout
    cells = " ".join(f"t:{c}" for c in sorted(BSRAM | LUTRAM | LOGIC))
    # FemtoRV (third-party, lab 8's CPU=femtorv) uses signals above their
    # declarations (IEEE 1800-2023 6.5): slang takes it with this option only
    compat = (" --allow-use-before-declare"
              if any("/1.lib/femtorv/" in str(f) for f in files) else "")
    # assertions: no memory in them, and third-party ones slang may not take
    script = ("read_slang --allow-toplevel-iface-ports --ignore-assertions -D SYNTHESIS"
              f"{compat} --top {top} " + " ".join(f"-I {rel(i)}" for i in inc) + f" {bb} "
              + " ".join(rel(f) for f in files)
              + f"; hierarchy -check -top {top}; proc; flatten;"
              f" tee -q -o {w}/prims.txt select -list {cells};"
              f" synth_gowin -family {FAMILY} -top {top} -run begin:map_ram;"
              f" tee -q -o {w}/mem.dump dump t:$mem_v2;"
              f" debug synth_gowin -family {FAMILY} -top {top} -run map_ram:map_ffram")
    r = subprocess.run([YOSYS] + ([] if has_slang else ["-m", "slang"])
                       + ["-q", "-l", f"{w}/yosys.log", "-p", script],
                       cwd=REPO, capture_output=True, text=True)
    if r.returncode != 0 or "Executing MEMORY_LIBMAP" not in (w / "yosys.log").read_text():
        tail = (r.stderr or r.stdout).strip().splitlines()[-3:]
        raise RuntimeError(f"Yosys failed (exit {r.returncode}), see {w}/yosys.log: "
                           + " / ".join(tail))
    lines, notes, table = compare(vg, w / "yosys.log", w / "mem.dump", w / "prims.txt")
    return rel(vg), stale, lines, notes, table


def waivers(path):
    out = []
    if path.exists():
        for line in path.read_text().splitlines():
            w = line.split(None, 1)
            if len(w) == 2 and w[0] == "gowin-ram":
                out.append(re.compile(w[1].strip()))
    return out


def main():
    ap = argparse.ArgumentParser(description="Gowin vs Yosys memory mapping")
    ap.add_argument("dirs", nargs="*", help="Gowin project folders (default: all finished builds)")
    ap.add_argument("-v", action="store_true", help="a line per memory")
    ap.add_argument("--vg"), ap.add_argument("--ylog"), ap.add_argument("--ymem")
    ap.add_argument("--yprims")
    ap.add_argument("--work", help="keep the Yosys runs here (default: a temporary folder)")
    ap.add_argument("--waivers", default=os.environ.get("LINT_WAIVERS",
                                                       str(HERE / "run-lint-waivers.txt")))
    a = ap.parse_args()
    wv = waivers(Path(a.waivers))
    bad = err = 0

    def report(name, lines, notes, table):
        nonlocal bad
        for t in table if a.v else []:
            print(f"  {t}")
        for n in notes:
            print(f"  {n}")
        for f in lines:
            waived = any(r.search(f) for r in wv)
            print(f"{f}{'  [waived]' if waived else ''}")
            bad += not waived

    if a.vg:
        report(a.vg, *compare(a.vg, a.ylog, a.ymem, a.yprims))
        return 1 if bad else 0
    if a.dirs:
        gprjs = [g for d in a.dirs for g in sorted(Path(d).resolve().glob("*.gprj"))]
    else:
        gprjs = sorted(REPO.glob("[16].*/**/*.gprj"))
    tmp = None if a.work else tempfile.TemporaryDirectory(prefix="gowin-ram.")
    work = Path(a.work or tmp.name).resolve()
    for i, g in enumerate(gprjs):
        w = work / f"{i:02}.{g.stem}"
        w.mkdir(parents=True, exist_ok=True)
        try:
            r = check_build(g, w)
        except Unreadable as e:
            print(f"== {os.path.relpath(g, REPO)}: skipped: {e}")
            err += bool(a.dirs)
            continue
        except (RuntimeError, subprocess.CalledProcessError, OSError) as e:
            print(f"== {os.path.relpath(g, REPO)}: NOT CHECKED: {e}"
                  + ("" if a.work else " (--work <dir> keeps the log)"))
            err += 1
            continue
        if r is None:
            if a.dirs:
                print(f"== {os.path.relpath(g, REPO)}: no Gowin build (impl/gwsynthesis/*.vg)")
                err += 1
            continue
        vg, stale, lines, notes, table = r
        print(f"== {vg}: {len(lines)} finding(s)"
              + (f"; older than {len(stale)} source(s), rebuild: {stale[0]} ..." if stale else ""))
        report(vg, lines, notes, table)
    return 2 if err else 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
