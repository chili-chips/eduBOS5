#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Writes a WaveCrux session for an FST of the RTC bench with its view (make
# rtc-waves in 5.sim): the rows of rtc_view.sv, bound to that file, the view
# on the carry from sec_lo into sec_hi. It also prints when each load of the
# bench happens (rtc_load), so lab 1 can point at its steps. As
# wavecrux-session.py, it binds by signal number, so each FST gets its own
# session.
#
#   wavecrux-session-rtc.py SCOPE FST SESSION
#
# SCOPE is the rtc_view instance (tb_rtc.g_waves.rtc_view). Needs fst2vcd
# (from the OSS CAD Suite) on PATH. Standard library only.

import importlib.util
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location('wcs', os.path.join(HERE, 'wavecrux-session.py'))
wcs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(wcs)

# the rows, their format and colour (ARGB): the clock, the counters and
# their carries, the read and its latch, the load and what it takes
ROWS = [('clk', 'binary', 4283215696),
        ('frac', 'unsignedDecimal', 4294962776), ('frac_carry', 'binary', 4294962776),
        ('nsec', 'unsignedDecimal', 4293673082), ('ns_carry', 'binary', 4293673082),
        ('sec', 'hexadecimal', 4294944550),
        ('nsec_read', 'binary', 4280731354), ('sec_lo', 'hexadecimal', 4280731354),
        ('sec_hi', 'hexadecimal', 4280731354),
        ('load', 'binary', 4283417591), ('set_nsec', 'unsignedDecimal', 4283417591),
        ('set_sec_lo', 'hexadecimal', 4283417591), ('set_sec_hi', 'hexadecimal', 4283417591)]


def rises(fst, path):
    """the times (FST ticks) at which a 1-bit signal rises"""
    p = subprocess.Popen(['fst2vcd', fst], stdout=subprocess.PIPE, text=True, errors='replace')
    scope, code, t, out, defs = [], None, 0, [], True
    for line in p.stdout:
        if defs:
            w = line.split()
            if line.startswith('$scope'):
                scope.append(w[2])
            elif line.startswith('$upscope'):
                scope.pop()
            elif line.startswith('$var') and '.'.join(scope + [wcs.var_name(w)]) == path:
                code = w[3]
            elif line.startswith('$enddefinitions'):
                defs = False
            continue
        if line[0] == '#':
            t = int(line[1:])
        elif line[0] == '1' and line[1:].strip() == code:
            out.append(t)
    p.wait()
    return out


def main():
    if len(sys.argv) != 4:
        sys.exit('usage: wavecrux-session-rtc.py SCOPE FST SESSION')
    scope, fst, out = sys.argv[1:]
    refs = wcs.fst_refs(fst)
    path = {n: '%s.rtc_%s' % (scope, n) for n, _, _ in ROWS}
    missing = sorted(p for p in path.values() if p not in refs)
    if missing:
        sys.exit('wavecrux-session-rtc.py: not in %s: %s' % (fst, ', '.join(missing)))

    us = 10 ** (-6 - wcs.fst_tick_exp(fst))  # one microsecond in FST ticks
    loads = rises(fst, path['load'])
    if len(loads) < 2:
        sys.exit('wavecrux-session-rtc.py: fewer than 2 loads in %s' % fst)
    d = {
        'version': 4,
        'sourceFilePath': os.path.basename(fst),
        'signals': [{'kind': 'signal', 'id': 'rtc-%d' % i, 'ref': refs[path[n]], 'path': path[n],
                     'name': 'rtc_' + n, 'color': c, 'format': f, 'height': 30.0}
                    for i, (n, f, c) in enumerate(ROWS)],
        'cursor': {'primary': None, 'secondary': None},
        'markers': {},
        # from just before the second load: sec_lo runs over into sec_hi 500 ns later
        'view': {'ticksPerPixel': float(us // 1300), 'panOffsetTicks': float(loads[1] - us // 10),
                 'scrollOffset': 0.0},
        'panels': {'signalTree': False, 'valueColumn': True, 'transactionView': False,
                   'stageView': False, 'statisticsStrip': False, 'cocotbLogPanel': False,
                   'rtlSource': False, 'bottomDockTab': 'transactions', 'rightDockTab': 'values',
                   'sizes': {'left': 166.4, 'right': 150.0, 'bottom': 300.0}},
        'signalTreeState': {'expanded': [], 'selected': [], 'scroll': 0.0},
        'translateFilters': {},
        'activeTheme': 'wavecrux-dark',
        'decoders': [],
    }
    with open(out, 'w') as f:
        json.dump(d, f, indent=2)
        f.write('\n')
    print('%s: %d rows, for %s' % (out, len(ROWS), os.path.basename(fst)))
    print('loads (rtc_load) at: %s us' % ', '.join('%.3f' % (t / us) for t in loads[:8]))


if __name__ == '__main__':
    main()

# -----------------------------------------------------------------------------
# Project:     eduSOC
# Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
# -----------------------------------------------------------------------------
