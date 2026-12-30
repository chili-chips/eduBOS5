#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Writes a WaveCrux session for an FST of the halt bench with its RVFI view
# (make waves in 5.sim): the rows below, the RISC-V instruction decoder
# (View -> Toggle Transactions Panel) and the RVFI Commit Inspector (View ->
# Toggle Stage Panel), bound to that file. A session binds by signal number
# in the file ("ref": the order in which the FST's signal handles first
# appear), and that number differs from one simulator and one build to the
# next, so each FST gets its own session, made from the signal names.
#
#   wavecrux-session.py SCOPE FST SESSION
#
# SCOPE is the soc_cpu_view instance (tb_halt.g_waves.cpu_view). The session names
# the FST by its file name: keep the two side by side. The view shows the
# first microsecond. Needs fst2vcd (from the OSS CAD Suite) on PATH.
# Standard library only.

import json
import os
import re
import struct
import subprocess
import sys

# the 21 RVFI channels, under their riscv-formal names (soc_cpu_view.sv)
RVFI = ['valid', 'order', 'insn', 'trap', 'halt', 'intr', 'mode', 'ixl', 'rs1_addr', 'rs2_addr',
        'rs1_rdata', 'rs2_rdata', 'rd_addr', 'rd_wdata', 'pc_rdata', 'pc_wdata', 'mem_addr',
        'mem_rmask', 'mem_wmask', 'mem_rdata', 'mem_wdata']
# the rows, with their colours (ARGB), as in openPCIE's RISCV-ISA session
ROWS = [('clk', 4283215696), ('valid', 4280731354), ('order', 4294962776),
        ('pc_rdata', 4293673082), ('insn', 4294944550), ('rd_addr', 4293848814),
        ('rd_wdata', 4293848814), ('mem_addr', 4283417591), ('mem_wmask', 4283417591),
        ('mem_wdata', 4283417591)]


def var_name(w):
    """a $var line's name (its words w): JanusHDL writes a vector as name[7:0],
    Verilator as name [7:0]"""
    return re.sub(r'\[\d+:\d+\]$', '', w[4])


def fst_refs(fst):
    """path -> ref: the number of the path's handle (its VCD id code), in the
    order the handles first appear. Reads the header only."""
    p = subprocess.Popen(['fst2vcd', fst], stdout=subprocess.PIPE, text=True, errors='replace')
    refs, handles, scope = {}, {}, []
    for line in p.stdout:
        w = line.split()
        if line.startswith('$enddefinitions'):
            break
        if line.startswith('$scope'):
            scope.append(w[2])
        elif line.startswith('$upscope'):
            scope.pop()
        elif line.startswith('$var'):
            h = handles.setdefault(w[3], str(len(handles)))
            refs.setdefault('.'.join(scope + [var_name(w)]), h)
    p.kill()
    p.wait()
    return refs


def fst_tick_exp(fst):
    """the FST's time unit, 10**exp s, from its header block"""
    with open(fst, 'rb') as f:
        h = f.read(74)
    if len(h) < 74 or h[0] != 0:
        return -12
    return struct.unpack('b', h[73:74])[0]


def main():
    if len(sys.argv) != 4:
        sys.exit('usage: wavecrux-session.py SCOPE FST SESSION')
    scope, fst, out = sys.argv[1:]
    refs = fst_refs(fst)
    path = {n: '%s.rvfi_%s' % (scope, n) for n in RVFI + ['clk']}
    missing = sorted(p for p in path.values() if p not in refs)
    if missing:
        sys.exit('wavecrux-session.py: not in %s: %s' % (fst, ', '.join(missing)))
    ref = {n: refs[p] for n, p in path.items()}

    us = 10 ** 7  # one microsecond in WaveCrux ticks (100 fs)
    d = {
        'version': 4,
        'sourceFilePath': os.path.basename(fst),
        'signals': [{'kind': 'signal', 'id': 'edubos5-%d' % i, 'ref': ref[n], 'path': path[n],
                     'name': 'rvfi_' + n, 'color': c, 'format': 'hexadecimal', 'height': 30.0}
                    for i, (n, c) in enumerate(ROWS)],
        'cursor': {'primary': None, 'secondary': None},
        'markers': {},
        'view': {'ticksPerPixel': float(max(1, -(-us // 1300))), 'panOffsetTicks': 0.0, 'scrollOffset': 0.0},
        'panels': {'signalTree': False, 'valueColumn': True, 'transactionView': True,
                   'stageView': True, 'statisticsStrip': False, 'cocotbLogPanel': False,
                   'rtlSource': False, 'bottomDockTab': 'transactions', 'rightDockTab': 'values',
                   'sizes': {'left': 166.4, 'right': 150.0, 'bottom': 468.7}},
        'signalTreeState': {'expanded': [], 'selected': [], 'scroll': 0.0},
        'translateFilters': {},
        'stage': {'activePanelId': 'stagePanel_0', 'panels': [{
            'id': 'stagePanel_0', 'name': 'Stage', 'instances': [{
                'id': 'stageInstance_0', 'widgetId': 'riscv_commit',
                'bindings': {'rvfi_' + n: {'ref': ref[n]} for n in RVFI},
                'x': 0.0, 'y': 0.0, 'width': 603.2, 'height': 445.6}]}]},
        'activeTheme': 'wavecrux-dark',
        # RV32IM: eduBOS5 with PLUS_HW_MUL=1, as the halt bench builds it
        'decoders': [{'decoderId': 'riscv', 'instanceNumber': 2, 'config': {
            'bindings': {'clk': ref['clk'], 'instruction': ref['insn'], 'valid': ref['valid'],
                         'pc': ref['pc_rdata']},
            'parameters': {'xlen': '32', 'ext_m': True, 'ext_a': False, 'ext_f': False,
                           'ext_d': False, 'ext_c': False}}}],
    }
    with open(out, 'w') as f:
        json.dump(d, f, indent=2)
        f.write('\n')
    print('%s: %d rows, for %s (time unit 1e%d s)' % (out, len(ROWS), os.path.basename(fst),
                                                     fst_tick_exp(fst)))


if __name__ == '__main__':
    main()

# -----------------------------------------------------------------------------
# Project:     eduBOS5
# Description: RISC-V CPU for teaching and FPGA SoCs
# Ported from: openSERDES_BFM (wavecrux-session.py)
# -----------------------------------------------------------------------------
