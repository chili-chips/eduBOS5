#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Writes a WaveCrux session for a lab bench's FST: the rows given, in that
# order, and optionally WaveCrux's RISC-V instruction decoder (View ->
# Toggle Transactions Panel). As wavecrux-session.py, it binds by signal
# number, so each FST gets its own session; keep the two side by side.
#
#   wavecrux-session-lab.py FST SESSION [--riscv CLK,INSN,VALID,PC]
#                           [--view-us US] [--from-us US] ROW ...
#
# ROW is a full signal path with an optional format: tb.dut.pc:hexadecimal
# (binary, hexadecimal, unsignedDecimal, signedDecimal; default
# hexadecimal). --riscv: the decoder's clock, 32-bit instruction, valid and
# PC signals (RV32I). --view-us: the microseconds the view shows (default
# 1); --from-us: where it starts (default 0). The session names the FST
# without a folder: keep the two side by side. Needs fst2vcd (GTKWave or the OSS CAD Suite) on PATH. Standard
# library only.

import argparse
import importlib.util
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location('wcs', os.path.join(HERE, 'wavecrux-session.py'))
wcs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wcs)

# row colours (ARGB), in turn, as in the halt bench's session
COLOURS = [4283215696, 4280731354, 4294962776, 4293673082, 4294944550, 4293848814,
           4283417591]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('fst')
    ap.add_argument('session')
    ap.add_argument('--riscv', default='')
    ap.add_argument('--view-us', type=float, default=1.0)
    ap.add_argument('--from-us', type=float, default=0.0)
    ap.add_argument('rows', nargs='+')
    a = ap.parse_args()

    refs = wcs.fst_refs(a.fst)
    rows = []
    for r in a.rows:
        path, _, fmt = r.partition(':')
        rows.append((path, fmt or 'hexadecimal'))
    need = [p for p, _ in rows] + (a.riscv.split(',') if a.riscv else [])
    missing = sorted(p for p in need if p not in refs)
    if missing:
        sys.exit('wavecrux-session-lab.py: not in %s: %s' % (a.fst, ', '.join(missing)))

    us = 10 ** (-6 - wcs.fst_tick_exp(a.fst))  # one microsecond in FST ticks
    d = {
        'version': 4,
        'sourceFilePath': os.path.basename(a.fst),
        'signals': [{'kind': 'signal', 'id': 'lab-%d' % i, 'ref': refs[p], 'path': p,
                     'name': p.split('.')[-1], 'color': COLOURS[i % len(COLOURS)],
                     'format': f, 'height': 30.0}
                    for i, (p, f) in enumerate(rows)],
        'cursor': {'primary': None, 'secondary': None},
        'markers': {},
        'view': {'ticksPerPixel': float(int(us * a.view_us) // 1300), 'panOffsetTicks': float(int(us * a.from_us)),
                 'scrollOffset': 0.0},
        'panels': {'signalTree': False, 'valueColumn': True, 'transactionView': bool(a.riscv),
                   'stageView': False, 'statisticsStrip': False, 'cocotbLogPanel': False,
                   'rtlSource': False, 'bottomDockTab': 'transactions', 'rightDockTab': 'values',
                   'sizes': {'left': 166.4, 'right': 150.0, 'bottom': 300.0}},
        'signalTreeState': {'expanded': [], 'selected': [], 'scroll': 0.0},
        'translateFilters': {},
        'activeTheme': 'wavecrux-dark',
        'decoders': [],
    }
    if a.riscv:
        clk, insn, valid, pc = a.riscv.split(',')
        b = {'clk': clk, 'instruction': insn, 'valid': valid, 'pc': pc}
        d['decoders'] = [{'decoderId': 'riscv', 'instanceNumber': 1, 'config': {
            'bindings': {k: refs[p] for k, p in b.items()}, 'bindingPaths': b,
            'parameters': {'xlen': '32', 'ext_m': False, 'ext_a': False, 'ext_f': False,
                           'ext_d': False, 'ext_c': False}}}]
    with open(a.session, 'w') as f:
        json.dump(d, f, indent=2)
        f.write('\n')
    print('%s: %d rows%s, for %s (time unit 1e%d s)'
          % (a.session, len(rows), ', RISC-V decoder' if a.riscv else '',
             os.path.basename(a.fst), wcs.fst_tick_exp(a.fst)))


if __name__ == '__main__':
    main()

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# -----------------------------------------------------------------------------
